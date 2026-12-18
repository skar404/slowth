package app.slowth.detect

import org.json.JSONArray
import org.json.JSONObject

/** JSON form of a UI tree: written by the debug inspector, read back as unit-test fixtures. */
object NodeJson {
    fun toJson(node: UiNode, maxNodes: Int = 4000): JSONObject {
        var budget = maxNodes
        fun walk(n: UiNode): JSONObject {
            budget--
            val o = JSONObject()
            n.viewId?.let { o.put("id", it) }
            n.text?.let { o.put("text", it.toString()) }
            n.contentDescription?.let { o.put("desc", it.toString()) }
            if (!n.isVisibleToUser) o.put("visible", false)
            o.put("b", JSONArray(listOf(n.left, n.top, n.right, n.bottom)))
            if (n.childCount > 0) {
                val kids = JSONArray()
                for (i in 0 until n.childCount) {
                    if (budget <= 0) break
                    n.child(i)?.let { kids.put(walk(it)) }
                }
                o.put("children", kids)
            }
            return o
        }
        return walk(node)
    }

    fun fromJson(o: JSONObject): NodeSnapshot {
        val b = o.optJSONArray("b")
        val kids = o.optJSONArray("children")
        return NodeSnapshot(
            viewId = o.optString("id").ifEmpty { null },
            text = o.optString("text").ifEmpty { null },
            contentDescription = o.optString("desc").ifEmpty { null },
            isVisibleToUser = o.optBoolean("visible", true),
            left = b?.optInt(0) ?: 0,
            top = b?.optInt(1) ?: 0,
            right = b?.optInt(2) ?: 0,
            bottom = b?.optInt(3) ?: 0,
            children = if (kids == null) emptyList() else (0 until kids.length()).map { fromJson(kids.getJSONObject(it)) },
        )
    }
}
