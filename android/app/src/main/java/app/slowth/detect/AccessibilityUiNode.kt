package app.slowth.detect

import android.graphics.Rect
import android.view.accessibility.AccessibilityNodeInfo

/** Lazy [UiNode] adapter over the live accessibility tree; children are fetched on demand. */
class AccessibilityUiNode(private val info: AccessibilityNodeInfo) : UiNode {
    private val bounds: Rect by lazy { Rect().also(info::getBoundsInScreen) }
    override val viewId: String? get() = info.viewIdResourceName
    override val text: CharSequence? get() = info.text
    override val contentDescription: CharSequence? get() = info.contentDescription
    override val isVisibleToUser: Boolean get() = info.isVisibleToUser
    override val left get() = bounds.left
    override val top get() = bounds.top
    override val right get() = bounds.right
    override val bottom get() = bounds.bottom
    override val childCount: Int get() = info.childCount
    override fun child(index: Int): UiNode? = info.getChild(index)?.let(::AccessibilityUiNode)
}
