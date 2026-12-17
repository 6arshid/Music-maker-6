package com.sixarshid.musicmaker6

import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    /** Without it, the Wi-Fi chip drops what is sent to everybody. */
    private var hearing: WifiManager.MulticastLock? = null

    /** A pairing link this app was opened with and that nobody took yet. */
    private var link: String? = null

    private external fun initEngine(context: Context)

    override fun onCreate(savedInstanceState: Bundle?) {
        try {
            System.loadLibrary("mm6_engine")
            initEngine(applicationContext)
        } catch (e: UnsatisfiedLinkError) {
            // The app says that there is no engine.
        }
        // Started again from the list of recent apps: the link is old.
        if (savedInstanceState == null && !fromHistory(intent)) link = linkIn(intent)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mm6/device").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "name" -> result.success(deviceName())
                    "hear" -> {
                        hear(call.arguments == true)
                        result.success(null)
                    }
                    "awake" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(null)
                    }
                    "link" -> {
                        result.success(link)
                        link = null
                    }
                    "share" -> result.success(share(call.arguments as String))
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        linkIn(intent)?.let { channel?.invokeMethod("link", it) }
    }

    override fun onDestroy() {
        hear(false)
        super.onDestroy()
    }

    private fun fromHistory(intent: Intent?) =
        (intent?.flags ?: 0) and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0

    private fun linkIn(intent: Intent?): String? =
        intent?.takeIf { it.action == Intent.ACTION_VIEW }?.dataString?.takeIf { it.startsWith("mm6://") }

    private fun deviceName(): String =
        Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME)?.takeIf { it.isNotBlank() }
            ?: Build.MODEL

    private fun hear(on: Boolean) {
        if (on == (hearing != null)) return
        if (on) {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return
            hearing = wifi.createMulticastLock("mm6-sync").apply {
                setReferenceCounted(false)
                acquire()
            }
        } else {
            hearing?.release()
            hearing = null
        }
    }

    /** Hands a file to another app, read only. */
    private fun share(path: String): Boolean = try {
        val uri = FileProvider.getUriForFile(this, "$packageName.files", File(path))
        val type = contentResolver.getType(uri) ?: "application/octet-stream"
        val send = Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        startActivity(Intent.createChooser(send, null))
        true
    } catch (e: Exception) {
        false
    }
}
