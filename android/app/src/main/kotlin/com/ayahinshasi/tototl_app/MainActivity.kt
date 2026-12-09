package com.ayahinshasi.tototl_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "tototl/notification_channels").setMethodCallHandler { call, result ->
            if (call.method != "createChannels") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val manager = getSystemService(NotificationManager::class.java)
                    val names = linkedMapOf(
                        "account" to "Account alerts",
                        "jobs" to "Jobs and opportunities",
                        "applications" to "Applications",
                        "contracts" to "Contracts",
                        "payments" to "Payments",
                        "subscriptions" to "Subscriptions",
                        "messages" to "Messages",
                        "reminders" to "Reminders"
                    )
                    for ((id, name) in names) {
                        val channel = NotificationChannel(
                            id, name, NotificationManager.IMPORTANCE_DEFAULT
                        )
                        channel.description = "TOTOTL $name"
                        manager.createNotificationChannel(channel)
                    }
                }
                result.success(true)
            } catch (error: Exception) {
                result.error("CHANNEL_SETUP_FAILED", error.message, null)
            }
        }
    }
}
