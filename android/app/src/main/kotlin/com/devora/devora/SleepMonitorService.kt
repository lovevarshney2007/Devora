package com.devora.devora

import android.app.KeyguardManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import java.text.DateFormat
import java.util.Date

/**
 * Runs only during the sleep window (and while a wake alarm is armed). Screen
 * on/off broadcasts can't be declared in the manifest, so a running service
 * is the only way to hear them.
 */
class SleepMonitorService : Service() {
    private val reset = WakeResetPolicy()
    private val handler = Handler(Looper.getMainLooper())
    private val check = Runnable { updateUsage() }
    private val audio by lazy { getSystemService(AudioManager::class.java) }
    private val power by lazy { getSystemService(PowerManager::class.java) }
    private val keyguard by lazy { getSystemService(KeyguardManager::class.java) }
    private var removeModeListener: (() -> Unit)? = null

    private val screen = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            when (i.action) {
                Intent.ACTION_SCREEN_OFF -> {
                    updateUsage(interactive = false)
                    SleepAlarm.arm(c, System.currentTimeMillis())
                }
                Intent.ACTION_SCREEN_ON, Intent.ACTION_USER_PRESENT -> updateUsage()
            }
        }
    }

    // Android exposes screen and keyguard state, not other apps' touch events.
    // Treat all non-normal audio modes (including ringing and VoIP) conservatively.
    private fun updateUsage(
        interactive: Boolean = power.isInteractive,
        mode: Int = audio.mode,
    ) {
        handler.removeCallbacks(check)
        val armed = SleepAlarm.armedAt(this)
        val watching = interactive && armed > 0 && !SleepAlarm.isRinging(this)
        val remaining = reset.update(
            SystemClock.elapsedRealtime(), watching,
            !keyguard.isKeyguardLocked && !keyguard.isDeviceLocked,
            mode != AudioManager.MODE_NORMAL,
        )
        if (!watching) return
        if (remaining == 0L) {
            // Never cancel a wake-up that is already due or ringing.
            val now = System.currentTimeMillis()
            if (now >= armed) return
            SleepHistory.record(this, now - WakeResetPolicy.GRACE_MS)
            SleepAlarm.disarm(this)
            if (!SleepAlarm.inWindow(SleepAlarm.config(this), now)) stopSelf()
            return
        }
        // Older Android versions lack mode callbacks. Also recheck keyguard
        // transitions that don't emit USER_PRESENT. Never poll with screen off.
        val delay = if (Build.VERSION.SDK_INT >= 31 && remaining != null) {
            remaining
        } else {
            minOf(remaining ?: 5000L, 5000L)
        }
        handler.postDelayed(check, delay)
    }

    override fun onCreate() {
        super.onCreate()
        running = true
        SleepAlarm.ensureChannels(this)
        if (Build.VERSION.SDK_INT >= 31) {
            val listener = AudioManager.OnModeChangedListener { mode ->
                updateUsage(mode = mode)
            }
            audio.addOnModeChangedListener(mainExecutor, listener)
            removeModeListener = { audio.removeOnModeChangedListener(listener) }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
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
            if (SleepAlarm.armedAt(this) == 0L) stopSelf()
            return START_NOT_STICKY
        }
        // Already asleep with the screen off when the window opened.
        updateUsage()
        if (!power.isInteractive && SleepAlarm.armedAt(this) == 0L) {
            SleepAlarm.arm(this, System.currentTimeMillis())
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        removeModeListener?.invoke()
        handler.removeCallbacks(check)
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
