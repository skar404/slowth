package app.slowth.rules

import android.content.Context
import android.util.Log
import app.slowth.detect.RuleSet
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Bundled rules from assets plus an optional newer copy downloaded over HTTPS, mirroring the
 * Safari extension's public Gist. Nothing about the user is sent: it is a plain GET of a public file.
 */
class RulesRepository(private val context: Context) {
    private val cacheFile = File(context.filesDir, "rules.json")
    private val prefs = context.getSharedPreferences("slowth.rules", Context.MODE_PRIVATE)

    @Volatile
    var current: RuleSet = loadBest()
        private set

    val lastFetchWall: Long get() = prefs.getLong(K_LAST_FETCH, 0)

    fun bundled(): RuleSet = RuleSet.parse(context.assets.open("rules.json").bufferedReader().use { it.readText() })

    private fun loadBest(): RuleSet {
        val bundled = bundled()
        val cached = runCatching { if (cacheFile.exists()) RuleSet.parse(cacheFile.readText()) else null }
            .onFailure { Log.w(TAG, "cached rules invalid, ignoring", it) }
            .getOrNull()
        return if (cached != null && cached.version > bundled.version) cached else bundled
    }

    fun isDue(nowWall: Long): Boolean = nowWall - lastFetchWall !in 0 until UPDATE_INTERVAL_MS

    /**
     * Blocking network call; run off the main thread. Rule changes are deferred while Strict mode is
     * active (as on iOS), because a remote file must not be able to weaken a commitment.
     */
    @Synchronized
    fun fetch(nowWall: Long, strictActive: Boolean): Result<Boolean> = runCatching {
        if (strictActive) return@runCatching false
        val conn = (URL(REMOTE_URL).openConnection() as HttpURLConnection).apply {
            connectTimeout = 10_000
            readTimeout = 10_000
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", "Slowth-Android")
            prefs.getString(K_ETAG, null)?.let { setRequestProperty("If-None-Match", it) }
        }
        try {
            prefs.edit().putLong(K_LAST_FETCH, nowWall).apply()
            when (conn.responseCode) {
                HttpURLConnection.HTTP_NOT_MODIFIED -> false
                HttpURLConnection.HTTP_OK -> {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    require(body.length < 256 * 1024) { "rules too large" }
                    val parsed = RuleSet.parse(body)
                    if (parsed.version <= current.version) return@runCatching false
                    cacheFile.writeText(body)
                    conn.getHeaderField("ETag")?.let { prefs.edit().putString(K_ETAG, it).apply() }
                    current = parsed
                    true
                }
                else -> error("HTTP ${conn.responseCode}")
            }
        } finally {
            conn.disconnect()
        }
    }

    companion object {
        private const val TAG = "SlowthRules"
        const val UPDATE_INTERVAL_MS = 6L * 3600 * 1000
        const val REMOTE_URL =
            "https://gist.githubusercontent.com/skar404/485fdd43d2d94b068a6869fa0670fce9/raw/slowth_android_rules_v1.json"
        private const val K_LAST_FETCH = "lastFetchWall"
        private const val K_ETAG = "etag"
    }
}
