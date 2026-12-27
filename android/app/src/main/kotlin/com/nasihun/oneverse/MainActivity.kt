package com.nasihun.oneverse

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.os.StatFs
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// AudioServiceActivity keeps the Flutter engine shared with the background
// playback service, so the notification and lock screen stay in sync.
class MainActivity : AudioServiceActivity() {
    private var updates: PlayUpdates? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updates = PlayUpdates(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "oneverse/share").setMethodCallHandler { call, result ->
            when (call.method) {
                "whatsapp" -> result.success(
                    shareToWhatsApp(call.argument<String>("path"), call.argument<String>("text") ?: "", call.argument<String>("mime") ?: "text/plain"),
                )
                else -> result.notImplemented()
            }
        }
        // The Library's "free on phone": the space left where the app keeps its files.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "oneverse/storage").setMethodCallHandler { call, result ->
            when (call.method) {
                "free" -> try {
                    result.success(StatFs(filesDir.path).availableBytes)
                } catch (e: Exception) {
                    result.error("statfs", e.message, null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        updates?.stop()
        super.onDestroy()
    }

    /** Opens WhatsApp's share screen, where My status comes first. False when WhatsApp is not installed. */
    private fun shareToWhatsApp(path: String?, text: String, mime: String): Boolean {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            if (path != null) {
                val uri = FileProvider.getUriForFile(this@MainActivity, "$packageName.oneverse.files", File(path))
                putExtra(Intent.EXTRA_STREAM, uri)
                clipData = ClipData.newRawUri("", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            if (text.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, text)
        }
        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            try {
                startActivity(Intent(send).setPackage(pkg))
                return true
            } catch (_: ActivityNotFoundException) {
                // Not installed: try the next one.
            }
        }
        return false
    }
}
