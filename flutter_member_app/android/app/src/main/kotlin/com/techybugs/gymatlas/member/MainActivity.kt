package com.techybugs.gymatlas.member

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.BroadcastReceiver
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.SystemClock
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlin.math.roundToInt

class MainActivity : FlutterFragmentActivity() {
    private val smartAttendanceEnabled = false
    private var smartAttendanceScanner: SmartAttendanceBleScanner? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            STEP_SENSOR_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "readTodaySensorSteps" -> readTodaySensorSteps(result)
                else -> result.notImplemented()
            }
        }

        val backgroundSteps = BackgroundSteps(applicationContext)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.techybugs.gymatlas.member/background_steps",
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> backgroundSteps.start(call.arguments as? Map<*, *>)
                    "stop" -> backgroundSteps.stop()
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            } catch (_: Exception) {
                result.error("step_background_setup_failed", "Could not configure background step sync.", null)
            }
        }

        if (smartAttendanceEnabled) {
            val scanner = SmartAttendanceBleScanner(this)
            smartAttendanceScanner = scanner
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                SMART_ATTENDANCE_BLE_CHANNEL,
            ).setMethodCallHandler { call, result ->
                when (call.method) {
                    "startForegroundScan" -> scanner.start(result, background = false)
                    "startBackgroundScan" -> scanner.start(result, background = true)
                    "configureBackgroundAttendance" -> {
                        val arguments = call.arguments as? Map<*, *>
                        val baseUrl = arguments?.get("baseUrl")?.toString()?.trim().orEmpty()
                        val accessToken = arguments?.get("accessToken")?.toString()?.trim().orEmpty()
                        val gymId = (arguments?.get("gymId") as? Number)?.toLong()
                        if (!baseUrl.startsWith("https://") || accessToken.isBlank() || gymId == null || gymId <= 0) {
                            result.error("invalid_background_config", "Valid API, session, and gym details are required.", null)
                        } else {
                            val configStore = SmartAttendanceBackgroundConfigStore(this)
                            if (configStore.load()?.gymId != gymId) {
                                SmartAttendanceNativeSessionStore(this).clear()
                            }
                            configStore.save(
                                SmartAttendanceBackgroundConfig(baseUrl.trimEnd('/'), accessToken, gymId),
                            )
                            result.success(null)
                        }
                    }
                    "stopScan" -> scanner.stop(result)
                    "androidSdkInt" -> result.success(Build.VERSION.SDK_INT)
                    else -> result.notImplemented()
                }
            }
            EventChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                SMART_ATTENDANCE_BLE_EVENTS_CHANNEL,
            ).setStreamHandler(scanner)
        }
    }

    override fun onDestroy() {
        smartAttendanceScanner?.detach()
        super.onDestroy()
    }

    private fun readTodaySensorSteps(result: MethodChannel.Result) {
        val sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val stepCounter = sensorManager?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)

        if (sensorManager == null || stepCounter == null) {
            result.success(
                mapOf(
                    "available" to false,
                    "steps" to 0,
                    "distanceMeters" to 0,
                    "caloriesEstimated" to 0,
                ),
            )
            return
        }

        val handler = Handler(Looper.getMainLooper())
        var completed = false
        var listener: SensorEventListener? = null

        fun finish(payload: Map<String, Any>) {
            if (completed) {
                return
            }

            completed = true
            listener?.let(sensorManager::unregisterListener)
            handler.removeCallbacksAndMessages(null)
            result.success(payload)
        }

        val prefs = getSharedPreferences(STEP_SENSOR_PREFS, Context.MODE_PRIVATE)
        listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                val cumulativeSteps = event.values.firstOrNull()?.roundToInt() ?: 0
                val todaySteps = resolveTodaySteps(cumulativeSteps, prefs)
                val distanceMeters = estimateDistanceMeters(todaySteps)
                val caloriesEstimated = estimateCalories(todaySteps)

                finish(
                    mapOf(
                        "available" to true,
                        "steps" to todaySteps,
                        "distanceMeters" to distanceMeters,
                        "caloriesEstimated" to caloriesEstimated,
                    ),
                )
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }

        sensorManager.registerListener(listener, stepCounter, SensorManager.SENSOR_DELAY_NORMAL)
        handler.postDelayed(
            {
                finish(
                    mapOf(
                        "available" to false,
                        "steps" to 0,
                        "distanceMeters" to 0,
                        "caloriesEstimated" to 0,
                    ),
                )
            },
            SENSOR_TIMEOUT_MS,
        )
    }

    private fun resolveTodaySteps(cumulativeSteps: Int, prefs: android.content.SharedPreferences): Int {
        val today = LocalDate.now(ZoneId.of("Asia/Kolkata")).toString()
        val currentBootEpochMs = System.currentTimeMillis() - SystemClock.elapsedRealtime()
        val bootDate = Instant.ofEpochMilli(currentBootEpochMs)
            .atZone(ZoneId.of("Asia/Kolkata"))
            .toLocalDate()
            .toString()

        if (bootDate == today) {
            prefs.edit()
                .putString(KEY_STEP_DATE, today)
                .putLong(KEY_BOOT_EPOCH_MS, currentBootEpochMs)
                .putInt(KEY_BASELINE_STEPS, 0)
                .apply()
            return cumulativeSteps.coerceAtLeast(0)
        }

        val storedDate = prefs.getString(KEY_STEP_DATE, null)
        val storedBootEpochMs = prefs.getLong(KEY_BOOT_EPOCH_MS, Long.MIN_VALUE)
        val storedBaseline = prefs.getInt(KEY_BASELINE_STEPS, cumulativeSteps)

        if (storedDate == today && storedBootEpochMs == currentBootEpochMs) {
            return (cumulativeSteps - storedBaseline).coerceAtLeast(0)
        }

        prefs.edit()
            .putString(KEY_STEP_DATE, today)
            .putLong(KEY_BOOT_EPOCH_MS, currentBootEpochMs)
            .putInt(KEY_BASELINE_STEPS, cumulativeSteps)
            .apply()

        return 0
    }

    private fun estimateDistanceMeters(steps: Int): Int {
        return (steps * STEP_LENGTH_METERS).roundToInt()
    }

    private fun estimateCalories(steps: Int): Int {
        return (steps * CALORIES_PER_STEP).roundToInt()
    }

    companion object {
        private const val STEP_SENSOR_CHANNEL = "com.techybugs.gymatlas.member/step_sensor"
        private const val SMART_ATTENDANCE_BLE_CHANNEL = "com.techybugs.gymatlas.member/smart_attendance_ble"
        private const val SMART_ATTENDANCE_BLE_EVENTS_CHANNEL = "com.techybugs.gymatlas.member/smart_attendance_ble_events"
        private const val STEP_SENSOR_PREFS = "step_sensor_fallback"
        private const val KEY_STEP_DATE = "step_date"
        private const val KEY_BOOT_EPOCH_MS = "boot_epoch_ms"
        private const val KEY_BASELINE_STEPS = "baseline_steps"
        private const val SENSOR_TIMEOUT_MS = 1500L
        private const val STEP_LENGTH_METERS = 0.78
        private const val CALORIES_PER_STEP = 0.04
    }
}

