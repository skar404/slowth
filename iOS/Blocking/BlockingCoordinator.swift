import Foundation
#if !PAUSE_COORDINATOR_TESTS
import FamilyControls
import DeviceActivity
#endif

/// Host and extension entry points. Durable pause/rest decisions are applied by
/// IOSPauseCoordinator under SQLite locking; soft-monitor races retain their
/// generation and foreground rechecks on both sides of the system write.
enum BlockingCoordinator {
    enum Setting { case recordingProtection, youtube, softYouTube }
    static func settingsChanged(_ setting: Setting, enabled: Bool,
                                facebookSupported: Bool, xSupported: Bool) {
        if enabled {
            hostOpened(facebookSupported: facebookSupported, xSupported: xSupported)
            return
        }
        SoftYouTubeActivityMonitoring.stop()
        switch setting {
        case .recordingProtection:
            for surface in [ManagedSettingsApplier.Surface.apps, .youtube, .instagram, .facebook, .x] {
                ManagedSettingsApplier.clear(surface: surface)
            }
        case .youtube:
            ManagedSettingsApplier.clear(surface: .youtube)
        case .softYouTube:
            if !SharedStore.snapshot().broadcastActive {
                enforceAtRest(SharedStore.snapshot(), facebookSupported: facebookSupported, xSupported: xSupported)
            }
        }
    }

