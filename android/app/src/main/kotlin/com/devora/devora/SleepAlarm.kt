package com.devora.devora

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat
import java.util.Calendar

/**
 * Auto wake alarm: inside the user's night window, the moment the screen goes
 * off counts as "fell asleep"; the alarm is set for that time + sleep length
 * (capped at the latest wake time). Turning the screen on cancels it. When it
 * fires it rings on the alarm stream and repeats every [intervalMin] minutes
 * until dismissed inside the app.
 */
object SleepAlarm {
    const val EXTRA_WAKE = "devora_wake_alarm"

    private const val PREFS = "devora_sleep_alarm"
    private const val ACTION_WINDOW_START = "com.devora.devora.SLEEP_WINDOW_START"
    private const val ACTION_WINDOW_END = "com.devora.devora.SLEEP_WINDOW_END"
    private const val ACTION_WAKE = "com.devora.devora.SLEEP_WAKE"
    // Separate slot so arming on screen-off can't overwrite a pending test.
    private const val ACTION_TEST = "com.devora.devora.SLEEP_TEST"
    private const val CH_RING = "wake_alarm"
    const val CH_WATCH = "sleep_watch"
    private const val NOTIF_RING = 9001
    const val NOTIF_WATCH = 9002
    private const val RING_MS = 90_000L

    fun prefs(c: Context): SharedPreferences =
        c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ---- config ---------------------------------------------------------

    data class Config(
        val enabled: Boolean,
        val startMin: Int,
        val endMin: Int,
        val sleepMin: Int,
        val latestMin: Int, // -1 = no cap
        val intervalMin: Int,
    )

    fun config(c: Context): Config = prefs(c).let {
        Config(
            it.getBoolean("enabled", false),
            it.getInt("startMin", 21 * 60),
            it.getInt("endMin", 5 * 60),
            it.getInt("sleepMin", 6 * 60),
            it.getInt("latestMin", 8 * 60),
            it.getInt("intervalMin", 5),
        )
    }

    fun saveConfig(c: Context, cfg: Config) {
        prefs(c).edit()
            .putBoolean("enabled", cfg.enabled)
            .putInt("startMin", cfg.startMin)
            .putInt("endMin", cfg.endMin)
            .putInt("sleepMin", cfg.sleepMin)
            .putInt("latestMin", cfg.latestMin)
            .putInt("intervalMin", cfg.intervalMin.coerceIn(1, 60))
            .apply()
        apply(c)
    }

    /** (Re)schedules everything from the saved config. */
    fun apply(c: Context) {
        val cfg = config(c)
        cancel(c, ACTION_WINDOW_START)
        cancel(c, ACTION_WINDOW_END)
        if (!cfg.enabled) {
            disarm(c)
            dismiss(c, restartMonitor = false)
            c.stopService(Intent(c, SleepMonitorService::class.java))
            return
        }
        val now = System.currentTimeMillis()
        exact(c, nextAt(now, cfg.startMin), ACTION_WINDOW_START)
        if (inWindow(cfg, now)) {
            exact(c, nextAt(now, cfg.endMin), ACTION_WINDOW_END)
            startMonitor(c)
        }
    }

    // ---- time math --------------------------------------------------------

    private fun minuteOfDay(t: Long): Int =
        Calendar.getInstance().apply { timeInMillis = t }
            .let { it.get(Calendar.HOUR_OF_DAY) * 60 + it.get(Calendar.MINUTE) }

    fun inWindow(cfg: Config, t: Long): Boolean {
        val m = minuteOfDay(t)
        return if (cfg.startMin <= cfg.endMin) m >= cfg.startMin && m < cfg.endMin
        else m >= cfg.startMin || m < cfg.endMin
    }