private class SmartAttendanceBleScanner(private val context: Context) : EventChannel.StreamHandler {
    private val bluetoothManager = context.getSystemService(BluetoothManager::class.java)
    private val bluetoothAdapter = bluetoothManager?.adapter
    private var eventSink: EventChannel.EventSink? = null
    private var scanCallback: ScanCallback? = null
    private var currentBackgroundMode = false
    private val serviceUuid = ParcelUuid(UUID.fromString(ATLAS_SERVICE_UUID))
    private var receiverRegistered = false
    private val backgroundReceiver = object : BroadcastReceiver() {
        override fun onReceive(receiverContext: Context?, intent: Intent?) {
            if (intent?.action != SmartAttendanceScanContract.ACTION_DETECTION) return
            val data = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getByteArrayExtra(SmartAttendanceScanContract.EXTRA_SERVICE_DATA)
            } else {
                @Suppress("DEPRECATION")
                intent.getByteArrayExtra(SmartAttendanceScanContract.EXTRA_SERVICE_DATA)
            }
            val hubId = intent.getLongExtra(SmartAttendanceScanContract.EXTRA_HUB_ID, 0L).takeIf { it > 0 }
            if (data == null && hubId == null) return
            emitPayload(
                data,
                hubId,
                intent.getIntExtra(SmartAttendanceScanContract.EXTRA_RSSI, 0),
                intent.getLongExtra(SmartAttendanceScanContract.EXTRA_DETECTED_AT, System.currentTimeMillis()),
                "android_background_native",
            )
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    @SuppressLint("MissingPermission")
    fun start(result: MethodChannel.Result, background: Boolean) {
        if (!hasScanPermission()) {
            result.error("permission_denied", "Bluetooth scan permission is required.", null)
            return
        }
        val adapter = bluetoothAdapter
        if (adapter == null) {
            result.error("bluetooth_unavailable", "Bluetooth is not available on this device.", null)
            return
        }
        // Android 12+ protects isEnabled with BLUETOOTH_CONNECT, which Atlas
        // does not otherwise need. The scanner-null/failure paths below report
        // Bluetooth-off without asking members for that broader permission.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S && !adapter.isEnabled) {
            result.error("bluetooth_off", "Bluetooth is turned off.", null)
            return
        }
        if (background) {
            stopLocalScan()
            registerBackgroundReceiver()
            context.startForegroundService(Intent(context, SmartAttendanceScanService::class.java))
            SmartAttendanceDetectionQueue.drain(context).forEach(::emitQueuedDetection)
            currentBackgroundMode = true
            result.success(null)
            return
        }

        drainQueuedDetections()
        stopBackgroundService()
        val scanner = adapter.bluetoothLeScanner
        if (scanner == null) {
            result.error("scanner_unavailable", "BLE scanner is unavailable.", null)
            return
        }

        stopLocalScan()
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, scanResult: ScanResult) {
                emit(scanResult)
            }

