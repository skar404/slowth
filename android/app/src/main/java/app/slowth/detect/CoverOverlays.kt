package app.slowth.detect

import android.accessibilityservice.AccessibilityService
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Build
import android.view.Gravity
import android.view.View
import android.view.WindowManager

/**
 * Invisible accessibility overlays over entry points such as Instagram's Reels tab. The icon stays as
 * it is, but taps on it land on the overlay and do nothing. Accessibility overlays need no
 * "display over other apps" permission and are trusted for touches on Android 12+.
 *
 * Must be used on the main thread. The service must call [clear] whenever the watched app is not the
 * active window, or the overlay would hang over other apps.
 */
class CoverOverlays(private val service: AccessibilityService) {
    private val wm = service.getSystemService(WindowManager::class.java)
    private val views = mutableListOf<Pair<View, Bounds>>()

    val isShowing: Boolean get() = views.isNotEmpty()

    fun show(rects: List<Bounds>) {
        if (rects.isEmpty()) return clear()
        // Drop extra views, then move or add one view per rectangle.
        while (views.size > rects.size) removeAt(views.lastIndex)
        rects.forEachIndexed { i, r ->
            val existing = views.getOrNull(i)
            when {
                existing == null -> add(r)
                existing.second != r -> {
                    runCatching { wm.updateViewLayout(existing.first, params(r)) }
                    views[i] = existing.first to r
                }
            }
        }
    }

    fun clear() {
        while (views.isNotEmpty()) removeAt(views.lastIndex)
    }

    private fun add(r: Bounds) {
        val v = View(service).apply {
            setBackgroundColor(Color.TRANSPARENT)
            // Consume taps so the covered tab cannot be opened.
            setOnTouchListener { _, _ -> true }
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        runCatching { wm.addView(v, params(r)) }.onSuccess { views += v to r }
    }

    private fun removeAt(i: Int) {
        val (v, _) = views.removeAt(i)
        runCatching { wm.removeViewImmediate(v) }
    }

    private fun params(r: Bounds) = WindowManager.LayoutParams(
        r.right - r.left,
        r.bottom - r.top,
        WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
        PixelFormat.TRANSLUCENT,
    ).apply {
        gravity = Gravity.TOP or Gravity.START
        x = r.left
        y = r.top
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            setFitInsetsTypes(0)
        }
        title = "Slowth cover"
    }
}