    /** Next time strictly after [t] whose minute-of-day is [min]. */
    fun nextAt(t: Long, min: Int): Long {
        val cal = Calendar.getInstance().apply {
            timeInMillis = t
            set(Calendar.HOUR_OF_DAY, min / 60)
            set(Calendar.MINUTE, min % 60)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (cal.timeInMillis <= t) cal.add(Calendar.DAY_OF_YEAR, 1)
        return cal.timeInMillis
    }

    fun wakeTimeFor(cfg: Config, asleepAt: Long): Long {
        var wake = asleepAt + cfg.sleepMin * 60_000L
        if (cfg.latestMin >= 0) wake = minOf(wake, nextAt(asleepAt, cfg.latestMin))
        return maxOf(wake, System.currentTimeMillis() + 60_000L)
    }

    // ---- arming -----------------------------------------------------------

    fun isRinging(c: Context) = prefs(c).getBoolean("ringing", false)
    fun armedAt(c: Context) = prefs(c).getLong("armedAt", 0L)

    /** Screen went off at [offAt]: set the wake alarm if inside the window. */
    fun arm(c: Context, offAt: Long) {
        val cfg = config(c)
        if (!cfg.enabled || isRinging(c) || !inWindow(cfg, offAt)) return
        val wake = wakeTimeFor(cfg, offAt)
        alarmClock(c, wake)
        prefs(c).edit().putLong("armedAt", wake).putLong("asleepAt", offAt).apply()
        SleepMonitorService.refresh(c)
    }

    /** Screen came on: the user is awake, drop the pending alarm. */
    fun disarm(c: Context) {
        if (isRinging(c)) return
        cancel(c, ACTION_WAKE)
        prefs(c).edit().putLong("armedAt", 0L).apply()
        SleepMonitorService.refresh(c)
    }

    fun startMonitor(c: Context) {
        val i = Intent(c, SleepMonitorService::class.java)
        if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
    }

    // ---- ringing ----------------------------------------------------------

    fun ring(c: Context) {
        val cfg = config(c)
        val p = prefs(c)
        p.edit().putBoolean("ringing", true).putLong("armedAt", 0L).apply()
        if (!p.contains("ringStartedAt") || p.getLong("ringStartedAt", 0L) == 0L) {
            p.edit().putLong("ringStartedAt", System.currentTimeMillis()).apply()
        }
        c.stopService(Intent(c, SleepMonitorService::class.java))
        // Ring again after the interval until dismissed in the app.
        alarmClock(c, System.currentTimeMillis() + cfg.intervalMin * 60_000L)
        ensureChannels(c)

        val open = PendingIntent.getActivity(
            c, 1,
            Intent(c, MainActivity::class.java)
                .putExtra(EXTRA_WAKE, true)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val n = NotificationCompat.Builder(c, CH_RING)
            .setSmallIcon(R.drawable.ic_stat_devora)
            .setContentTitle("Good morning! Time to wake up")
            .setContentText("Open Devora and tap “I’m awake” to stop the alarm")
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(open)
            .setFullScreenIntent(open, true)
            .setTimeoutAfter(RING_MS)
            .build()
        n.flags = n.flags or Notification.FLAG_INSISTENT
        c.getSystemService(NotificationManager::class.java).notify(NOTIF_RING, n)
    }

    fun dismiss(c: Context, restartMonitor: Boolean = true) {
        cancel(c, ACTION_WAKE)
        cancel(c, ACTION_TEST)
        prefs(c).edit()
            .putBoolean("ringing", false)
            .putLong("armedAt", 0L)
            .putLong("ringStartedAt", 0L)
            .apply()
        c.getSystemService(NotificationManager::class.java).cancel(NOTIF_RING)
        val cfg = config(c)
        if (restartMonitor && cfg.enabled && inWindow(cfg, System.currentTimeMillis())) {
            startMonitor(c)
        }
    }

    // ---- alarms -----------------------------------------------------------

    private fun pi(c: Context, action: String): PendingIntent =
        PendingIntent.getBroadcast(
            c, action.hashCode(),
            Intent(c, SleepAlarmReceiver::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun am(c: Context) = c.getSystemService(AlarmManager::class.java)

    fun canExact(c: Context) =
        Build.VERSION.SDK_INT < 31 || am(c).canScheduleExactAlarms()

    private fun exact(c: Context, at: Long, action: String) {
        if (canExact(c)) {
            am(c).setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi(c, action))
        } else {
            am(c).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi(c, action))
        }
    }

    private fun alarmClock(c: Context, at: Long, action: String = ACTION_WAKE) {
        if (!canExact(c)) return exact(c, at, action)
        val show = PendingIntent.getActivity(
            c, 2, Intent(c, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        am(c).setAlarmClock(AlarmManager.AlarmClockInfo(at, show), pi(c, action))
    }

    private fun cancel(c: Context, action: String) = am(c).cancel(pi(c, action))

    /** Rings once after [delayMs], for "Test alarm" in Settings. */
    fun test(c: Context, delayMs: Long) =
        alarmClock(c, System.currentTimeMillis() + delayMs, ACTION_TEST)

    fun ensureChannels(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = c.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CH_RING) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CH_RING, "Wake-up alarm", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Rings after your sleep time, even in silent mode"
                    setSound(
                        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build(),
                    )
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 800, 600, 800)
                    setBypassDnd(true)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                },
            )
        }
        if (nm.getNotificationChannel(CH_WATCH) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CH_WATCH, "Sleep watch", NotificationManager.IMPORTANCE_MIN).apply {
                    description = "Shown while the auto wake alarm is watching for sleep"
                    setShowBadge(false)
                },
            )
        }
    }

    fun onAction(c: Context, action: String?) {
        val cfg = config(c)
        when (action) {
            ACTION_WINDOW_START -> {
                if (!cfg.enabled) return
                val now = System.currentTimeMillis()
                exact(c, nextAt(now, cfg.startMin), ACTION_WINDOW_START)
                exact(c, nextAt(now, cfg.endMin), ACTION_WINDOW_END)
                startMonitor(c)
            }
            ACTION_WINDOW_END -> SleepMonitorService.windowEnded(c)
            ACTION_WAKE, ACTION_TEST -> ring(c)
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                if (isRinging(c)) {
                    alarmClock(c, System.currentTimeMillis() + 5_000L)
                } else {
                    val armed = armedAt(c)
                    if (armed > System.currentTimeMillis()) alarmClock(c, armed)
                }
                if (!cfg.enabled) return
                val now = System.currentTimeMillis()
                exact(c, nextAt(now, cfg.startMin), ACTION_WINDOW_START)
                // Starting the service straight from boot is restricted; let the
                // window-start alarm do it a few seconds later.
                if (inWindow(cfg, now)) exact(c, now + 5_000L, ACTION_WINDOW_START)
            }
        }
    }
}

class SleepAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        SleepAlarm.onAction(context.applicationContext, intent.action)
    }
}