            override fun onBatchScanResults(results: MutableList<ScanResult>) {
                results.forEach(::emit)
            }

            override fun onScanFailed(errorCode: Int) {
                eventSink?.success(mapOf("diagnostic" to "BLE scan failed with code $errorCode.", "detectedAt" to System.currentTimeMillis(), "source" to if (background) "android_background_ble" else "android_foreground_ble"))
            }
        }
        scanCallback = callback
        currentBackgroundMode = background
        scanner.startScan(
            listOf(
                ScanFilter.Builder().setServiceUuid(serviceUuid).build(),
                ScanFilter.Builder().setManufacturerData(
                    SmartAttendanceScanContract.IBEACON_COMPANY_ID,
                    byteArrayOf(0x02, 0x15),
                    byteArrayOf(0xff.toByte(), 0xff.toByte()),
                ).build(),
            ),
            ScanSettings.Builder()
                .setScanMode(if (background) ScanSettings.SCAN_MODE_LOW_POWER else ScanSettings.SCAN_MODE_LOW_LATENCY)
                .setCallbackType(ScanSettings.CALLBACK_TYPE_ALL_MATCHES)
                .setReportDelay(if (background) BACKGROUND_REPORT_DELAY_MS else 0L)
                .build(),
            callback,
        )
        result.success(null)
    }

    @SuppressLint("MissingPermission")
    fun stop(result: MethodChannel.Result?) {
        stopLocalScan()
        stopBackgroundService()
        SmartAttendanceBackgroundConfigStore(context).clear()
        SmartAttendanceNativeSessionStore(context).clear()
        result?.success(null)
    }

    fun detach() {
        stopLocalScan()
        unregisterBackgroundReceiver()
        eventSink = null
    }

    @SuppressLint("MissingPermission")
    private fun stopLocalScan() {
        val callback = scanCallback
        if (callback != null && hasScanPermission()) {
            bluetoothAdapter?.bluetoothLeScanner?.stopScan(callback)
        }
        scanCallback = null
        currentBackgroundMode = false
    }

    private fun registerBackgroundReceiver() {
        if (receiverRegistered) return
        val filter = IntentFilter(SmartAttendanceScanContract.ACTION_DETECTION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(backgroundReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            context.registerReceiver(backgroundReceiver, filter)
        }
        receiverRegistered = true
    }

    private fun unregisterBackgroundReceiver() {
        if (!receiverRegistered) return
        runCatching { context.unregisterReceiver(backgroundReceiver) }
        receiverRegistered = false
    }

    private fun stopBackgroundService() {
        context.startService(
            Intent(context, SmartAttendanceScanService::class.java)
                .setAction(SmartAttendanceScanService.ACTION_STOP),
        )
        unregisterBackgroundReceiver()
    }

    private fun drainQueuedDetections() {
        SmartAttendanceDetectionQueue.drain(context).forEach(::emitQueuedDetection)
    }

    private fun emitQueuedDetection(queued: Map<String, Any>) {
        emitPayload(
            queued[SmartAttendanceScanContract.EXTRA_SERVICE_DATA] as? ByteArray,
            queued[SmartAttendanceScanContract.EXTRA_HUB_ID] as? Long,
            queued.getValue(SmartAttendanceScanContract.EXTRA_RSSI) as Int,
            queued.getValue(SmartAttendanceScanContract.EXTRA_DETECTED_AT) as Long,
            "android_background_native",
        )
    }

    private fun emit(result: ScanResult) {
        val record = result.scanRecord ?: return
        val serviceData = record.getServiceData(serviceUuid)
        val hubId = record.getManufacturerSpecificData(SmartAttendanceScanContract.IBEACON_COMPANY_ID)
            ?.let(SmartAttendanceNativeProtocol::decodeIBeacon)?.hubId
        if (serviceData == null && hubId == null) return
        emitPayload(
            serviceData,
            hubId,
            result.rssi,
            System.currentTimeMillis(),
            if (currentBackgroundMode) "android_background_ble" else "android_foreground_ble",
        )
    }

    private fun emitPayload(serviceData: ByteArray?, hubId: Long?, rssi: Int, detectedAt: Long, source: String) {
        eventSink?.success(
            buildMap<String, Any?> {
                put("eventType", if (hubId != null) "beacon_presence" else "service_presence")
                put("serviceUuid", ATLAS_SERVICE_UUID)
                put("serviceData", serviceData)
                put("hubId", hubId)
                put("rssi", rssi)
                put("detectedAt", detectedAt)
                put("source", source)
            },
        )
    }

    private fun hasScanPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED
        } else {
            context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        }
    }

    companion object {
        private const val ATLAS_SERVICE_UUID = SmartAttendanceScanContract.ATLAS_SERVICE_UUID
        private const val BACKGROUND_REPORT_DELAY_MS = 15000L
    }
}
