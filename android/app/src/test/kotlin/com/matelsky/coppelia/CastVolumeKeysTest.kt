package com.matelsky.coppelia

import android.view.KeyEvent.*
import org.junit.Assert.*
import org.junit.Test

class CastVolumeKeysTest {
    private val keys = CastVolumeKeys()

    @Test fun adjustsTheReceiverOncePerDownIncludingRepeats() {
        val steps = mutableListOf<Int>()
        for (key in listOf(KEYCODE_VOLUME_DOWN, KEYCODE_VOLUME_UP)) {
            assertTrue(keys.handle(key, ACTION_DOWN, 0, steps::add))
            assertTrue(keys.handle(key, ACTION_DOWN, 1, steps::add))
            assertTrue(keys.handle(key, ACTION_UP, 0, steps::add))
        }
        assertEquals(listOf(-1, -1, 1, 1), steps)
    }

    @Test fun aLocalPressStaysLocalEvenIfCastingStartsMidPress() {
        assertFalse(keys.handle(KEYCODE_VOLUME_UP, ACTION_DOWN, 0) { false })
        assertFalse(keys.handle(KEYCODE_VOLUME_UP, ACTION_DOWN, 1) { error("unexpected Cast adjustment") })
        assertFalse(keys.handle(KEYCODE_VOLUME_UP, ACTION_UP, 0) { error("unexpected Cast adjustment") })
    }

    @Test fun disconnectDoesNotLeakTheRestOfACastPressToThePhone() {
        assertTrue(keys.handle(KEYCODE_VOLUME_DOWN, ACTION_DOWN, 0) { true })
        assertTrue(keys.handle(KEYCODE_VOLUME_DOWN, ACTION_DOWN, 1) { false })
        assertTrue(keys.handle(KEYCODE_VOLUME_DOWN, ACTION_UP, 0) { false })
        assertFalse(keys.handle(KEYCODE_VOLUME_DOWN, ACTION_DOWN, 0) { false })
        assertFalse(keys.handle(KEYCODE_MEDIA_PLAY, ACTION_DOWN, 0) { error("not a volume key") })
    }
}
