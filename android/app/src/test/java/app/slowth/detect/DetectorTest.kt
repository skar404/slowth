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

    @Test fun tiktokOpensButItsFeedIsCovered() {
        val (pkg, root) = fixture("tiktok-for-you.json")
        assertNull(detector.detect(pkg, root, rules, all, screen))
        assertNull(detector.detect(pkg, null, rules, all, screen))
        // The feed area only: the outer pagers also reach the bottom tabs, which must stay usable.
        assertEquals(listOf(Bounds(0, 0, 1080, 2148)), detector.covers(pkg, root, rules, all))
        assertEquals(emptyList<Bounds>(), detector.covers(pkg, root, rules, setOf(Family.STORIES)))
    }

    @Test fun tiktokFriendsFeedIsCoveredDownToTheTabBar() {
        val (pkg, root) = fixture("tiktok-friends.json")
        assertNull(detector.detect(pkg, root, rules, all, screen))
        assertEquals(listOf(Bounds(0, 581, 1080, 2148)), detector.covers(pkg, root, rules, all))
    }

    @Test fun tiktokStoryIsClosedAndNotCovered() {
        val (pkg, root) = fixture("tiktok-story.json")
        val d = detector.detect(pkg, root, rules, all, screen)
        assertEquals(Family.STORIES, d?.family)
        assertEquals(Action.BACK, d?.action)
        // With Stories allowed the viewer stays usable: no tab bar on screen, so the feed cover does not apply.
        assertNull(detector.detect(pkg, root, rules, setOf(Family.SHORT_VIDEO), screen))
        assertEquals(emptyList<Bounds>(), detector.covers(pkg, root, rules, all))
    }

    @Test fun aboveViewIdIsOnlyForCoverRules() {
        val json = """{"schema":1,"version":1,"apps":{"p":[{"family":"short_video","viewId":"a","aboveViewId":"b"}]}}"""
        org.junit.Assert.assertThrows(IllegalArgumentException::class.java) { RuleSet.parse(json) }
    }

    @Test fun instagramReelsTabIsCoveredButHomeIsNotBlocked() {
        val (pkg, root) = fixture("instagram-home-tab-bar.json")
        assertNull(detector.detect(pkg, root, rules, all, screen))
        assertEquals(listOf(Bounds(253, 2141, 444, 2267)), detector.covers(pkg, root, rules, all))
    }

    @Test fun youtubeShortsTabIsCoveredButHomeIsNotBlocked() {
        val (pkg, root) = fixture("youtube-home-tab-bar.json")
        assertNull(detector.detect(pkg, root, rules, all, screen))
        assertEquals(listOf(Bounds(270, 2151, 540, 2277)), detector.covers(pkg, root, rules, all))
    }

    @Test fun reelsTabStaysWhenShortVideoIsOff() {
        val (pkg, root) = fixture("instagram-home-tab-bar.json")
        assertEquals(emptyList<Bounds>(), detector.covers(pkg, root, rules, setOf(Family.STORIES)))
    }

    @Test fun snapchatTabsAreCoveredPerFamily() {
        val (pkg, root) = fixture("snapchat-camera-tab-bar.json")
        val spotlightTab = Bounds(838, 2114, 1079, 2272)
        val storiesTab = Bounds(639, 2114, 838, 2272)
        assertNull(detector.detect(pkg, root, rules, all, screen))
        assertEquals(setOf(spotlightTab, storiesTab), detector.covers(pkg, root, rules, all).toSet())
        assertEquals(listOf(spotlightTab), detector.covers(pkg, root, rules, setOf(Family.SHORT_VIDEO)))
        assertEquals(listOf(storiesTab), detector.covers(pkg, root, rules, setOf(Family.STORIES)))
    }

    @Test fun snapchatSpotlightIsDetected() {
        val (pkg, root) = fixture("snapchat-spotlight.json")
        val d = detector.detect(pkg, root, rules, all, screen)
        assertEquals(Family.SHORT_VIDEO, d?.family)
        assertEquals(Service.SNAPCHAT, d?.service)
        assertEquals(Action.BACK, d?.action)
        assertNull(detector.detect(pkg, root, rules, setOf(Family.STORIES), screen))
    }

    @Test fun xVideoViewerIsDetectedButTimelineIsNot() {
        val (pkg, viewer) = fixture("x-immersive-video.json")
        val d = detector.detect(pkg, viewer, rules, all, screen)
        assertEquals(Family.SHORT_VIDEO, d?.family)
        assertEquals(Service.X, d?.service)
        val (_, home) = fixture("x-home-with-video.json")
        assertNull(detector.detect(pkg, home, rules, all, screen))
    }

    @Test fun coverRuleNeedsMatchers() {
        val json = """{"schema":1,"version":1,"apps":{"com.instagram.android":[{"family":"whole_app","action":"cover"}]}}"""
        org.junit.Assert.assertThrows(IllegalArgumentException::class.java) { RuleSet.parse(json) }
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
