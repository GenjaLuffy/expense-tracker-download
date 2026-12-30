package com.example.expenses_tracker

import android.content.Intent
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.net.Uri
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "expenses_tracker/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "apps" -> result.success(apps(call.arguments as String))
                    "openApp" -> result.success(openApp(call.arguments as String))
                    "bluetoothAudio" -> result.success(bluetoothAudio())
                    "takeSharedText" -> result.success(takeSharedText())
                    else -> result.notImplemented()
                }
            }
    }

    private fun activities(intent: Intent) =
        packageManager.queryIntentActivities(intent, 0).map { it.activityInfo.packageName }

    private fun apps(kind: String): List<Map<String, String>> {
        val found = when (kind) {
            // Many players never declare themselves a "music app", so also look for
            // apps that offer media playback to car and headset controls.
            "music" -> activities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_MUSIC)) +
                packageManager.queryIntentServices(Intent("android.media.browse.MediaBrowserService"), 0)
                    .map { it.serviceInfo.packageName }
            "maps" -> activities(Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0?q=a")))
            "phone" -> activities(Intent(Intent.ACTION_DIAL, Uri.parse("tel:1")))
            else -> activities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER))
        }
        return found.distinct()
            // Skip ourselves and system services that have nothing to open.
            .filter { it != packageName && packageManager.getLaunchIntentForPackage(it) != null }
            .map {
                val label = packageManager.getApplicationLabel(packageManager.getApplicationInfo(it, 0))
                mapOf("name" to label.toString(), "package" to it)
            }
            .sortedBy { it.getValue("name").lowercase() }
    }

    private fun openApp(name: String): Boolean {
        val intent = packageManager.getLaunchIntentForPackage(name) ?: return false
        startActivity(intent)
        return true
    }

    /** The text waiting from ShareActivity, handed over only once. */
    private fun takeSharedText(): String? {
        val store = getSharedPreferences("share", MODE_PRIVATE)
        val text = store.getString("text", null)
        store.edit().remove("text").apply()
        return text
    }

    private fun bluetoothAudio(): List<String> {
        val types = setOf(
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_BLE_SPEAKER,
        )
        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
        return audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .filter { it.type in types }
            .map { it.productName.toString() }
            .distinct()
    }
}
