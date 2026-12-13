package com.devora.devora

import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import java.text.DateFormat
import java.util.Date

/**
 * Runs only during the sleep window (and while a wake alarm is armed). Screen
 * on/off broadcasts can't be declared in the manifest, so a running service
 * is the only way to hear them.
 */
class SleepMonitorService : Service() {
    private var windowOver = false

    private val screen = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            when (i.action) {
                Intent.ACTION_SCREEN_OFF -> SleepAlarm.arm(c, System.currentTimeMillis())
                Intent.ACTION_SCREEN_ON -> {
                    SleepAlarm.disarm(c)
                    if (windowOver) stopSelf()
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        running = true
        SleepAlarm.ensureChannels(this)
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(screen, filter, RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(screen, filter)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = buildNotification(this)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(
                SleepAlarm.NOTIF_WATCH, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(SleepAlarm.NOTIF_WATCH, n)
        }
        if (intent?.action == ACTION_WINDOW_ENDED) {
            windowOver = true
            if (SleepAlarm.armedAt(this) == 0L) stopSelf()
            return START_NOT_STICKY
        }
        // Already asleep with the screen off when the window opened.
        val pm = getSystemService(PowerManager::class.java)
        if (!pm.isInteractive && SleepAlarm.armedAt(this) == 0L) {
            SleepAlarm.arm(this, System.currentTimeMillis())
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        unregisterReceiver(screen)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val ACTION_WINDOW_ENDED = "window_ended"

        @Volatile
        var running = false
            private set

        fun windowEnded(c: Context) {
            if (!running) return
            val i = Intent(c, SleepMonitorService::class.java).setAction(ACTION_WINDOW_ENDED)
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
        }

        /** Updates the ongoing notification text after arm/disarm. */
        fun refresh(c: Context) {
            if (!running) return
            c.getSystemService(NotificationManager::class.java)
                .notify(SleepAlarm.NOTIF_WATCH, buildNotification(c))
        }

        private fun buildNotification(c: Context): android.app.Notification {
            val armed = SleepAlarm.armedAt(c)
            val text = if (armed > 0) {
                "Alarm set for " + DateFormat.getTimeInstance(DateFormat.SHORT).format(Date(armed))
            } else {
                "Will set an alarm when your screen goes off"
            }
            val open = PendingIntent.getActivity(
                c, 3, Intent(c, MainActivity::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            return NotificationCompat.Builder(c, SleepAlarm.CH_WATCH)
                .setSmallIcon(R.drawable.ic_stat_devora)
                .setContentTitle("Auto wake alarm is on")
                .setContentText(text)
                .setOngoing(true)
                .setSilent(true)
                .setPriority(NotificationCompat.PRIORITY_MIN)
                .setContentIntent(open)
                .build()
        }
    }
}
