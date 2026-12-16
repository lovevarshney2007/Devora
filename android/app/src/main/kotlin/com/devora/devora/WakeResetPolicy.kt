package com.devora.devora

/** A new uninterrupted, unlocked interval is required after every call or lock. */
internal class WakeResetPolicy {
    companion object { const val GRACE_MS = 5 * 60_000L }
    private var since: Long? = null

    /** Uses elapsed realtime so a wall-clock change cannot shorten the grace period. */
    fun update(now: Long, interactive: Boolean, unlocked: Boolean, inCall: Boolean): Long? {
        if (!interactive || !unlocked || inCall) {
            since = null
            return null
        }
        val start = since ?: now.also { since = it }
        return (start + GRACE_MS - now).coerceAtLeast(0L)
    }
}
