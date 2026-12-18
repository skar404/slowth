package app.slowth.policy

import android.content.Context
import android.content.SharedPreferences
import app.slowth.detect.Family
import app.slowth.detect.Service
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Persists [PolicyState] in SharedPreferences. Every change goes through [update] with a function
 * from [Policy], so UI code cannot bypass Strict mode checks.
 */
class SettingsStore(context: Context, val clock: Clock = SystemClocks) {
    private val prefs: SharedPreferences = context.getSharedPreferences("slowth.settings", Context.MODE_PRIVATE)
    private val _state = MutableStateFlow(load())
    val state: StateFlow<PolicyState> = _state.asStateFlow()

    val current: PolicyState get() = _state.value

    /** Applies a policy transition. Throws the policy's exception without saving anything. */
    @Synchronized
    fun update(transition: (PolicyState) -> PolicyState) {
        val next = transition(_state.value)
        save(next)
        _state.value = next
    }

    // Small UI-only flags, outside the policy.
    var disclosureAccepted: Boolean
        get() = prefs.getBoolean(K_DISCLOSURE, false)
        set(v) = prefs.edit().putBoolean(K_DISCLOSURE, v).apply()

    var debugMode: Boolean
        get() = prefs.getBoolean(K_DEBUG, false)
        set(v) = prefs.edit().putBoolean(K_DEBUG, v).apply()

    private fun load(): PolicyState {
        val d = PolicyState()
        return PolicyState(
            enabledServices = prefs.getStringSet(K_SERVICES, null)
                ?.mapNotNull(Service::forKey)?.toSet() ?: d.enabledServices,
            disabledFamilies = loadDisabledFamilies(),
            pause = readSpan("pause"),
            strict = readSpan("strict"),
            strictAllowsPauses = prefs.getBoolean(K_STRICT_PAUSES, d.strictAllowsPauses),
            rulesAutoUpdate = prefs.getBoolean(K_RULES_AUTO, d.rulesAutoUpdate),
        )
    }

    private fun save(s: PolicyState) {
        prefs.edit()
            .putStringSet(K_SERVICES, s.enabledServices.map { it.key }.toSet())
            .putStringSet(K_DISABLED_FAMILIES, s.disabledFamilies.map { (sv, f) -> "${sv.key}.${f.key}" }.toSet())
            .remove(K_SHORT)
            .remove(K_STORIES)
            .putBoolean(K_STRICT_PAUSES, s.strictAllowsPauses)
            .putBoolean(K_RULES_AUTO, s.rulesAutoUpdate)
            .also { writeSpan(it, "pause", s.pause); writeSpan(it, "strict", s.strict) }
            .commit()
    }

    /**
     * Per-app family switches ("instagram.stories"). Before they existed there were two global
     * switches; a global "off" becomes "off" in every app that has that family.
     */
    private fun loadDisabledFamilies(): Set<Pair<Service, Family>> {
        prefs.getStringSet(K_DISABLED_FAMILIES, null)?.let { keys ->
            return keys.mapNotNull { k ->
                val service = Service.forKey(k.substringBefore('.')) ?: return@mapNotNull null
                val family = Family.forKey(k.substringAfter('.')) ?: return@mapNotNull null
                (service to family).takeIf { family in service.families }
            }.toSet()
        }
        val legacyOff = buildList {
            if (!prefs.getBoolean(K_SHORT, true)) add(Family.SHORT_VIDEO)
            if (!prefs.getBoolean(K_STORIES, true)) add(Family.STORIES)
        }
        return Service.entries.flatMap { sv -> legacyOff.filter { it in sv.families }.map { sv to it } }.toSet()
    }

    private fun readSpan(name: String): Span? {
        if (!prefs.contains("$name.startWall")) return null
        return Span(
            prefs.getLong("$name.startWall", 0),
            prefs.getLong("$name.startElapsed", 0),
            prefs.getLong("$name.duration", 0),
        )
    }

    private fun writeSpan(e: SharedPreferences.Editor, name: String, span: Span?) {
        if (span == null) {
            e.remove("$name.startWall").remove("$name.startElapsed").remove("$name.duration")
        } else {
            e.putLong("$name.startWall", span.startWall)
                .putLong("$name.startElapsed", span.startElapsed)
                .putLong("$name.duration", span.durationMs)
        }
    }

    private companion object {
        const val K_SERVICES = "services"
        const val K_DISABLED_FAMILIES = "families.disabled"
        // Global family switches before 2026-12; read once for migration, then removed.
        const val K_SHORT = "family.shortVideo"
        const val K_STORIES = "family.stories"
        const val K_STRICT_PAUSES = "strict.allowsPauses"
        const val K_RULES_AUTO = "rules.autoUpdate"
        const val K_DISCLOSURE = "ui.disclosureAccepted"
        const val K_DEBUG = "ui.debugMode"
    }
}
