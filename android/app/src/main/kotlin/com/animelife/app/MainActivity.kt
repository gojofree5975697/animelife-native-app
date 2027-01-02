package com.animelife.app

import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.util.Log
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.animelife.app/external"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openExternalPlayer", "openDownload", "openUrl" -> {
                        val rawUrl = call.argument<String>("url")?.trim().orEmpty()
                        if (rawUrl.isEmpty()) {
                            result.error("INVALID_URL", "URL is empty", null)
                            return@setMethodCallHandler
                        }
                        when (call.method) {
                            "openExternalPlayer" -> result.success(openExternalPlayer(rawUrl))
                            "openDownload" -> result.success(openInBrowser(rawUrl, choose = false))
                            
                            else -> result.success(openExternalPlayer(rawUrl, choose = true))
                        }
                    }
                    "getBrightness" -> result.success(getScreenBrightness().toDouble())
                    "setBrightness" -> {
                        val value = call.argument<Number>("value")?.toDouble()
                        if (value == null) {
                            result.error("INVALID_ARGUMENT", "Brightness value is required", null)
                        } else {
                            runOnUiThread {
                                val params = window.attributes
                                params.screenBrightness = value.toFloat().coerceIn(0.01f, 1.0f)
                                window.attributes = params
                                result.success(null)
                            }
                        }
                    }
                    "resetBrightness" -> runOnUiThread {
                        val params = window.attributes
                        params.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                        window.attributes = params
                        result.success(null)
                    }
                    "getVolume" -> {
                        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
                        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val current = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
                        result.success(if (max == 0) 0.0 else current.toDouble() / max)
                    }
                    "setVolume" -> {
                        val value = call.argument<Number>("value")?.toDouble()
                        if (value == null) {
                            result.error("INVALID_ARGUMENT", "Volume value is required", null)
                        } else {
                            val audio = getSystemService(AUDIO_SERVICE) as AudioManager
                            val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                            val target = (value.coerceIn(0.0, 1.0) * max).toInt()
                            audio.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                            result.success(null)
                        }
                    }
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled")
                        if (enabled == null) {
                            result.error("INVALID_ARGUMENT", "Enabled value is required", null)
                        } else {
                            runOnUiThread {
                                if (enabled) {
                                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                } else {
                                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                }
                                result.success(null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getScreenBrightness(): Float {
        val windowBrightness = window.attributes.screenBrightness
        if (windowBrightness >= 0f) return windowBrightness.coerceIn(0.01f, 1f)
        val systemBrightness = Settings.System.getInt(
            contentResolver,
            Settings.System.SCREEN_BRIGHTNESS,
            128
        )
        return (systemBrightness / 255f).coerceIn(0.01f, 1f)
    }

    private fun openExternalPlayer(rawUrl: String, choose: Boolean = false): Boolean {
        val lower = rawUrl.lowercase()

        if (lower.startsWith("intent:")) {
            try {
                val parsed = Intent.parseUri(rawUrl, Intent.URI_INTENT_SCHEME)
                parsed.addCategory(Intent.CATEGORY_BROWSABLE)
                parsed.component = null
                parsed.selector = null
                parsed.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                val fallback = parsed.getStringExtra("browser_fallback_url")
                val dataUri = parsed.data
                val hasHttpData = dataUri != null && (
                    dataUri.scheme.equals("http", ignoreCase = true) ||
                        dataUri.scheme.equals("https", ignoreCase = true)
                    )
                try {
                    startActivity(parsed)
                    return true
                } catch (_: Exception) {
                    if (hasHttpData) return launchVideoChooser(dataUri.toString())
                    if (!fallback.isNullOrBlank()) return openInBrowser(fallback, choose = true)
                }
            } catch (e: Exception) {
                Log.w("AnimeLife", "Failed to parse intent URI", e)
            }
            return false
        }

        if (lower.startsWith("vlc://")) {
            val target = rawUrl.substring(6).trim()
            val normalized = if (target.lowercase().startsWith("http")) target else "http://$target"
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(normalized)).apply {
                setPackage("org.videolan.vlc")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            return try {
                startActivity(intent)
                true
            } catch (_: Exception) {
                launchVideoChooser(normalized)
            }
        }

        return if (choose) {
            openInBrowser(rawUrl, choose = true)
        } else {
            launchVideoChooser(rawUrl)
        }
    }

    private fun launchVideoChooser(url: String): Boolean {
        val uri = Uri.parse(url)
        val viewIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "video/*")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(Intent.createChooser(viewIntent, "Open video with").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: Exception) {
            openInBrowser(url, choose = false)
        }
    }

    private fun openInBrowser(url: String, choose: Boolean): Boolean {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            if (choose) {
                startActivity(Intent.createChooser(intent, "Open with").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } else {
                startActivity(intent)
            }
            true
        } catch (_: Exception) {
            false
        }
    }
}
