package app.slowth.detect

import org.json.JSONObject

/**
 * One way to recognize a forbidden screen. All present matchers must hold on the same node.
 * A rule with no matchers matches any screen of the package (used for whole-app blocking).
 */
data class Rule(
    val family: Family,
    val action: Action = Action.BACK,
    val viewId: String? = null,
    val descEquals: String? = null,
    val descContains: String? = null,
    val textEquals: String? = null,
    /** Minimum share of the screen area the matched node must cover (0..1). Filters feed previews. */
    val minScreenFraction: Float = 0f,
) {
    val hasMatchers: Boolean
        get() = viewId != null || descEquals != null || descContains != null || textEquals != null
}

data class RuleSet(val version: Int, val apps: Map<String, List<Rule>>) {
    fun forPackage(pkg: String): List<Rule> = apps[pkg].orEmpty()

    companion object {
        const val SCHEMA = 1

        /** Parses and validates rules.json. Throws [IllegalArgumentException] on any schema problem. */
        fun parse(json: String): RuleSet {
            val root = try {
                JSONObject(json)
            } catch (e: Exception) {
                throw IllegalArgumentException("rules: not a JSON object", e)
            }
            val schema = root.optInt("schema", -1)
            require(schema == SCHEMA) { "rules: unsupported schema $schema" }
            val version = root.optInt("version", -1)
            require(version >= 0) { "rules: missing version" }
            val appsObj = root.optJSONObject("apps") ?: throw IllegalArgumentException("rules: missing apps")
            val apps = buildMap {
                for (pkg in appsObj.keys()) {
                    val arr = appsObj.getJSONArray(pkg)
                    val rules = (0 until arr.length()).map { i -> parseRule(pkg, arr.getJSONObject(i)) }
                    put(pkg, rules)
                }
            }
            return RuleSet(version, apps)
        }

        private fun parseRule(pkg: String, o: JSONObject): Rule {
            val family = Family.forKey(o.optString("family"))
                ?: throw IllegalArgumentException("rules[$pkg]: bad family '${o.optString("family")}'")
            val action = if (o.has("action")) {
                Action.forKey(o.getString("action")) ?: throw IllegalArgumentException("rules[$pkg]: bad action")
            } else if (family == Family.WHOLE_APP) Action.HOME else Action.BACK
            val fraction = o.optDouble("minScreenFraction", 0.0).toFloat()
            require(fraction in 0f..1f) { "rules[$pkg]: minScreenFraction out of range" }
            val rule = Rule(
                family = family,
                action = action,
                viewId = o.optStringOrNull("viewId"),
                descEquals = o.optStringOrNull("descEquals"),
                descContains = o.optStringOrNull("descContains"),
                textEquals = o.optStringOrNull("textEquals"),
                minScreenFraction = fraction,
            )
            // A matcher-less rule blocks every screen of the app; allow it only for whole-app blocking.
            require(rule.hasMatchers || family == Family.WHOLE_APP) { "rules[$pkg]: rule without matchers" }
            return rule
        }

        private fun JSONObject.optStringOrNull(name: String): String? =
            if (has(name) && !isNull(name)) getString(name).takeIf { it.isNotEmpty() } else null
    }
}