    static func softContext(_ state: SharedState) -> BlockingContext {
        let selected = state.youtubeSelectionData.flatMap {
            try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0)
        }
        return BlockingContext(enabled: state.realtimeShieldEnabled && state.realtimeYouTubeBlockingEnabled,
            recording: state.broadcastActive, foreground: SharedStore.isSlowthAppForeground(),
            soft: state.softYouTubeBlockingEnabled, deferred: state.youtubeShieldRestoreDeferred,
            validSelection: selected?.applicationTokens.count == 1)
    }

    static func enforceAtRest(_ state: SharedState, facebookSupported: Bool, xSupported: Bool) {
        enforcePauseOnlyApps()
        guard state.realtimeShieldEnabled, !state.broadcastActive else { return }
        for target in GroupedApps.isEnabled ? ["apps"] : ["youtube", "instagram", "facebook", "x"] {
            let data = IOSPauseCoordinator.selection(target, state: state)
            let selection = data.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
            let supported = (target != "facebook" || facebookSupported) && (target != "x" || xSupported)
            let context = BlockingContext(target: target,
                enabled: IOSPauseCoordinator.enabled(target, state: state) && supported,
                recording: state.broadcastActive, foreground: SharedStore.isSlowthAppForeground(),
                soft: state.softYouTubeBlockingEnabled, deferred: state.youtubeShieldRestoreDeferred,
                validSelection: selection != nil)
            let decision = BlockingRules.decide(context, .hostAtRest)
            ManagedSettingsApplier.apply(surface: ManagedSettingsApplier.Surface(rawValue: target)!,
                selection: decision.shield == .block ? selection : nil)
        }
    }

    static func enforcePauseOnlyApps() {
        if GroupedApps.isEnabled { return }
        let approved = IOSProtectionAuthorization.approved(AuthorizationCenter.shared.authorizationStatus)
        for target in PauseOnlyApps.targets {
            ManagedSettingsApplier.apply(surface: ManagedSettingsApplier.Surface(rawValue: target)!,
                selection: approved ? PauseOnlyApps.selection(target) : nil)
        }
    }

    static func hostOpened(facebookSupported: Bool, xSupported: Bool) {
        enforcePauseOnlyApps()
        SharedStore.syncRealtimeShieldAuthorization(AuthorizationCenter.shared.authorizationStatus)
        if !IOSProtectionAuthorization.approved(AuthorizationCenter.shared.authorizationStatus) {
            SoftYouTubeActivityMonitoring.stop()
            for surface in [ManagedSettingsApplier.Surface.apps, .youtube, .instagram, .facebook, .x] {
                ManagedSettingsApplier.clear(surface: surface)
            }
        }
        _ = try? IOSPauseCoordinator.snapshot()
        SharedStore.setSlowthAppForeground(true)
        SoftYouTubeActivityMonitoring.stop()
        // The list may have changed since the recording started.
        if SharedStore.snapshot().broadcastActive { RecordingWatchMonitoring.start() }
        if GroupedApps.isEnabled {
            configureGroupedSoft()
            if GroupedApps.usesAppSettings { return }
        }
        let decision = BlockingRules.decide(softContext(SharedStore.snapshot()), .hostOpened)
        if let deferred = decision.deferred { SharedStore.setYouTubeShieldRestoreDeferred(deferred) }
        if decision.shield == .clear { ManagedSettingsApplier.clear(surface: .youtube) }
        enforceAtRest(SharedStore.snapshot(), facebookSupported: facebookSupported, xSupported: xSupported)
    }

    static func hostClosed(facebookSupported: Bool, xSupported: Bool) {
        SharedStore.setSlowthAppForeground(false)
        if GroupedApps.usesAppSettings { configureGroupedSoft(); return }
        let decision = BlockingRules.decide(softContext(SharedStore.snapshot()), .hostClosed)
        if let deferred = decision.deferred { SharedStore.setYouTubeShieldRestoreDeferred(deferred) }
        guard decision.monitor == .start else { SoftYouTubeActivityMonitoring.stop(); return }
        guard SoftYouTubeActivityMonitoring.start() else {
            SharedStore.setYouTubeShieldRestoreDeferred(BlockingRules.decide(softContext(SharedStore.snapshot()), .monitorFailed).deferred!)
            enforceAtRest(SharedStore.snapshot(), facebookSupported: facebookSupported, xSupported: xSupported)
            return
        }
        ManagedSettingsApplier.clear(surface: .youtube)
    }

    /// Returns the recorder's stopped-state YouTube latch. Other detector latches
    /// remain frame-processing state in SampleHandler.
    static func recordingStopped(_ state: SharedState) -> Bool {
        if GroupedApps.usesAppSettings {
            configureGroupedSoft()
            return false
        }
        let decision = BlockingRules.decide(softContext(state), .recordingStopped)
        if let deferred = decision.deferred { SharedStore.setYouTubeShieldRestoreDeferred(deferred) }
        if decision.monitor == .start {
            if !SoftYouTubeActivityMonitoring.start() {
                SharedStore.setYouTubeShieldRestoreDeferred(false)
                return state.realtimeYouTubeBlockingEnabled
            }
        } else {
            SoftYouTubeActivityMonitoring.stop()
        }
        return state.realtimeYouTubeBlockingEnabled && decision.deferred != true
    }

    /// A session leaves soft apps open, so it is never saved without a monitor, not
    /// even while Slowth is on screen: killed there, it gets no hostClosed.
    private static func configureGroupedSoft() {
        SoftYouTubeActivityMonitoring.stop()
        do {
            // Shielded first, opened only once watched: being killed at any point is safe.
            let session = try IOSPauseCoordinator.prepareGroupedSoftSession(isArmed: GroupedSoftActivityMonitoring.isArmed)
            // Apps kept open meanwhile need the old monitor until the new one is armed.
            func stopPrevious() { GroupedSoftActivityMonitoring.stop(except: { GroupedApps.softSession?.watchedGenerations ?? [] }) }
            defer { stopPrevious() }
            guard let session, session.pending == true else { return }
            if session.openTokens.isEmpty { stopPrevious() }
            if GroupedSoftActivityMonitoring.start(session) {
                try IOSPauseCoordinator.groupedSoftArmed(generation: session.generation)
            } else {
                try IOSPauseCoordinator.groupedSoftRegistrationFailed(generation: session.generation)
            }
        } catch {
            GroupedApps.softSession = nil
            ManagedSettingsApplier.apply(surface: .apps, selection: GroupedApps.selection)
        }
    }

    /// One minute of selected apps passed since the last check of the recorder.
    static func checkRecording(_ activity: DeviceActivityName) {
        let liveness: RecordingHealthStore.Liveness
        // Unreadable storage proves nothing: look again after another minute.
        do { liveness = try RecordingHealthStore.shared().declareDeadIfSilent() } catch { liveness = .alive }
        switch liveness {
        case .alive: RecordingWatchMonitoring.start(replacing: activity)
        case .stopped:
            // Killed after turning the flag off, the recorder may not have restored shields.
            enforceAtRest(SharedStore.snapshot(), facebookSupported: true, xSupported: true)
            RecordingWatchMonitoring.stop(activity)
        case .dead:
            // Selected apps were in use, so a saved "Slowth on screen" is a leftover.
            SharedStore.setSlowthAppForeground(false)
            _ = recordingStopped(SharedStore.snapshot())
            enforceAtRest(SharedStore.snapshot(), facebookSupported: true, xSupported: true)
            RecordingWatchMonitoring.stop(activity)
            RTLog.activityMonitor.notice("Recording died without a callback — protection restored")
        }
    }

    static func usageThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        if RecordingWatchMonitoring.owns(activity) { checkRecording(activity); return }
        if let generation = GroupedSoftActivityMonitoring.generation(activity) {
            do {
                if try IOSPauseCoordinator.groupedSoftThreshold(generation: generation, event: event.rawValue) {
                    GroupedSoftActivityMonitoring.stop(generation: generation)
                }
            } catch {
                // This event won't come again. Close every soft app; the next time Slowth
                // opens, it arms a new session. The monitor goes last: killed before that,
                // the other apps' events still close them.
                if let session = GroupedApps.softSession,
                   session.generation == generation || session.pending == true { GroupedApps.softSession = nil }
                // A running pause keeps its apps open; its end then closes all of them.
                if GroupedApps.softSession == nil, !BlockingPauseMonitor.hasRunningPause,
                   !SharedStore.snapshot().broadcastActive {
                    ManagedSettingsApplier.apply(surface: .apps, selection: GroupedApps.selection)
                }
                GroupedSoftActivityMonitoring.stop(generation: generation)
            }
            return
        }
        guard !GroupedApps.usesAppSettings,
              let generation = SoftYouTubeActivityMonitoring.generation(for: activity, event: event) else { return }
        let state = SharedStore.snapshot()
        var context = softContext(state)
        context.currentGeneration = SharedStore.softYouTubeMonitorGeneration() == generation
        let decision = BlockingRules.decide(context, .usageThreshold)
        guard decision.shield == .block,
              let data = state.youtubeSelectionData,
              let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            SoftYouTubeActivityMonitoring.stop(activity: activity, generation: generation)
            return
        }
        ManagedSettingsApplier.apply(surface: .youtube, selection: selection)
        // Preserve the existing post-write race check: a newer foreground
        // transition wins even when it happens while Shield is being written.
        guard !SharedStore.isSlowthAppForeground(),
              SharedStore.softYouTubeMonitorGeneration() == generation else {
            ManagedSettingsApplier.clear(surface: .youtube)
            SoftYouTubeActivityMonitoring.stop(activity: activity, generation: generation)
            return
        }
        SharedStore.setYouTubeShieldRestoreDeferred(false)
        SoftYouTubeActivityMonitoring.stop(activity: activity, generation: generation)
    }
}
