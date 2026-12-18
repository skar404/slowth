package app.slowth.detect

import android.accessibilityservice.AccessibilityService
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.widget.Toast
import app.slowth.BuildConfig
import app.slowth.R
import app.slowth.SlowthApp
import app.slowth.policy.Policy
import java.io.File
import org.json.JSONArray
import org.json.JSONObject

/**
 * Receives window events from the watched apps only (see res/xml/slowth_accessibility.xml),
 * matches the visible UI against the rules and leaves forbidden screens with Back (or Home).
 * It reads nothing else and stores nothing except local counters.
 */
class SlowthAccessibilityService : AccessibilityService() {
    private val detector = Detector()
    private val throttle = ActionThrottle()
    private val main = Handler(Looper.getMainLooper())
    private lateinit var app: SlowthApp
    private lateinit var overlays: CoverOverlays
    private var lastEvalUptime = 0L
    private var lastToastUptime = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        app = application as SlowthApp
        overlays = CoverOverlays(this)
        running = true
        Inspector.onArm = { delay -> main.postDelayed(::dumpActiveWindow, delay) }
        maybeUpdateRules()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        val pkg = event.packageName?.toString() ?: return
        if (Service.forPackage(pkg) == null) return
        val now = SystemClock.uptimeMillis()

        // The UI can settle after the last event (screen transitions, returning to a static
        // screen, Back that did nothing), so always re-check shortly after events stop.
        main.removeCallbacks(recheck)
        main.postDelayed(recheck, RECHECK_DELAY_MS)

