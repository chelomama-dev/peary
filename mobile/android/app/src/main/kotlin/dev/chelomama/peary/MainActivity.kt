package dev.chelomama.peary

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.os.Bundle
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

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
        // The other end of ChannelPdfOpener.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.chelomama.peary/files")
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                if (call.method == "openPdf" && path != null) {
                    openPdf(path, result)
                } else {
                    result.notImplemented()
                }
            }
        configureDeviceSettings(flutterEngine)
    }

    /**
     * The screens that keep the location task alive (ADR 0011), the other end
     * of ChannelDeviceSettings. Answers which screen opened. It never asks for
     * REQUEST_IGNORE_BATTERY_OPTIMIZATIONS: the user changes it themselves.
     */
    private fun configureDeviceSettings(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.chelomama.peary/device_settings")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "brand" -> result.success("${Build.MANUFACTURER} ${Build.BRAND}")
                    "openAutostart" -> result.success(
                        openFirst(
                            "autostart" to Intent().setComponent(
                                ComponentName(
                                    "com.miui.securitycenter",
                                    "com.miui.permcenter.autostart.AutoStartManagementActivity",
                                ),
                            ),
                        ),
                    )
                    "openBatterySaver" -> result.success(
                        openFirst(
                            "batterySaver" to Intent().setComponent(
                                ComponentName(
                                    "com.miui.powerkeeper",
                                    "com.miui.powerkeeper.ui.HiddenAppsConfigActivity",
                                ),
                            )
                                .putExtra("package_name", packageName)
                                .putExtra("package_label", applicationInfo.loadLabel(packageManager).toString()),
                        ),
                    )
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Tries the brand's own screen only on that brand, then Peary's page in
     * the system settings.
     */
    private fun openFirst(vararg candidates: Pair<String, Intent>): String {
        val isXiaomi = listOf(Build.MANUFACTURER, Build.BRAND)
            .any { it.lowercase().let { name -> "xiaomi" in name || "redmi" in name || "poco" in name } }
        val appDetails = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
            .setData(Uri.fromParts("package", packageName, null))
        val all = (if (isXiaomi) candidates.toList() else emptyList()) + ("appDetails" to appDetails)
        for ((name, intent) in all) {
            try {
                startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return name
            } catch (_: ActivityNotFoundException) {
                // Not on this phone: the next one.
            } catch (_: SecurityException) {
                // Not exported on this version: the next one.
            }
        }
        return "none"
    }

    /** Only files the provider covers (the downloaded attachments) can be opened. */
    private fun openPdf(path: String, result: MethodChannel.Result) {
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.attachments", File(path))
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/pdf")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
            )
            result.success(null)
        } catch (_: ActivityNotFoundException) {
            result.error("no_app", "No app opens PDF files", null)
        } catch (_: IllegalArgumentException) {
            result.error("not_allowed", "The file is not an attachment", null)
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
