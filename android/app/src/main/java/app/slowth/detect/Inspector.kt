package app.slowth.detect

import android.content.Context
import java.io.File

/**
 * Debug-only tool for maintaining rules: after a short delay the running service dumps the
 * current screen of a watched app to a JSON file the user can share. Blocking is suspended
 * while armed so the forbidden screen can actually be reached. Same process, so in-memory state.
 */
object Inspector {
    const val DELAY_MS = 15_000L

    @Volatile var armedUntilUptime: Long = 0
        private set
    @Volatile var onArm: ((Long) -> Unit)? = null

    fun isArmed(nowUptime: Long) = nowUptime < armedUntilUptime + 2_000

    /** Returns false if the service is not running. */
    fun arm(nowUptime: Long): Boolean {
        val callback = onArm ?: return false
        armedUntilUptime = nowUptime + DELAY_MS
        callback(DELAY_MS)
        return true
    }

    fun disarm() { armedUntilUptime = 0 }

    fun dumpDir(context: Context) = File(context.filesDir, "dumps").apply { mkdirs() }

    fun dumps(context: Context): List<File> =
        dumpDir(context).listFiles()?.sortedByDescending { it.lastModified() }.orEmpty()
}
