package app.slowth.policy

import app.slowth.detect.Family
import app.slowth.detect.Service
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FakeClock(var wall: Long = 1_000_000_000L, var elapsed: Long = 50_000L) : Clock {
    override fun wallMs() = wall
    override fun elapsedMs() = elapsed
    fun advance(ms: Long) { wall += ms; elapsed += ms }
}

class PolicyTest {
    private val clock = FakeClock()
    private val base = PolicyState()

    @Test fun defaultsBlockEverySupportedFamily() {
        assertEquals(setOf(Family.SHORT_VIDEO, Family.STORIES), Policy.enabledFamilies(base, Service.INSTAGRAM, clock))
        assertEquals(setOf(Family.SHORT_VIDEO, Family.STORIES), Policy.enabledFamilies(base, Service.TIKTOK, clock))
    }

    @Test fun pauseOpensEverythingThenExpires() {
        val s = Policy.startPause(base, 5, clock)
        assertTrue(Policy.enabledFamilies(s, Service.YOUTUBE, clock).isEmpty())
        clock.advance(5 * 60_000L)
        assertFalse(Policy.isPaused(s, clock))
        assertEquals(setOf(Family.SHORT_VIDEO), Policy.enabledFamilies(s, Service.YOUTUBE, clock))
    }

    @Test fun movingWallClockBackDoesNotExtendPause() {
        val s = Policy.startPause(base, 5, clock)
        clock.elapsed += 6 * 60_000L
        clock.wall -= 3600_000L
        assertFalse(Policy.isPaused(s, clock))
    }

    @Test fun afterRebootPauseUsesWallClock() {
        val s = Policy.startPause(base, 15, clock)
        clock.elapsed = 1_000 // rebooted
        clock.wall += 10 * 60_000L
        assertTrue(Policy.isPaused(s, clock))
        clock.wall += 6 * 60_000L
        assertFalse(Policy.isPaused(s, clock))
    }

    @Test fun strictCanBeCancelledOnlyInFirstMinute() {
        val s = Policy.setStrict(base, true, clock)
        clock.advance(30_000)
        assertFalse(Policy.isStrictActive(Policy.setStrict(s, false, clock), clock))
        clock.advance(31_000)
        assertThrows<StrictModeActiveException> { Policy.setStrict(s, false, clock) }
    }

    @Test fun repeatedEnableDoesNotRenewStrict() {
        val s = Policy.setStrict(base, true, clock)
        clock.advance(3600_000)
        assertEquals(s, Policy.setStrict(s, true, clock))
    }

    @Test fun strictExpiresAfter24Hours() {
        val s = Policy.setStrict(base, true, clock)
        clock.advance(Policy.STRICT_DURATION_MS)
        assertFalse(Policy.isStrictActive(s, clock))
        Policy.setServiceEnabled(s, Service.YOUTUBE, false, clock)
    }

    @Test fun strictAllowsOnlyStrengthening() {
        val weak = Policy.setFamilyEnabled(base, Service.INSTAGRAM, Family.STORIES, false, clock)
        val s = Policy.setStrict(weak, true, clock)
        clock.advance(120_000)
        assertThrows<StrictModeActiveException> { Policy.setServiceEnabled(s, Service.YOUTUBE, false, clock) }
        assertThrows<StrictModeActiveException> { Policy.setFamilyEnabled(s, Service.INSTAGRAM, Family.SHORT_VIDEO, false, clock) }
        val strong = Policy.setFamilyEnabled(s, Service.INSTAGRAM, Family.STORIES, true, clock)
        assertTrue(Policy.isFamilyEnabled(strong, Service.INSTAGRAM, Family.STORIES))
    }

    @Test fun familiesAreSwitchedPerApp() {
        val s = Policy.setFamilyEnabled(base, Service.INSTAGRAM, Family.STORIES, false, clock)
        assertEquals(setOf(Family.SHORT_VIDEO), Policy.enabledFamilies(s, Service.INSTAGRAM, clock))
        // Facebook Stories and Instagram Reels are untouched.
        assertEquals(setOf(Family.SHORT_VIDEO, Family.STORIES), Policy.enabledFamilies(s, Service.FACEBOOK, clock))
        val noReels = Policy.setFamilyEnabled(base, Service.INSTAGRAM, Family.SHORT_VIDEO, false, clock)
        assertEquals(setOf(Family.STORIES), Policy.enabledFamilies(noReels, Service.INSTAGRAM, clock))
    }

    @Test fun strictWithoutPausesRejectsAndInvalidatesPauses() {
        val paused = Policy.startPause(base, 30, clock)
        val s = Policy.setStrict(Policy.setStrictAllowsPauses(paused, false, clock), true, clock)
        assertFalse(Policy.isPaused(s, clock))
        assertThrows<PausesForbiddenException> { Policy.startPause(s, 5, clock) }
        assertThrows<StrictModeActiveException> { Policy.setStrictAllowsPauses(s, true, clock) }
    }

    @Test(expected = IllegalArgumentException::class) fun onlyOfferedPauseDurations() {
        Policy.startPause(base, 600, clock)
    }

    private inline fun <reified T : Throwable> assertThrows(block: () -> Unit) {
        try {
            block()
        } catch (e: Throwable) {
            if (e is T) return
            throw AssertionError("expected ${T::class.simpleName}, got $e")
        }
        throw AssertionError("expected ${T::class.simpleName}")
    }
}
