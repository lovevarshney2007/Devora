package com.devora.devora

import android.media.AudioManager
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FocusPolicyTest {
    private val selected = setOf("example.social")

    @Test fun onlySelectedAppsDuringAnActiveTimer() {
        assertTrue(shouldRedirect("example.social", selected, 500L, 499L, AudioManager.MODE_NORMAL))
        assertFalse(shouldRedirect("example.reader", selected, 500L, 499L, AudioManager.MODE_NORMAL))
        assertFalse(shouldRedirect("example.social", selected, 500L, 500L, AudioManager.MODE_NORMAL))
        assertFalse(shouldRedirect("example.social", selected, 0L, 1L, AudioManager.MODE_NORMAL))
    }

    @Test fun callsAreNeverRedirected() {
        for (mode in listOf(AudioManager.MODE_RINGTONE, AudioManager.MODE_IN_CALL, AudioManager.MODE_IN_COMMUNICATION)) {
            assertFalse(shouldRedirect("example.social", selected, 500L, 1L, mode))
        }
    }
}
