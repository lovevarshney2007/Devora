package com.devora.devora

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.telecom.TelecomManager
import android.view.accessibility.AccessibilityEvent
import android.widget.Toast

/** Optional, user-enabled app guard. Never requests accessibility node access. */
class FocusAccessService : AccessibilityService() {
    private val handler = Handler(Looper.getMainLooper())
    private val refresh = Runnable { applySession() }
    private var deadline = 0L
    private var apps: Set<String> = emptySet()

    override fun onServiceConnected() {
        connected = this
        applySession()
    }

    private fun applySession() {
        handler.removeCallbacks(refresh)
        val prefs = getSharedPreferences(PREFS, MODE_PRIVATE)
        deadline = prefs.getLong("end", 0L)
        val left = deadline - System.currentTimeMillis()
        val protectedApps = exclusions(this)
        apps = if (left > 0) prefs.getStringSet("apps", emptySet()).orEmpty()
            .filterNot { it in protectedApps }.toSet() else emptySet()
        val info = serviceInfo ?: return
        setServiceInfo(info.apply {
            // An empty package filter means all packages, so use only our own while idle.
            packageNames = if (apps.isEmpty()) arrayOf(packageName) else apps.toTypedArray()
            eventTypes = if (apps.isEmpty()) 0 else AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED
        })
        if (left > 0) handler.postDelayed(refresh, left)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        if (!shouldRedirect(event.packageName?.toString(), apps, deadline,
                System.currentTimeMillis(), getSystemService(AudioManager::class.java).mode)) return
        if (performGlobalAction(GLOBAL_ACTION_HOME)) {
            Toast.makeText(this, "Strict focus is on. Pause in Devora to open this app.", Toast.LENGTH_SHORT).show()
        }
    }

    override fun onInterrupt() = Unit
    override fun onUnbind(intent: Intent?): Boolean {
        if (connected === this) connected = null
        handler.removeCallbacks(refresh)
        return super.onUnbind(intent)
    }
    override fun onDestroy() {
        handler.removeCallbacks(refresh)
        if (connected === this) connected = null
        super.onDestroy()
    }

    companion object {
        private const val PREFS = "strict_focus"
        private var connected: FocusAccessService? = null
        private fun exclusions(c: Context): Set<String?> = with(c) {
            val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
                .resolveActivity(packageManager)?.packageName
            val dialer = getSystemService(TelecomManager::class.java)?.defaultDialerPackage
            setOf(packageName, home, dialer, "android", "com.android.settings",
                "com.android.systemui", "com.android.phone", "com.android.emergency",
                "com.google.android.dialer", "com.android.dialer", "com.android.permissioncontroller",
                "com.google.android.permissioncontroller")
        }

        @Suppress("DEPRECATION")
        fun choices(c: Context): Map<String, String> {
            val excluded = exclusions(c)
            val query = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            return c.packageManager.queryIntentActivities(query, 0)
                .filterNot { it.activityInfo.packageName in excluded }
                .associate { it.activityInfo.packageName to it.loadLabel(c.packageManager).toString() }
        }

        fun available() = connected != null
        fun sync(c: Context, end: Long, packages: List<String>) {
            c.getSharedPreferences(PREFS, MODE_PRIVATE).edit()
                .putLong("end", end).putStringSet("apps", packages.toSet()).apply()
            connected?.applySession()
        }
    }
}

internal fun shouldRedirect(
    opened: String?, selected: Set<String>, end: Long, now: Long, mode: Int,
) = opened != null && opened in selected && now < end && mode == AudioManager.MODE_NORMAL
