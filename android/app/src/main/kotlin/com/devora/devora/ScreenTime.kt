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
     * Foreground milliseconds per package in [start, end), paired from
     * resume/pause events so time is clipped exactly to the window.
     */
    fun usage(c: Context, start: Long, end: Long): List<Map<String, Any>> {
        val usm = c.getSystemService(UsageStatsManager::class.java)
        val events = usm.queryEvents(start, end)
        val openSince = HashMap<String, Long>()
        val total = HashMap<String, Long>()
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val pkg = e.packageName ?: continue
            when (e.eventType) {
                UsageEvents.Event.ACTIVITY_RESUMED -> openSince.putIfAbsent(pkg, e.timeStamp)
                UsageEvents.Event.ACTIVITY_PAUSED -> {
                    val from = openSince.remove(pkg)
                    // A pause with no resume in range: the app was already open.
                    val s = from ?: if (total.containsKey(pkg)) continue else start
                    total[pkg] = (total[pkg] ?: 0L) + (e.timeStamp - s).coerceAtLeast(0)
                }
            }
        }
        // Still in the foreground at the end of the window.
        val now = minOf(end, System.currentTimeMillis())
        for ((pkg, from) in openSince) {
            total[pkg] = (total[pkg] ?: 0L) + (now - from).coerceAtLeast(0)
        }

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
