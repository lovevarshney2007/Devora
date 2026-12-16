package com.devora.devora

import android.app.NotificationManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        showOverLockScreenIfRinging()
    }

    override fun onStop() {
        WakeAudio.stopPreview()
        super.onStop()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        showOverLockScreenIfRinging()
        if (intent.getBooleanExtra(SleepAlarm.EXTRA_WAKE, false)) {
            channel?.invokeMethod("openWake", null)
        }
    }

    /** The wake-up alarm opens the app on top of the lock screen. */
    private fun showOverLockScreenIfRinging() {
        val wake = intent?.getBooleanExtra(SleepAlarm.EXTRA_WAKE, false) == true ||
            SleepAlarm.isRinging(this)
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(wake)
            setTurnScreenOn(wake)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "devora/sleep_alarm")
        channel!!.setMethodCallHandler { call, result ->
                val c = applicationContext
                when (call.method) {
                    "configure" -> {
                        SleepAlarm.saveConfig(
                            c,
                            SleepAlarm.Config(
                                enabled = call.argument<Boolean>("enabled") ?: false,
                                startMin = call.argument<Int>("startMin") ?: (21 * 60),
                                endMin = call.argument<Int>("endMin") ?: (5 * 60),
                                sleepMin = call.argument<Int>("sleepMin") ?: (6 * 60),
                                latestMin = call.argument<Int>("latestMin") ?: -1,
                                intervalMin = call.argument<Int>("intervalMin") ?: 5,
                                tone = call.argument<String>("tone") ?: "pulse",
                                volume = call.argument<Int>("volume") ?: 80,
                            ),
                        )
                        result.success(null)
                    }
                    "history" -> result.success(SleepHistory.read(c))
                    "status" -> {
                        val p = SleepAlarm.prefs(c)
                        val nm = getSystemService(NotificationManager::class.java)
                        result.success(
                            mapOf(
                                "ringing" to SleepAlarm.isRinging(c),
                                "armedAt" to SleepAlarm.armedAt(c),
                                "asleepAt" to p.getLong("asleepAt", 0L),
                                "monitoring" to SleepMonitorService.running,
                                "canExact" to SleepAlarm.canExact(c),
                                "canFullScreen" to
                                    (Build.VERSION.SDK_INT < 34 || nm.canUseFullScreenIntent()),
                            ),
                        )
                    }
                    "dismiss" -> {
                        SleepAlarm.dismiss(c)
                        intent?.removeExtra(SleepAlarm.EXTRA_WAKE)
                        showOverLockScreenIfRinging()
                        result.success(null)
                    }
                    "preview" -> {
                        WakeAudio.play(c, call.argument<String>("tone") ?: "pulse",
                            call.argument<Int>("volume") ?: 80, preview = true)
                        result.success(null)
                    }
                    "stopPreview" -> {
                        WakeAudio.stopPreview()
                        result.success(null)
                    }
                    "test" -> {
                        SleepAlarm.test(c, (call.argument<Int>("delaySec") ?: 10) * 1000L)
                        result.success(null)
                    }
                    "openFullScreenSettings" -> {
                        if (Build.VERSION.SDK_INT >= 34) {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                                    Uri.parse("package:$packageName"),
                                ),
                            )
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "devora/focus")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "available" -> result.success(FocusAccessService.available())
                    "choices" -> Thread {
                        val apps = runCatching { FocusAccessService.choices(applicationContext) }
                        runOnUiThread {
                            apps.fold({ result.success(it) }, { result.error("apps", "Cannot load apps", null) })
                        }
                    }.start()
                    "settings" -> {
                        startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        result.success(null)
                    }
                    "sync" -> {
                        FocusAccessService.sync(applicationContext,
                            call.argument<Number>("end")?.toLong() ?: 0L,
                            call.argument<List<String>>("apps").orEmpty())
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "devora/screen_time")
            .setMethodCallHandler { call, result ->
                val c = applicationContext
                when (call.method) {
                    "hasAccess" -> result.success(ScreenTime.hasAccess(c))
                    "openSettings" -> {
                        startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
                        result.success(null)
                    }
                    "usage" -> {
                        if (!ScreenTime.hasAccess(c)) {
                            result.error("no_access", "Usage access not granted", null)
                        } else {
                            val start = call.argument<Number>("start")!!.toLong()
                            val end = call.argument<Number>("end")!!.toLong()
                            // Event queries can take a moment: keep them off the UI thread.
                            Thread {
                                val data = try {
                                    ScreenTime.usage(c, start, end)
                                } catch (e: Exception) {
                                    null
                                }
                                runOnUiThread {
                                    if (data == null) {
                                        result.error("failed", "Couldn't read usage", null)
                                    } else {
                                        result.success(data)
                                    }
                                }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
