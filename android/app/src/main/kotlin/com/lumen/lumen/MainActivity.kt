package com.lumen.lumen

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.webkit.CookieManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val CHANNEL = "com.lumen.lumen/secure_vault"
        private const val APP_INFO_CHANNEL = "com.lumen.lumen/app_info"
        private const val KEY_ALIAS = "lumen_session_aes_key"
        private const val PREFS_NAME = "lumen_secure_vault"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_TAG_BITS = 128
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_INFO_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> {
                        try {
                            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageInfo(
                                    packageName,
                                    PackageManager.PackageInfoFlags.of(0),
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageInfo(packageName, 0)
                            }
                            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pkgInfo.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                pkgInfo.versionCode.toLong()
                            }
                            result.success(
                                mapOf(
                                    "versionName" to (pkgInfo.versionName ?: "1.0.0"),
                                    "versionCode" to versionCode.toInt(),
                                ),
                            )
                        } catch (e: Exception) {
                            result.error("APP_INFO_ERROR", e.message, null)
                        }
                    }

                    "openExternalUrl" -> {
                        val rawUrl = call.argument<String>("url")?.trim()
                        val uri = rawUrl?.let { Uri.parse(it) }
                        val host = uri?.host?.lowercase() ?: ""
                        val allowedHosts = setOf(
                            "github.com",
                            "objects.githubusercontent.com",
                            "release-assets.githubusercontent.com",
                        )
                        if (uri == null || uri.scheme != "https" || host !in allowedHosts) {
                            result.error("INVALID_URL", "Blocked untrusted or non-HTTPS URL", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_URL_FAILED", e.message, null)
                        }
                    }

                    "getWebViewCookies" -> {
                        val rawUrl = call.argument<String>("url")?.trim()
                        val uri = rawUrl?.let { Uri.parse(it) }
                        val host = uri?.host?.lowercase() ?: ""
                        val allowedHosts = setOf(
                            "music.youtube.com",
                            "www.youtube.com",
                            "youtube.com",
                        )
                        if (uri == null || uri.scheme != "https" || host !in allowedHosts) {
                            result.error("INVALID_URL", "Blocked untrusted cookie URL", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val cm = CookieManager.getInstance()
                            cm.flush()
                            result.success(cm.getCookie(rawUrl) ?: "")
                        } catch (e: Exception) {
                            result.error("COOKIE_READ_FAILED", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "write" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key.isNullOrBlank() || value == null) {
                            result.error("INVALID_ARGS", "key and value required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val encrypted = encryptString(value)
                            getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                                .edit()
                                .putString(key, encrypted)
                                .apply()
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("VAULT_WRITE_FAILED", e.message, null)
                        }
                    }

                    "read" -> {
                        val key = call.argument<String>("key")
                        if (key.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "key required", null)
                            return@setMethodCallHandler
                        }
                        val stored = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                            .getString(key, null)
                        if (stored.isNullOrEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(decryptString(stored))
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }

                    "delete" -> {
                        val key = call.argument<String>("key")
                        if (key.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "key required", null)
                            return@setMethodCallHandler
                        }
                        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                            .edit()
                            .remove(key)
                            .apply()
                        result.success(true)
                    }

                    "getWebViewCookies" -> {
                        val rawUrl = call.argument<String>("url")?.trim()
                        val uri = rawUrl?.let { Uri.parse(it) }
                        val host = uri?.host?.lowercase() ?: ""
                        val allowedHosts = setOf(
                            "music.youtube.com",
                            "www.youtube.com",
                            "youtube.com",
                        )
                        if (uri == null || uri.scheme != "https" || host !in allowedHosts) {
                            result.error("INVALID_URL", "Blocked untrusted cookie URL", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val cm = CookieManager.getInstance()
                            cm.flush()
                            result.success(cm.getCookie(rawUrl) ?: "")
                        } catch (e: Exception) {
                            result.error("COOKIE_READ_FAILED", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun getOrCreateSecretKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore",
        )
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    private fun encryptString(plaintext: String): String {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        val ivB64 = Base64.encodeToString(iv, Base64.NO_WRAP)
        val ctB64 = Base64.encodeToString(ciphertext, Base64.NO_WRAP)
        return "$ivB64:$ctB64"
    }

    private fun decryptString(payload: String): String? {
        val parts = payload.split(':')
        if (parts.size != 2) return null
        val iv = Base64.decode(parts[0], Base64.NO_WRAP)
        val ciphertext = Base64.decode(parts[1], Base64.NO_WRAP)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(
            Cipher.DECRYPT_MODE,
            getOrCreateSecretKey(),
            GCMParameterSpec(GCM_TAG_BITS, iv),
        )
        return String(cipher.doFinal(ciphertext), Charsets.UTF_8)
    }
}
