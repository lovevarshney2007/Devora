package com.devora.devora

import android.content.Context
import org.json.JSONArray

/** Local estimates ending at the first real alarm or sustained unlocked use. */
object SleepHistory {
    private const val KEY = "sleepHistory"
    private fun entries(c: Context) = runCatching {
        JSONArray(SleepAlarm.prefs(c).getString(KEY, "[]"))
    }.getOrElse { JSONArray() }

    fun record(c: Context, end: Long) {
        if (SleepAlarm.armedAt(c) == 0L || SleepAlarm.isRinging(c)) return
        val start = SleepAlarm.prefs(c).getLong("asleepAt", 0L)
        if (start <= 0 || end <= start) return
        val old = entries(c)
        val updated = JSONArray().put(JSONArray().put(start).put(end))
        for (i in 0 until minOf(old.length(), 89)) {
            val row = old.optJSONArray(i) ?: continue
            if (row.optLong(0) != start) updated.put(row)
        }
        SleepAlarm.prefs(c).edit().putString(KEY, updated.toString()).apply()
    }

    fun read(c: Context): List<List<Long>> {
        val saved = entries(c)
        return (0 until saved.length()).mapNotNull {
            val row = saved.optJSONArray(it) ?: return@mapNotNull null
            listOf(row.optLong(0), row.optLong(1))
        }
    }
}