        // Content changes arrive in bursts while scrolling; state changes (new screen) are always checked.
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED && now - lastEvalUptime < MIN_EVAL_GAP_MS) return
        evaluate(pkg)
    }

    private val recheck = Runnable {
        rootInActiveWindow?.packageName?.toString()?.let { pkg ->
            if (Service.forPackage(pkg) != null) evaluate(pkg)
        }
    }

    private fun evaluate(pkg: String) {
        val service = Service.forPackage(pkg) ?: return
        val now = SystemClock.uptimeMillis()
        lastEvalUptime = now
        if (Inspector.isArmed(now)) return clearCovers()

        val settings = app.settings
        val families = Policy.enabledFamilies(settings.current, service, settings.clock)
        if (families.isEmpty()) return clearCovers()

        val root = rootInActiveWindow
        // The active window can be the keyboard, a system dialog or the previous app during a
        // transition; only judge the app's own window. The delayed recheck covers the transition,
        // and the cover tick removes overlays once the app is no longer in front.
        if (root != null && root.packageName?.toString() != pkg) return
        val uiRoot = root?.let(::AccessibilityUiNode)
        updateCovers(pkg, uiRoot, families)
        val metrics = resources.displayMetrics
        val detection = try {
            detector.detect(
                packageName = pkg,
                root = uiRoot,
                rules = app.rules.current,
                enabledFamilies = families,
                screenArea = metrics.widthPixels.toLong() * metrics.heightPixels,
            )
        } catch (e: RuntimeException) {
            // Nodes can go stale mid-walk when the app redraws; the next event retries.
            Log.d(TAG, "tree walk failed", e)
            null
        } ?: return

        val action = throttle.decide(now, detection)
        if (action == null) {
            // In cooldown: make sure the screen is looked at again once it has passed.
            main.removeCallbacks(recheck)
            main.postDelayed(recheck, RECHECK_DELAY_MS)
            return
        }
        performGlobalAction(
            when (action) {
                Action.BACK -> GLOBAL_ACTION_BACK
                Action.HOME -> GLOBAL_ACTION_HOME
                Action.COVER -> return // never returned by detect(); covers are drawn in updateCovers
            },
        )
        app.counters.record(detection.family)
        if (now - lastToastUptime > TOAST_GAP_MS) {
            lastToastUptime = now
            Toast.makeText(this, toastText(detection), Toast.LENGTH_SHORT).show()
        }
        maybeUpdateRules()
        // If Back did not leave the screen, the recheck sees it again and the throttle escalates to Home.
        main.removeCallbacks(recheck)
        main.postDelayed(recheck, RECHECK_DELAY_MS + 300)
    }

    private fun updateCovers(pkg: String, root: UiNode?, families: Set<Family>) {
        val rects = if (root == null) {
            // No tree for a moment (mid-transition): an empty answer here would drop the overlays
            // and stop the tick until the app happens to send another event.
            null
        } else try {
            detector.covers(pkg, root, app.rules.current, families)
        } catch (e: RuntimeException) {
            // Stale nodes mid-redraw: keep the current overlays and look again on the next tick.
            Log.d(TAG, "cover walk failed", e)
            null
        }
        if (rects != null) overlays.show(rects)
        main.removeCallbacks(coverTick)
        if (overlays.isShowing) main.postDelayed(coverTick, COVER_TICK_MS)
    }

    private fun clearCovers() {
        main.removeCallbacks(coverTick)
        if (::overlays.isInitialized) overlays.clear()
    }

    /**
     * Events come only from the watched apps, so leaving one (Home, another app, the shade) sends
     * nothing. While an overlay is up, poll the active window and drop the overlay once the app is gone.
     */
    private val coverTick = Runnable {
        val pkg = rootInActiveWindow?.packageName?.toString()
        if (pkg == null || Service.forPackage(pkg) == null) clearCovers() else evaluate(pkg)
    }

    private fun toastText(d: Detection): String = when (d.family) {
        Family.SHORT_VIDEO -> getString(R.string.toast_short_video, d.service.displayName)
        Family.STORIES -> getString(R.string.toast_stories, d.service.displayName)
        Family.WHOLE_APP -> getString(R.string.toast_whole_app, d.service.displayName)
    }

    private fun maybeUpdateRules() {
        val s = app.settings
        val nowWall = s.clock.wallMs()
        if (!s.current.rulesAutoUpdate || !app.rules.isDue(nowWall)) return
        val strict = Policy.isStrictActive(s.current, s.clock)
        Thread({ app.rules.fetch(nowWall, strict).onFailure { Log.i(TAG, "rules update failed: ${it.message}") } }, "slowth-rules").start()
    }

    private fun dumpActiveWindow() {
        Inspector.disarm()
        // Blocking resumes after the grace period in Inspector.isArmed; look at the screen again then.
        main.postDelayed(recheck, 2_100)
        val root = rootInActiveWindow
        val pkg = root?.packageName?.toString()
        if (root == null || Service.forPackage(pkg) == null) {
            Toast.makeText(this, R.string.inspector_not_watched, Toast.LENGTH_LONG).show()
            return
        }
        val metrics = resources.displayMetrics
        val json = JSONObject()
            .put("package", pkg)
            .put("appVersion", runCatching { packageManager.getPackageInfo(pkg!!, 0).versionName }.getOrNull())
            .put("slowthVersion", BuildConfig.VERSION_NAME)
            .put("screen", JSONArray(listOf(metrics.widthPixels, metrics.heightPixels)))
            .put("root", NodeJson.toJson(AccessibilityUiNode(root)))
        val file = File(Inspector.dumpDir(this), "$pkg-${System.currentTimeMillis()}.json")
        file.writeText(json.toString(1))
        Toast.makeText(this, getString(R.string.inspector_saved, file.name), Toast.LENGTH_LONG).show()
    }

    override fun onInterrupt() = Unit

    override fun onDestroy() {
        running = false
        Inspector.onArm = null
        clearCovers()
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    companion object {
        private const val TAG = "Slowth"
        private const val MIN_EVAL_GAP_MS = 150L
        private const val TOAST_GAP_MS = 4_000L
        private const val RECHECK_DELAY_MS = 500L
        private const val COVER_TICK_MS = 250L

        /** True while the system has the service bound in this process. */
        @Volatile var running = false
            private set
    }
}
