package app.slowth.detect

data class Detection(val service: Service, val packageName: String, val family: Family, val action: Action)

/** Screen-coordinate rectangle of an element to cover. */
data class Bounds(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val isEmpty: Boolean get() = right <= left || bottom <= top
}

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
        val candidates = rules.forPackage(packageName).filter { it.family in enabledFamilies && it.action != Action.COVER }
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

    /**
     * Visible elements matched by [Action.COVER] rules (entry points such as the Reels tab), in screen
     * coordinates. Unlike [detect] it collects every match; children of a matched node are not searched.
     */
    fun covers(
        packageName: String,
        root: UiNode?,
        rules: RuleSet,
        enabledFamilies: Set<Family>,
    ): List<Bounds> {
        if (root == null) return emptyList()
        var candidates = rules.forPackage(packageName).filter { it.family in enabledFamilies && it.action == Action.COVER }
        if (candidates.isEmpty()) return emptyList()

        // Tops of the elements that [Rule.aboveViewId] rules depend on; such a rule is dropped when
        // its element is not on screen.
        val anchorIds = candidates.mapNotNullTo(mutableSetOf()) { it.aboveViewId }
        val anchorTops = if (anchorIds.isEmpty()) emptyMap() else findTops(root, anchorIds)
        candidates = candidates.filter { it.aboveViewId == null || it.aboveViewId in anchorTops }
        if (candidates.isEmpty()) return emptyList()

        val found = mutableListOf<Bounds>()
        walk(root) { node ->
            val rule = candidates.firstOrNull { matches(it, node, 0) } ?: return@walk true
            val top = rule.aboveViewId?.let { anchorTops.getValue(it) }
            val b = Bounds(node.left, node.top, node.right, if (top != null && top > node.top) minOf(node.bottom, top) else node.bottom)
            if (!b.isEmpty) found += b
            false // children of a covered node need no cover of their own
        }
        return found
    }

    /** Top edge of the first visible node with each of [ids]. */
    private fun findTops(root: UiNode, ids: Set<String>): Map<String, Int> {
        val tops = mutableMapOf<String, Int>()
        walk(root) { node ->
            val nodeId = node.viewId
            if (nodeId != null) ids.firstOrNull { it !in tops && idMatches(nodeId, it) }?.let { tops[it] = node.top }
            true
        }
        return tops
    }

    /** Iterative DFS over visible nodes; [visit] returns whether to descend into the node. */
    private inline fun walk(root: UiNode, visit: (UiNode) -> Boolean) {
        var visited = 0
        val stack = ArrayDeque<Pair<UiNode, Int>>()
        stack.addLast(root to 0)
        while (stack.isNotEmpty() && visited < maxNodes) {
            val (node, depth) = stack.removeLast()
            visited++
            if (!node.isVisibleToUser) continue
            if (!visit(node)) continue
            if (depth < maxDepth) {
                for (i in node.childCount - 1 downTo 0) {
                    node.child(i)?.let { stack.addLast(it to depth + 1) }
                }
            }
        }
    }

    private fun idMatches(nodeId: String, id: String) = nodeId == id || nodeId.endsWith(":id/$id")

    internal fun matches(rule: Rule, node: UiNode, screenArea: Long): Boolean {
        rule.viewId?.let { id ->
            val nodeId = node.viewId ?: return false
            if (!idMatches(nodeId, id)) return false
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
