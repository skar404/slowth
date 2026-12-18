package app.slowth.ui

import android.content.Context
import android.os.SystemClock
import android.widget.Toast
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.slowth.BuildConfig
import app.slowth.R
import app.slowth.SlowthApp
import app.slowth.detect.Family
import app.slowth.detect.Inspector
import app.slowth.detect.Service
import app.slowth.detect.SlowthAccessibilityService
import app.slowth.policy.PausesForbiddenException
import app.slowth.policy.Policy
import app.slowth.policy.PolicyState
import app.slowth.policy.StrictModeActiveException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
fun SlowthScreen(app: SlowthApp) {
    val ctx = LocalContext.current
    val settings = app.settings
    val clock = settings.clock
    val state by settings.state.collectAsStateWithLifecycle()
    val today by app.counters.today.collectAsStateWithLifecycle()

    // One-second tick drives countdowns and re-reads whether the service is enabled.
    var tick by remember { mutableLongStateOf(0L) }
    var serviceOn by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        while (true) {
            tick = clock.elapsedMs()
            serviceOn = SystemLinks.isServiceEnabled(ctx) && SlowthAccessibilityService.running
            app.counters.refresh()
            delay(1000)
        }
    }

    var showDisclosure by remember { mutableStateOf(false) }
    var debugMode by remember { mutableStateOf(settings.debugMode) }

    fun apply(transition: (PolicyState) -> PolicyState) {
        try {
            settings.update(transition)
        } catch (_: StrictModeActiveException) {
            toast(ctx, ctx.getString(R.string.error_strict))
        } catch (_: PausesForbiddenException) {
            toast(ctx, ctx.getString(R.string.pause_forbidden))
        }
    }

    // Countdowns are computed here, where [tick] is read, so they refresh every second.
    val tickNow = tick
    val strictActive = tickNow >= 0 && Policy.isStrictActive(state, clock)
    val paused = Policy.isPaused(state, clock)
    val pauseLeft = state.pause?.takeIf { paused }?.let { formatRemaining(ctx, it.remainingMs(clock)) }
    val strictLeft = state.strict?.takeIf { strictActive }?.let { formatRemaining(ctx, it.remainingMs(clock)) }
    // Re-read every few seconds: apps get installed while Slowth is open.
    val installed = remember(tickNow / 5000) { Service.entries.filter { SystemLinks.isInstalled(ctx, it) }.toSet() }
    val cancelLeftSec = state.strict?.takeIf { Policy.canCancelStrict(state, clock) }
        ?.let { ((Policy.STRICT_CANCEL_WINDOW_MS - it.elapsedIn(clock)) / 1000).toInt() }

    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        Column(
            Modifier
                .windowInsetsPadding(WindowInsets.safeDrawing)
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("Slowth 🦥", style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold)
            Text(stringResource(R.string.tagline), style = MaterialTheme.typography.bodyMedium)

            // Status
            Section(
                title = stringResource(if (serviceOn) R.string.status_on_title else R.string.status_off_title),
                highlight = !serviceOn,
            ) {
                Text(stringResource(if (serviceOn) R.string.status_on_body else R.string.status_off_body))
                if (!serviceOn) {
                    Button(onClick = {
                        if (settings.disclosureAccepted) SystemLinks.openAccessibilitySettings(ctx) else showDisclosure = true
                    }) { Text(stringResource(R.string.status_turn_on)) }
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                        Text(stringResource(R.string.status_restricted_hint), style = MaterialTheme.typography.bodySmall)
                        TextButton(onClick = { SystemLinks.openAppInfo(ctx) }) { Text(stringResource(R.string.status_open_app_info)) }
                    }
                }
                Text(pluralStringResource(R.plurals.stats_today, today.total, today.total), style = MaterialTheme.typography.bodySmall)
            }

            // Pause
            Section(stringResource(R.string.pause_title)) {
                if (pauseLeft != null) {
                    Text(stringResource(R.string.pause_active, pauseLeft))
                    OutlinedButton(onClick = { apply(Policy::endPause) }) { Text(stringResource(R.string.pause_end)) }
                } else {
                    Text(stringResource(R.string.pause_body))
                    val forbidden = strictActive && !state.strictAllowsPauses
                    if (forbidden) Text(stringResource(R.string.pause_forbidden), color = MaterialTheme.colorScheme.error)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Policy.PAUSE_DURATIONS_MIN.forEach { min ->
                            OutlinedButton(enabled = !forbidden, onClick = { apply { Policy.startPause(it, min, clock) } }) {
                                Text(stringResource(R.string.pause_minutes, min))
                            }
                        }
                    }
                }
            }

            // Apps
            Section(stringResource(R.string.services_title)) {
                Service.entries.forEach { service ->
                    val note = listOfNotNull(
                        if (service == Service.TIKTOK) stringResource(R.string.service_note_feed_locked) else null,
                        if (service == Service.FACEBOOK) stringResource(R.string.service_note_beta) else null,
                        if (service !in installed) stringResource(R.string.service_not_installed) else null,
                    ).joinToString(" · ")
                    val serviceOn = service in state.enabledServices
                    SwitchRow(
                        title = service.displayName,
                        subtitle = note.ifEmpty { null },
                        checked = serviceOn,
                        onChange = { on -> apply { Policy.setServiceEnabled(it, service, on, clock) } },
                    )
                    // Apps with more than one family (Instagram, Facebook) get a switch per family.
                    if (serviceOn && service.families.size > 1) {
                        service.families.forEach { family ->
                            SwitchRow(
                                title = stringResource(familyLabel(service, family)),
                                subtitle = null,
                                checked = Policy.isFamilyEnabled(state, service, family),
                                indent = true,
                            ) { on -> apply { Policy.setFamilyEnabled(it, service, family, on, clock) } }
                        }
                    }
                }
            }

            // Strict mode
            Section(stringResource(R.string.strict_title)) {
                Text(stringResource(R.string.strict_body), style = MaterialTheme.typography.bodySmall)
                SwitchRow(
                    title = stringResource(R.string.strict_switch),
                    subtitle = strictLeft?.let { stringResource(R.string.strict_active, it) },
                    checked = strictActive,
                ) { on -> apply { Policy.setStrict(it, on, clock) } }
                cancelLeftSec?.let {
                    Text(stringResource(R.string.strict_cancel_until, it), style = MaterialTheme.typography.bodySmall)
                }
                SwitchRow(stringResource(R.string.strict_allow_pauses), null, state.strictAllowsPauses) { on ->
                    apply { Policy.setStrictAllowsPauses(it, on, clock) }
                }
            }

            // Rules
            RulesSection(app, state, strictActive) { t -> apply(t) }

            // Reliability
            Section(stringResource(R.string.reliability_title)) {
                Text(stringResource(R.string.reliability_body), style = MaterialTheme.typography.bodySmall)
                OutlinedButton(onClick = { SystemLinks.openBatterySettings(ctx) }) { Text(stringResource(R.string.reliability_button)) }
            }

            // About; tapping the version seven times toggles debug mode (like the iOS hidden debug mode).
            Section(stringResource(R.string.about_title)) {
                Text(stringResource(R.string.about_privacy), style = MaterialTheme.typography.bodySmall)
                var taps by remember { mutableIntStateOf(0) }
                Text(
                    stringResource(R.string.about_version, BuildConfig.VERSION_NAME),
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.clickable {
                        if (++taps >= 7 && !debugMode) {
                            taps = 0
                            debugMode = true
                            settings.debugMode = true
                            toast(ctx, ctx.getString(R.string.debug_enabled))
                        }
                    },
                )
                TextButton(onClick = { SystemLinks.openSource(ctx) }) { Text(stringResource(R.string.about_source)) }
            }

            if (debugMode) {
                InspectorSection(onDisable = { debugMode = false; settings.debugMode = false })
            }
            Spacer(Modifier.height(24.dp))
        }
    }

    if (showDisclosure) {
        AlertDialog(
            onDismissRequest = { showDisclosure = false },
            title = { Text(stringResource(R.string.disclosure_title)) },
            text = { Text(stringResource(R.string.disclosure_body)) },
            confirmButton = {
                Button(onClick = {
                    settings.disclosureAccepted = true
                    showDisclosure = false
                    SystemLinks.openAccessibilitySettings(ctx)
                }) { Text(stringResource(R.string.disclosure_accept)) }
            },
            dismissButton = { TextButton(onClick = { showDisclosure = false }) { Text(stringResource(R.string.disclosure_decline)) } },
        )
    }
}

