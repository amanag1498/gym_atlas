package com.techybugs.gymatlas.member

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import org.json.JSONObject

internal class BackgroundSteps(private val context: Context) {
    private val storage = EncryptedBackgroundConfigStore(
        context, "member_background_steps", "gym_atlas_member_background_steps_v1",
    )

    fun start(arguments: Map<*, *>?) {
        val baseUrl = arguments?.get("baseUrl") as? String ?: return
        val token = arguments["token"] as? String ?: return
        val endpoint = URI.create(baseUrl.trimEnd('/') + "/member/steps/sync")
        require(endpoint.scheme == "https" && endpoint.host != null && endpoint.userInfo == null)
        require(token.isNotBlank())
        val existing = config()
        val startedOn = if (existing?.token == token) existing.startedOn else LocalDate.now()
        val config = StepSyncConfig(
            endpoint.toString(), token, startedOn,
            arguments["appVersion"] as? String ?: "",
            arguments["appBuild"] as? String ?: "",
        )
        if (config != existing) storage.save(config.encode())
        val work = WorkManager.getInstance(context)
        val network = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
        work.enqueueUniquePeriodicWork(
            PERIODIC_WORK, ExistingPeriodicWorkPolicy.KEEP,
            PeriodicWorkRequestBuilder<BackgroundStepWorker>(30, TimeUnit.MINUTES)
                .setConstraints(network)
                .setInitialDelay(30, TimeUnit.MINUTES)
                .build(),
        )
        if (existing != config) {
            work.enqueueUniqueWork(
                IMMEDIATE_WORK, ExistingWorkPolicy.REPLACE,
                OneTimeWorkRequestBuilder<BackgroundStepWorker>().setConstraints(network).build(),
            )
        }
    }

    fun stop() {
        storage.clear()
        val work = WorkManager.getInstance(context)
        work.cancelUniqueWork(PERIODIC_WORK)
        work.cancelUniqueWork(IMMEDIATE_WORK)
    }

    fun config(): StepSyncConfig? = storage.load()?.let {
        runCatching { StepSyncConfig.decode(it) }.getOrNull()
    }

    companion object {
        private const val PERIODIC_WORK = "member_step_sync_periodic"
        private const val IMMEDIATE_WORK = "member_step_sync_initial"
    }
}

internal data class StepSyncConfig(
    val endpoint: String,
    val token: String,
    val startedOn: LocalDate,
    val appVersion: String,
    val appBuild: String,
) {
    fun encode(): ByteArray = JSONObject()
        .put("endpoint", endpoint)
        .put("token", token)
        .put("startedOn", startedOn.toString())
        .put("appVersion", appVersion)
        .put("appBuild", appBuild)
        .toString().toByteArray()

    companion object {
        fun decode(bytes: ByteArray): StepSyncConfig {
            val json = JSONObject(String(bytes, Charsets.UTF_8))
            return StepSyncConfig(
                json.getString("endpoint"), json.getString("token"),
                LocalDate.parse(json.getString("startedOn")),
                json.getString("appVersion"), json.getString("appBuild"),
            )
        }
    }
}

class BackgroundStepWorker(context: Context, parameters: WorkerParameters) :
    CoroutineWorker(context, parameters) {

    override suspend fun doWork(): Result {
        val background = BackgroundSteps(applicationContext)
        val config = background.config() ?: return Result.success()
        if (HealthConnectClient.getSdkStatus(applicationContext) != HealthConnectClient.SDK_AVAILABLE) {
            return Result.success()
        }

        return try {
            val health = HealthConnectClient.getOrCreate(applicationContext)
            val permissions = health.permissionController.getGrantedPermissions()
            if (health.features.getFeatureStatus(HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_IN_BACKGROUND) !=
                HealthConnectFeatures.FEATURE_STATUS_AVAILABLE ||
                HealthPermission.getReadPermission(StepsRecord::class) !in permissions ||
                HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND !in permissions
            ) {
                return Result.success()
            }

            val zone = ZoneId.of("Asia/Kolkata")
            val now = Instant.now()
            val today = now.atZone(zone).toLocalDate()
            for (day in listOf(today, today.minusDays(1))) {
                if (day < config.startedOn) continue
                val start = day.atStartOfDay(zone).toInstant()
                val end = if (day == today) now else day.plusDays(1).atStartOfDay(zone).toInstant()
                if (!end.isAfter(start)) continue
                val count = health.aggregate(
                    AggregateRequest(setOf(StepsRecord.COUNT_TOTAL), TimeRangeFilter.between(start, end)),
                )[StepsRecord.COUNT_TOTAL] ?: continue
                if (count <= 0) continue
                val code = withContext(Dispatchers.IO) {
                    ensureActive()
                    if (background.config() != config) return@withContext null
                    upload(config, day, count.coerceAtMost(100000))
                } ?: return Result.success()
                when (code) {
                    in 200..299, 422 -> Unit
                    401, 403 -> return Result.success()
                    408, 429, in 500..599 -> return Result.retry()
                    else -> return Result.failure()
                }
            }
            Result.success()
        } catch (_: SecurityException) {
            // Health Connect permissions can be revoked while the worker is running.
            Result.success()
        } catch (_: IOException) {
            Result.retry()
        } catch (_: IllegalStateException) {
            Result.retry()
        }
    }

    private fun upload(config: StepSyncConfig, date: LocalDate, steps: Long): Int {
        val connection = URI.create(config.endpoint).toURL().openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 8000
            connection.readTimeout = 8000
            connection.doOutput = true
            connection.setRequestProperty("Authorization", "Bearer ${config.token}")
            connection.setRequestProperty("Accept", "application/json")
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("X-Atlas-App", "member")
            connection.setRequestProperty("X-Client-Platform", "android")
            connection.setRequestProperty("X-App-Version", config.appVersion)
            connection.setRequestProperty("X-App-Version-Code", config.appBuild)
            val body = JSONObject()
                .put("date", date.toString())
                .put("steps", steps)
                .put("source", "health_connect")
                .put("background", true)
            connection.outputStream.use { it.write(body.toString().toByteArray()) }
            return connection.responseCode
        } finally {
            connection.disconnect()
        }
    }
}
