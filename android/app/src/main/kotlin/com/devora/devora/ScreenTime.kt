package com.devora.devora

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process

/** Per-app foreground time from UsageStatsManager (needs Usage Access). */
object ScreenTime {
    fun hasAccess(c: Context): Boolean {
        val ops = c.getSystemService(AppOpsManager::class.java)
        val mode = if (Build.VERSION.SDK_INT >= 29) {
            ops.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.packageName,
            )
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    /**
     * Foreground milliseconds per package in [start, end).
     *
     * Only one app is in the foreground at a time, so this follows a single
     * "current app": a resume switches to that app, and a pause of it, the
     * screen turning off, the lock screen or a shutdown ends it. Apps that
     * resume without a matching pause (multi-activity apps, screen off) can
     * no longer pile up, and the total can't exceed the time that passed.
     */
    fun usage(c: Context, start: Long, end: Long): List<Map<String, Any>> {
        val usm = c.getSystemService(UsageStatsManager::class.java)
        val events = usm.queryEvents(start, end)
        val total = HashMap<String, Long>()
        var current: String? = null
        var since = 0L
        var seenAny = false

        fun close(at: Long) {
            val pkg = current ?: return
            total[pkg] = (total[pkg] ?: 0L) + (at - since).coerceAtLeast(0)
            current = null
        }

        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val t = e.timeStamp
            when (e.eventType) {
                UsageEvents.Event.ACTIVITY_RESUMED -> {
                    val pkg = e.packageName ?: continue
                    if (pkg != current) {
                        close(t)
                        current = pkg
                        since = t
                    }
                    seenAny = true
                }
                UsageEvents.Event.ACTIVITY_PAUSED,
                UsageEvents.Event.ACTIVITY_STOPPED -> {
                    val pkg = e.packageName ?: continue
                    if (pkg == current) {
                        close(t)
                    } else if (!seenAny && e.eventType == UsageEvents.Event.ACTIVITY_PAUSED) {
                        // First event of the window: this app was already open.
                        current = pkg
                        since = start
                        close(t)
                    }
                    seenAny = true
                }
                UsageEvents.Event.SCREEN_NON_INTERACTIVE,
                UsageEvents.Event.KEYGUARD_SHOWN,
                UsageEvents.Event.DEVICE_SHUTDOWN -> {
                    close(t)
                    seenAny = true
                }
            }
        }
        // Still in the foreground at the end of the window.
        close(minOf(end, System.currentTimeMillis()))

        val pm = c.packageManager
        val skip = setOf(c.packageName, launcher(c), "com.android.systemui")
        return total
            .filter { (pkg, ms) -> ms >= 1000 && pkg !in skip }
            .map { (pkg, ms) ->
                mapOf("package" to pkg, "label" to label(pm, pkg), "ms" to ms)
            }
    }

    private fun launcher(c: Context): String? {
        val i = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        return c.packageManager.resolveActivity(i, PackageManager.MATCH_DEFAULT_ONLY)
            ?.activityInfo?.packageName
    }

    private fun label(pm: PackageManager, pkg: String): String = try {
        pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
    } catch (_: PackageManager.NameNotFoundException) {
        pkg
    }
}
