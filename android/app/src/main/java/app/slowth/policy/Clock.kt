package app.slowth.policy

import android.os.SystemClock

interface Clock {
    /** Wall clock, ms since epoch. Can jump when the user changes the time. */
    fun wallMs(): Long
    /** Monotonic ms since boot, including sleep. Resets on reboot. */
    fun elapsedMs(): Long
}

object SystemClocks : Clock {
    override fun wallMs() = System.currentTimeMillis()
    override fun elapsedMs() = SystemClock.elapsedRealtime()
}

/**
 * A time span started at a known moment. Within the same boot it is measured with the monotonic
 * clock, so moving the wall clock neither ends a pause early nor shortens Strict mode; after a
 * reboot it falls back to the wall clock.
 */
data class Span(val startWall: Long, val startElapsed: Long, val durationMs: Long) {
    fun elapsedIn(clock: Clock): Long {
        val el = clock.elapsedMs()
        return if (el >= startElapsed) el - startElapsed else clock.wallMs() - startWall
    }

    fun isActive(clock: Clock): Boolean = elapsedIn(clock).let { it in 0 until durationMs }
    fun remainingMs(clock: Clock): Long = (durationMs - elapsedIn(clock)).coerceAtLeast(0)

    companion object {
        fun start(clock: Clock, durationMs: Long) = Span(clock.wallMs(), clock.elapsedMs(), durationMs)
    }
}
