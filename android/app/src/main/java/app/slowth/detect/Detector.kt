package app.slowth.detect

data class Detection(val service: Service, val packageName: String, val family: Family, val action: Action)

/**
 * Pure matching of a UI tree against the rules of one package. No Android APIs, so it is unit tested
 * on JSON fixtures dumped from real devices by the debug inspector.
 */
class Detector(
    private val maxNodes: Int = 2500,
    private val maxDepth: Int = 60,
) {
    /**
     * @param enabledFamilies families the user currently wants blocked for this service.
     * @param screenArea screen width × height, used by [Rule.minScreenFraction].
     */
    fun detect(
        packageName: String,
        root: UiNode?,
        rules: RuleSet,
        enabledFamilies: Set<Family>,
        screenArea: Long,
    ): Detection? {
        val service = Service.forPackage(packageName) ?: return null
        val candidates = rules.forPackage(packageName).filter { it.family in enabledFamilies }
        if (candidates.isEmpty()) return null

        candidates.firstOrNull { !it.hasMatchers }?.let {
            return Detection(service, packageName, it.family, it.action)
        }
        if (root == null) return null

        // Iterative DFS over visible nodes; invisible subtrees are pruned (offscreen pager pages etc).
        var visited = 0
        val stack = ArrayDeque<Pair<UiNode, Int>>()
        stack.addLast(root to 0)
        while (stack.isNotEmpty() && visited < maxNodes) {
            val (node, depth) = stack.removeLast()
            visited++
            if (!node.isVisibleToUser) continue
            for (rule in candidates) {
                if (matches(rule, node, screenArea)) {
                    return Detection(service, packageName, rule.family, rule.action)
                }
            }
            if (depth < maxDepth) {
                for (i in node.childCount - 1 downTo 0) {
                    node.child(i)?.let { stack.addLast(it to depth + 1) }
                }
            }
        }
        return null
    }

    internal fun matches(rule: Rule, node: UiNode, screenArea: Long): Boolean {
        rule.viewId?.let { id ->
            val nodeId = node.viewId ?: return false
            if (nodeId != id && !nodeId.endsWith(":id/$id")) return false
        }
        rule.descEquals?.let { val d = node.contentDescription ?: return false; if (!d.toString().equals(it, ignoreCase = true)) return false }
        rule.descContains?.let { val d = node.contentDescription ?: return false; if (!d.contains(it, ignoreCase = true)) return false }
        rule.textEquals?.let { val t = node.text ?: return false; if (!t.toString().equals(it, ignoreCase = true)) return false }
        if (rule.minScreenFraction > 0f) {
            if (screenArea <= 0) return false
            if (node.area.toDouble() / screenArea < rule.minScreenFraction) return false
        }
        return true
    }
}
