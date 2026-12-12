package com.kazi.kazi_mobile

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertChannel()
    }

    /**
     * The channel pushes arrive on (the API sends channel_id "kazi_alerts").
     * High importance: a job request has seconds to be answered, so it makes
     * a sound and peeks in over other apps. Creating it again is a no-op.
     */
    private fun createAlertChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            "kazi_alerts",
            "Jobs and messages",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "New job requests, offers, arrivals and chat"
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }
}