@Composable
private fun RulesSection(app: SlowthApp, state: PolicyState, strictActive: Boolean, apply: ((PolicyState) -> PolicyState) -> Unit) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    var version by remember { mutableIntStateOf(app.rules.current.version) }
    var busy by remember { mutableStateOf(false) }
    Section(stringResource(R.string.rules_title)) {
        Text(stringResource(R.string.rules_version, version), style = MaterialTheme.typography.bodySmall)
        SwitchRow(stringResource(R.string.rules_auto), stringResource(R.string.rules_auto_desc), state.rulesAutoUpdate) { on ->
            apply { Policy.setRulesAutoUpdate(it, on) }
        }
        OutlinedButton(enabled = !busy, onClick = {
            if (strictActive) {
                toast(ctx, ctx.getString(R.string.rules_strict)); return@OutlinedButton
            }
            busy = true
            scope.launch {
                val result = withContext(Dispatchers.IO) { app.rules.fetch(app.settings.clock.wallMs(), strictActive = false) }
                busy = false
                version = app.rules.current.version
                toast(
                    ctx,
                    result.fold(
                        onSuccess = { updated -> ctx.getString(if (updated) R.string.rules_updated else R.string.rules_up_to_date) },
                        onFailure = { ctx.getString(R.string.rules_failed, it.message ?: it.javaClass.simpleName) },
                    ),
                )
            }
        }) { Text(stringResource(R.string.rules_update_now)) }
    }
}

