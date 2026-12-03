package com.techybugs.gymatlas.member

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

data class SmartAttendanceBackgroundConfig(
    val baseUrl: String,
    val accessToken: String,
    val gymId: Long,
)

class SmartAttendanceBackgroundConfigStore(context: Context) {
    private val storage = EncryptedBackgroundConfigStore(
        context, "smart_attendance_background_config", "gym_atlas_member_smart_attendance_v1",
    )

    fun save(config: SmartAttendanceBackgroundConfig) {
        val plain = JSONObject()
            .put("baseUrl", config.baseUrl.trimEnd('/'))
            .put("accessToken", config.accessToken)
            .put("gymId", config.gymId)
            .toString()
            .toByteArray(Charsets.UTF_8)
        storage.save(plain)
    }

    fun load(): SmartAttendanceBackgroundConfig? {
        val payload = storage.load() ?: return null
        return runCatching {
            val json = JSONObject(String(payload, Charsets.UTF_8))
            SmartAttendanceBackgroundConfig(
                baseUrl = json.getString("baseUrl"),
                accessToken = json.getString("accessToken"),
                gymId = json.getLong("gymId"),
            )
        }.getOrElse {
            clear()
            null
        }
    }

    fun clear() = storage.clear()
}

internal class EncryptedBackgroundConfigStore(context: Context, prefsName: String, private val keyAlias: String) {
    private val prefs = context.applicationContext.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    @Synchronized
    fun save(bytes: ByteArray) {
        val encrypted = encrypt(bytes)
        prefs.edit().putString(KEY_PAYLOAD, encrypted.first).putString(KEY_IV, encrypted.second).apply()
    }

    @Synchronized
    fun load(): ByteArray? {
        val stored = prefs.all
        val payload = stored[KEY_PAYLOAD] as? String ?: return null
        val iv = stored[KEY_IV] as? String ?: return null
        return runCatching { decrypt(payload, iv) }.getOrNull()
    }

    @Synchronized
    fun clear() {
        prefs.edit().clear().apply()
    }

    private fun encrypt(bytes: ByteArray): Pair<String, String> {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        return Base64.encodeToString(cipher.doFinal(bytes), Base64.NO_WRAP) to
            Base64.encodeToString(cipher.iv, Base64.NO_WRAP)
    }

    private fun decrypt(payload: String, iv: String): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(
            Cipher.DECRYPT_MODE,
            key(),
            GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)),
        )
        return cipher.doFinal(Base64.decode(payload, Base64.NO_WRAP))
    }

    private fun key(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (keyStore.getEntry(keyAlias, null) as? KeyStore.SecretKeyEntry)?.secretKey?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(
                KeyGenParameterSpec.Builder(
                    keyAlias,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setRandomizedEncryptionRequired(true)
                    .build(),
            )
            generateKey()
        }
    }

    companion object {
        private const val KEY_PAYLOAD = "payload"
        private const val KEY_IV = "iv"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
    }
}

data class SmartAttendanceNativeSession(
    val attendanceLogId: Long,
    val hubPublicId: String,
    val checkedInAtMs: Long,
    val lastPresenceAtMs: Long,
    val windowEndsAtMs: Long,
    val checkedOutAtMs: Long? = null,
)

class SmartAttendanceNativeSessionStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun save(session: SmartAttendanceNativeSession) {
        prefs.edit().putString(
            KEY_SESSION,
            JSONObject()
                .put("attendanceLogId", session.attendanceLogId)
                .put("hubPublicId", session.hubPublicId)
                .put("checkedInAtMs", session.checkedInAtMs)
                .put("lastPresenceAtMs", session.lastPresenceAtMs)
                .put("windowEndsAtMs", session.windowEndsAtMs)
                .put("checkedOutAtMs", session.checkedOutAtMs)
                .toString(),
        ).apply()
    }

    fun load(): SmartAttendanceNativeSession? {
        val raw = prefs.getString(KEY_SESSION, null) ?: return null
        return runCatching {
            val json = JSONObject(raw)
            SmartAttendanceNativeSession(
                attendanceLogId = json.getLong("attendanceLogId"),
                hubPublicId = json.getString("hubPublicId"),
                checkedInAtMs = json.getLong("checkedInAtMs"),
                lastPresenceAtMs = json.getLong("lastPresenceAtMs"),
                windowEndsAtMs = json.getLong("windowEndsAtMs"),
                checkedOutAtMs = if (json.isNull("checkedOutAtMs")) null else json.getLong("checkedOutAtMs"),
            )
        }.getOrElse {
            clear()
            null
        }
    }

    fun clear() {
        prefs.edit().clear().apply()
    }

    companion object {
        private const val PREFS = "smart_attendance_native_session"
        private const val KEY_SESSION = "session"
    }
}
