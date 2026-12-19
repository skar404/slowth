package app.slowth.policy

import app.slowth.detect.Family
import app.slowth.detect.Service

class StrictModeActiveException : IllegalStateException("Strict mode is active")
class PausesForbiddenException : IllegalStateException("Pauses are not allowed in Strict mode")

data class PolicyState(
    val enabledServices: Set<Service> = Service.entries.toSet(),
    /** Families the user turned off in one app, e.g. Stories in Instagram. Everything else is blocked. */
    val disabledFamilies: Set<Pair<Service, Family>> = emptySet(),
    val pause: Span? = null,
    val strict: Span? = null,
    val strictAllowsPauses: Boolean = true,
    val rulesAutoUpdate: Boolean = true,
)

/**
 * Settings rules, ported from Shared/SharedStore.swift: Strict mode locks for 24 hours, can be
 * cancelled during its first minute, and afterwards only allows strengthening.
 */
object Policy {
    const val STRICT_DURATION_MS = 24L * 3600 * 1000
    const val STRICT_CANCEL_WINDOW_MS = 60L * 1000
    val PAUSE_DURATIONS_MIN = listOf(5, 15, 30)

    fun isStrictActive(s: PolicyState, clock: Clock) = s.strict?.isActive(clock) == true

    fun canCancelStrict(s: PolicyState, clock: Clock): Boolean {
        val strict = s.strict ?: return false
        return strict.isActive(clock) && strict.elapsedIn(clock) < STRICT_CANCEL_WINDOW_MS
    }

    fun isPaused(s: PolicyState, clock: Clock): Boolean {
        val pause = s.pause ?: return false
        // Strict without pauses invalidates an existing pause too.
        if (isStrictActive(s, clock) && !s.strictAllowsPauses) return false
        return pause.isActive(clock)
    }

    /** Families to block right now for [service]; empty means "leave it alone". */
    fun enabledFamilies(s: PolicyState, service: Service, clock: Clock): Set<Family> {
        if (service !in s.enabledServices || isPaused(s, clock)) return emptySet()
        return service.families.filterTo(mutableSetOf()) { isFamilyEnabled(s, service, it) }
    }

    /** The per-app switch for one family, regardless of pause and of the app's own switch. */
    fun isFamilyEnabled(s: PolicyState, service: Service, family: Family): Boolean =
        family == Family.WHOLE_APP || (service to family) !in s.disabledFamilies

    fun setServiceEnabled(s: PolicyState, service: Service, enabled: Boolean, clock: Clock): PolicyState {
        if (!enabled && isStrictActive(s, clock)) throw StrictModeActiveException()
        val set = if (enabled) s.enabledServices + service else s.enabledServices - service
        return s.copy(enabledServices = set)
    }

    fun setFamilyEnabled(s: PolicyState, service: Service, family: Family, enabled: Boolean, clock: Clock): PolicyState {
        require(family in service.families) { "${service.key} has no ${family.key}" }
        if (family == Family.WHOLE_APP) return s
        if (!enabled && isStrictActive(s, clock)) throw StrictModeActiveException()
        val key = service to family
        return s.copy(disabledFamilies = if (enabled) s.disabledFamilies - key else s.disabledFamilies + key)
    }

    fun startPause(s: PolicyState, minutes: Int, clock: Clock): PolicyState {
        require(minutes in PAUSE_DURATIONS_MIN) { "unsupported pause duration" }
        if (isStrictActive(s, clock) && !s.strictAllowsPauses) throw PausesForbiddenException()
        return s.copy(pause = Span.start(clock, minutes * 60_000L))
    }

    fun endPause(s: PolicyState): PolicyState = s.copy(pause = null)

    fun setStrict(s: PolicyState, enabled: Boolean, clock: Clock): PolicyState {
        val active = isStrictActive(s, clock)
        // Repeated enable requests must not renew either the lock or its grace period.
        if (active && enabled) return s
        if (active && !enabled && !canCancelStrict(s, clock)) throw StrictModeActiveException()
        return s.copy(strict = if (enabled) Span.start(clock, STRICT_DURATION_MS) else null)
    }

    fun setStrictAllowsPauses(s: PolicyState, allowed: Boolean, clock: Clock): PolicyState {
        if (allowed && !s.strictAllowsPauses && isStrictActive(s, clock)) throw StrictModeActiveException()
        return s.copy(strictAllowsPauses = allowed)
    }

    /** Turning auto-update off is not a weakening: it freezes the current rules. */
    fun setRulesAutoUpdate(s: PolicyState, enabled: Boolean): PolicyState = s.copy(rulesAutoUpdate = enabled)
}
