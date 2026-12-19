package app.slowth.detect

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ActionThrottleTest {
    private val back = Detection(Service.YOUTUBE, "com.google.android.youtube", Family.SHORT_VIDEO, Action.BACK)

    @Test fun cooldownSuppressesBursts() {
        val t = ActionThrottle()
        assertEquals(Action.BACK, t.decide(1000, back))
        assertNull(t.decide(1300, back))
    }

    @Test fun escalatesToHomeWhenBackDoesNotHelp() {
        val t = ActionThrottle()
        assertEquals(Action.BACK, t.decide(0, back))
        assertEquals(Action.BACK, t.decide(900, back))
        assertEquals(Action.HOME, t.decide(1800, back))
        // After Home the sequence starts over.
        assertEquals(Action.BACK, t.decide(2700, back))
    }

    @Test fun spacedOutDetectionsStayBack() {
        val t = ActionThrottle()
        assertEquals(Action.BACK, t.decide(0, back))
        assertEquals(Action.BACK, t.decide(5000, back))
        assertEquals(Action.BACK, t.decide(10000, back))
    }
}
