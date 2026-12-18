package app.slowth.detect

/** Minimal read-only view of a UI tree node, implemented over AccessibilityNodeInfo and by test fixtures. */
interface UiNode {
    /** Fully qualified resource id, e.g. "com.instagram.android:id/clips_viewer_view_pager". */
    val viewId: String?
    val text: CharSequence?
    val contentDescription: CharSequence?
    val isVisibleToUser: Boolean
    /** Bounds in screen coordinates. */
    val left: Int
    val top: Int
    val right: Int
    val bottom: Int
    val childCount: Int
    fun child(index: Int): UiNode?

    val area: Long
        get() = maxOf(0, right - left).toLong() * maxOf(0, bottom - top).toLong()
}

/** Plain immutable node used by unit tests and the debug inspector dump. */
data class NodeSnapshot(
    override val viewId: String? = null,
    override val text: String? = null,
    override val contentDescription: String? = null,
    override val isVisibleToUser: Boolean = true,
    override val left: Int = 0,
    override val top: Int = 0,
    override val right: Int = 0,
    override val bottom: Int = 0,
    val children: List<NodeSnapshot> = emptyList(),
) : UiNode {
    override val childCount: Int get() = children.size
    override fun child(index: Int): UiNode? = children.getOrNull(index)
}
