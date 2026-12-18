package app.slowth.detect

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RulesTest {
    @Test fun bundledRulesCoverEveryWatchedPackage() {
        val rules = RuleSet.parse(File("src/main/assets/rules.json").readText())
        val packages = Service.entries.flatMap { it.packages }
        packages.forEach { assertTrue("no rules for $it", rules.forPackage(it).isNotEmpty()) }
        // The accessibility config must listen to exactly the same packages.
        val xml = File("src/main/res/xml/slowth_accessibility.xml").readText()
        val listed = Regex("packageNames=\"([^\"]+)\"").find(xml)!!.groupValues[1].split(',').toSet()
        assertEquals(packages.toSet(), listed)
    }

    @Test fun wholeAppDefaultsToHome() {
        val r = RuleSet.parse("""{"schema":1,"version":3,"apps":{"p":[{"family":"whole_app"}]}}""")
        assertEquals(Action.HOME, r.forPackage("p").single().action)
    }

    @Test fun skipsRulesWithUnknownAction() {
        val r = RuleSet.parse(
            """{"schema":1,"version":3,"apps":{"p":[
                {"family":"short_video","viewId":"a","action":"teleport"},
                {"family":"short_video","viewId":"b"}]}}""",
        )
        assertEquals(listOf("b"), r.forPackage("p").map { it.viewId })
    }

    @Test(expected = IllegalArgumentException::class) fun rejectsMatcherlessContentRule() {
        RuleSet.parse("""{"schema":1,"version":3,"apps":{"p":[{"family":"short_video"}]}}""")
    }

    @Test(expected = IllegalArgumentException::class) fun rejectsUnknownSchema() {
        RuleSet.parse("""{"schema":2,"version":3,"apps":{}}""")
    }

    @Test(expected = IllegalArgumentException::class) fun rejectsGarbage() {
        RuleSet.parse("<html>rate limited</html>")
    }
}
