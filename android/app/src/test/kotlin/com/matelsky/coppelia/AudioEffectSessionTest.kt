package com.matelsky.coppelia

import android.media.audiofx.AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION as CLOSE
import android.media.audiofx.AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION as OPEN
import android.media.audiofx.AudioEffect.CONTENT_TYPE_MUSIC
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class AudioEffectSessionTest {
    private val broadcasts = mutableListOf<Triple<String, Int, Int?>>()
    private val session = AudioEffectSession { action, id, type ->
        broadcasts.add(Triple(action, id, type))
    }

    private fun open(id: Int) = Triple(OPEN, id, CONTENT_TYPE_MUSIC)
    private fun close(id: Int) = Triple(CLOSE, id, null)

    @Test fun closesThePreviousSessionBeforeOpeningItsReplacement() {
        session.setSession(17)
        session.setSession(17)
        session.setSession(23)
        assertEquals(listOf(open(17), close(17), open(23)), broadcasts)
    }

    @Test fun retriesAFailedOpenWithoutClosingThePreviousSessionTwice() {
        var failOpen = false
        val flaky = AudioEffectSession { action, id, type ->
            if (action == OPEN && failOpen) error("OPEN failed")
            broadcasts.add(Triple(action, id, type))
        }
        flaky.setSession(17)
        failOpen = true
        assertThrows(IllegalStateException::class.java) { flaky.setSession(23) }
        failOpen = false
        flaky.setSession(23)
        assertEquals(listOf(open(17), close(17), open(23)), broadcasts)
    }

    @Test fun closesOnceAndAllowsTheSameIdToReopen() {
        session.setSession(null)
        session.setSession(17)
        session.setSession(null)
        session.setSession(null)
        session.setSession(17)
        assertEquals(listOf(open(17), close(17), open(17)), broadcasts)
    }

    @Test fun nonpositiveIdsOnlyCloseAnActiveSession() {
        session.setSession(-1)
        session.setSession(0)
        session.setSession(17)
        session.setSession(0)
        session.setSession(-1)
        assertEquals(listOf(open(17), close(17)), broadcasts)
    }
}
