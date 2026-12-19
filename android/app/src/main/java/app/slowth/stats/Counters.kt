package app.slowth.stats

import android.content.Context
import app.slowth.detect.Family
import java.time.LocalDate
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

data class DayStats(val day: String, val shortVideo: Int, val stories: Int, val wholeApp: Int) {
    val total get() = shortVideo + stories + wholeApp
}

/** Local-only counters of how many times Slowth stepped in today. Never leaves the device. */
class Counters(context: Context) {
    private val prefs = context.getSharedPreferences("slowth.stats", Context.MODE_PRIVATE)
    private val _today = MutableStateFlow(read())
    val today: StateFlow<DayStats> = _today.asStateFlow()

    @Synchronized
    fun record(family: Family) {
        val s = read()
        val next = when (family) {
            Family.SHORT_VIDEO -> s.copy(shortVideo = s.shortVideo + 1)
            Family.STORIES -> s.copy(stories = s.stories + 1)
            Family.WHOLE_APP -> s.copy(wholeApp = s.wholeApp + 1)
        }
        prefs.edit()
            .putString("day", next.day)
            .putInt("short", next.shortVideo)
            .putInt("stories", next.stories)
            .putInt("whole", next.wholeApp)
            .putLong("allTime", prefs.getLong("allTime", 0) + 1)
            .apply()
        _today.value = next
    }

    fun refresh() { _today.value = read() }

    val allTime: Long get() = prefs.getLong("allTime", 0)

    private fun read(): DayStats {
        val today = LocalDate.now().toString()
        if (prefs.getString("day", null) != today) return DayStats(today, 0, 0, 0)
        return DayStats(today, prefs.getInt("short", 0), prefs.getInt("stories", 0), prefs.getInt("whole", 0))
    }
}
