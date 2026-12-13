package app.slowth.detect

/**
 * Turns a stream of detections into at most one global action per cooldown, and escalates
 * from Back to Home when Back does not leave the forbidden screen (e.g. Shorts opened as the
 * app's first screen from a link, where Back would loop or do nothing useful).
 */
class ActionThrottle(
    private val cooldownMs: Long = 800,
    private val escalationWindowMs: Long = 3000,
    private val backsBeforeHome: Int = 2,
) {
    private var lastActionAt = Long.MIN_VALUE / 2
    private val recentBacks = ArrayDeque<Long>()

    /** @param now monotonic milliseconds (SystemClock.uptimeMillis on device). Returns the action to perform, or null. */
    fun decide(now: Long, detection: Detection): Action? {
        if (now - lastActionAt < cooldownMs) return null
        while (recentBacks.isNotEmpty() && now - recentBacks.first() > escalationWindowMs) recentBacks.removeFirst()

        val action = if (detection.action == Action.BACK && recentBacks.size >= backsBeforeHome) Action.HOME else detection.action
        lastActionAt = now
        if (action == Action.BACK) recentBacks.addLast(now) else recentBacks.clear()
        return action
    }
}
