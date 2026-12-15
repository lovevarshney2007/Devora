package com.devora.devora

import android.app.Service
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log

/** Only app resources are used, so a deleted Android ringtone cannot silence playback. */
object WakeAudio {
    private val handler = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var previewing = false
    private val endPreview = Runnable { stopPreview() }

    fun play(c: Context, tone: String, volume: Int, preview: Boolean) {
        if (preview && SleepAlarm.isRinging(c)) return
        stop()
        val resource = when (tone) {
            "bells" -> R.raw.wake_bells
            "sunrise" -> R.raw.wake_sunrise
            else -> R.raw.wake_pulse
        }
        val audio = MediaPlayer()
        player = audio
        previewing = preview
        try {
            audio.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            audio.setWakeMode(c, PowerManager.PARTIAL_WAKE_LOCK)
            c.resources.openRawResourceFd(resource).use {
                audio.setDataSource(it.fileDescriptor, it.startOffset, it.length)
            }
            val gain = volume.coerceIn(10, 100) / 100f
            audio.setVolume(gain, gain)
            audio.isLooping = true
            audio.setOnErrorListener { failed, what, extra ->
                Log.e("WakeAudio", "Playback failed ($what, $extra)")
                if (player === failed) stop()
                true
            }
            audio.prepare()
            audio.start()
            if (preview) handler.postDelayed(endPreview, 4000)
        } catch (e: Exception) {
            stop()
            throw e
        }
    }

    fun stopPreview() {
        if (previewing) stop()
    }

    fun stop() {
        handler.removeCallbacks(endPreview)
        player?.release()
        player = null
        previewing = false
    }
}

/** Keeps audio alive when the screen is locked or the Flutter UI is gone. */
class WakeAudioService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val timeout = Runnable { stopSelf() }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(SleepAlarm.NOTIF_RING, SleepAlarm.ringNotification(this))
        if (!SleepAlarm.isRinging(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        val cfg = SleepAlarm.config(this)
        try {
            WakeAudio.play(this, cfg.tone, cfg.volume, preview = false)
        } catch (e: Exception) {
            Log.e("WakeAudio", "Unable to play wake tone", e)
        }
        handler.removeCallbacks(timeout)
        handler.postDelayed(timeout, SleepAlarm.RING_MS)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(timeout)
        WakeAudio.stop()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?) = null
}
