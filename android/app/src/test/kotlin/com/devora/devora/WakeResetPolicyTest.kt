package com.devora.devora

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WakeResetPolicyTest {
    private val timer = WakeResetPolicy()

    @Test fun lockScreenNotificationsNeverCount() {
        assertNull(timer.update(0, true, false, false))
        assertNull(timer.update(420_000, true, false, false))
        assertEquals(300_000L, timer.update(430_000, true, true, false))
    }

    @Test fun shortUnlocksDoNotAccumulate() {
        timer.update(0, true, true, false)
        assertNull(timer.update(240_000, false, true, false))
        assertEquals(300_000L, timer.update(250_000, true, true, false))
        assertEquals(60_000L, timer.update(490_000, true, true, false))
    }

    @Test fun callInterruptsActiveUseAndProximityWakesDoNotCount() {
        timer.update(0, true, true, false)
        assertNull(timer.update(299_999, true, true, true))
        assertNull(timer.update(360_000, false, true, true))
        assertNull(timer.update(1_200_000, true, true, true))
        assertEquals(300_000L, timer.update(1_201_000, true, true, false))
        assertEquals(1L, timer.update(1_500_999, true, true, false))
        assertEquals(0L, timer.update(1_501_000, true, true, false))
    }

    @Test fun relockingRestartsGraceEvenIfDisplayStaysOn() {
        timer.update(0, true, true, false)
        assertNull(timer.update(180_000, true, false, false))
        assertEquals(300_000L, timer.update(400_000, true, true, false))
    }
}
