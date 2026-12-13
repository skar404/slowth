package app.slowth.detect

import java.io.File
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class DetectorTest {
    private val rules = RuleSet.parse(File("src/main/assets/rules.json").readText())
    private val detector = Detector()
    private val all = setOf(Family.SHORT_VIDEO, Family.STORIES, Family.WHOLE_APP)
    private val screen = 1080L * 2400

    private fun fixture(name: String): Pair<String, NodeSnapshot> {
        val o = JSONObject(javaClass.getResource("/fixtures/$name")!!.readText())
        return o.getString("package") to NodeJson.fromJson(o.getJSONObject("root"))
    }

    @Test fun youtubeShortsPlayerIsDetected() {
        val (pkg, root) = fixture("youtube-shorts.json")
        val d = detector.detect(pkg, root, rules, all, screen)
        assertEquals(Family.SHORT_VIDEO, d?.family)
        assertEquals(Action.BACK, d?.action)
    }

    @Test fun shortsShelfInHomeFeedIsIgnored() {
        val (pkg, root) = fixture("youtube-home-with-shelf.json")
        assertNull(detector.detect(pkg, root, rules, all, screen))
    }

    @Test fun instagramReelsAndStories() {
        val (pkg, reels) = fixture("instagram-reels.json")
        assertEquals(Family.SHORT_VIDEO, detector.detect(pkg, reels, rules, all, screen)?.family)
        val (_, stories) = fixture("instagram-stories.json")
        assertEquals(Family.STORIES, detector.detect(pkg, stories, rules, all, screen)?.family)
    }

    @Test fun disabledFamilyIsNotBlocked() {
        val (pkg, stories) = fixture("instagram-stories.json")
        assertNull(detector.detect(pkg, stories, rules, setOf(Family.SHORT_VIDEO), screen))
    }

    @Test fun invisibleSubtreeIsPruned() {
        val (pkg, root) = fixture("instagram-reels-offscreen.json")
        assertNull(detector.detect(pkg, root, rules, all, screen))
    }

    @Test fun tiktokIsBlockedWithoutTree() {
        val d = detector.detect("com.zhiliaoapp.musically", null, rules, all, screen)
        assertNotNull(d)
        assertEquals(Action.HOME, d!!.action)
        assertEquals(Service.TIKTOK, d.service)
    }

    @Test fun unknownPackageIsIgnored() {
        assertNull(detector.detect("com.example", NodeSnapshot(), rules, all, screen))
    }

    @Test fun descriptionMatchersIgnoreCase() {
        val rule = Rule(Family.SHORT_VIDEO, descContains = "reels", minScreenFraction = 0.5f)
        val big = NodeSnapshot(contentDescription = "Facebook Reels viewer", right = 1080, bottom = 2000)
        val small = big.copy(bottom = 300)
        assert(detector.matches(rule, big, screen))
        assert(!detector.matches(rule, small, screen))
    }
}