@Composable
private fun InspectorSection(onDisable: () -> Unit) {
    val ctx = LocalContext.current
    var dumps by remember { mutableStateOf(Inspector.dumps(ctx)) }
    LaunchedEffect(Unit) {
        while (true) {
            dumps = Inspector.dumps(ctx)
            delay(2000)
        }
    }
    Section(stringResource(R.string.debug_title)) {
        Text(stringResource(R.string.debug_body), style = MaterialTheme.typography.bodySmall)
        Button(onClick = {
            val ok = Inspector.arm(SystemClock.uptimeMillis())
            toast(ctx, ctx.getString(if (ok) R.string.debug_armed else R.string.debug_not_running))
        }) { Text(stringResource(R.string.debug_arm)) }
        dumps.take(10).forEach { file ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(file.name, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
                TextButton(onClick = { SystemLinks.share(ctx, file) }) { Text(stringResource(R.string.debug_share)) }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (dumps.isNotEmpty()) {
                OutlinedButton(onClick = { dumps.forEach { it.delete() }; dumps = emptyList() }) {
                    Text(stringResource(R.string.debug_delete_all))
                }
            }
            TextButton(onClick = onDisable) { Text(stringResource(R.string.debug_off)) }
        }
    }
}

@Composable
private fun Section(title: String, highlight: Boolean = false, content: @Composable () -> Unit) {
    Card(
        Modifier.fillMaxWidth(),
        colors = if (highlight) CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.errorContainer) else CardDefaults.cardColors(),
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            content()
        }
    }
}

@Composable
private fun SwitchRow(
    title: String,
    subtitle: String?,
    checked: Boolean,
    indent: Boolean = false,
    onChange: (Boolean) -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .clickable { onChange(!checked) }
            .padding(start = if (indent) 24.dp else 0.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            subtitle?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        }
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

/** Label for a per-app family switch: each app has its own name for short videos. */
private fun familyLabel(service: Service, family: Family): Int = when {
    family == Family.STORIES -> R.string.family_stories
    service == Service.SNAPCHAT -> R.string.family_spotlight
    service == Service.TIKTOK -> R.string.family_feed
    else -> R.string.family_reels
}

private fun formatRemaining(ctx: Context, ms: Long): String {
    val totalSec = (ms + 999) / 1000
    val h = totalSec / 3600
    val m = (totalSec % 3600) / 60
    val s = totalSec % 60
    return if (h > 0) ctx.getString(R.string.duration_hm, h.toInt(), m.toInt()) else ctx.getString(R.string.duration_ms, m.toInt(), s.toInt())
}

private fun toast(ctx: Context, text: String) = Toast.makeText(ctx, text, Toast.LENGTH_SHORT).show()
