package dev.chelomama.peary

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannel()
    }

    /** The other end of FirebasePushMessaging.clearNotifications. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.chelomama.peary/notifications")
            .setMethodCallHandler { call, result ->
                if (call.method == "cancelAll") {
                    getSystemService(NotificationManager::class.java).cancelAll()
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    /**
     * The channel push notifications arrive on (Android 8+). Creating it again
     * does nothing, and whatever the user changed in it is kept.
     */
    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            getString(R.string.default_notification_channel_id),
            getString(R.string.default_notification_channel_name),
            // Reminders are time sensitive: show them on screen.
            NotificationManager.IMPORTANCE_HIGH,
        )
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }
}
