import WidgetKit
import Foundation
import ReplayKit
#if canImport(FamilyControls)
import FamilyControls
#endif

// Release uses Flat 11 scores; Debug can compare hierarchical/cascade models.
// Observation storage is pure; timing, routing and enforcement stay here.
final class SampleHandler: RPBroadcastSampleHandler {
    // ReplayKit callbacks and the rest watchdog share classifier/latch state.
    private var admission = RecordingAdmission()
    private var recordingHealthSession: String?
    private let processingLock = NSRecursiveLock()
    private var restWatchdog: DispatchSourceTimer?
    private var classifier: (any SurfaceClassifying)?
    private var metadata: SurfaceModelMetadata?
    private var lastInferenceTimestamp: Double?
    private var timestampClock = CascadeTimestampClock()
    private var receivedVideoFrames = 0
    private var inferenceCount = 0
    private var lastPrediction: SurfacePrediction?
    private var cascadeEvidenceBoundary = CascadeEvidenceBoundary()
    private var lastInferenceDurationMS: Double?
    private var inferenceDurationsMS: [Double] = []
    private var peakFootprintMB: Double = 0
    private var classifierStatus = "not started"
    private var classifierError: String?
    private var classifierRetry = ClassifierRetry()
    /// After a failure a loaded model proves nothing: shields stay until it predicts. A status string
    /// cannot carry this, it also becomes "disabled" when the content rules change.
    private var awaitingPrediction = false
    private var classifierUsable: Bool { classifier != nil && !awaitingPrediction }
    private var lastDiagnosticsWrite = Date.distantPast
    private var lastTelemetryLog = Date.distantPast
    private var recordingGroupRules = GroupedContentRules()
    private var lastDisabledGroupWrite = -Double.infinity
    private var groupDetectedKinds = Set<GroupedContentRules.Kind>()
    private var groupShieldLatched = false
    private var lastGroupGrantID: String?
    private var youtubeShieldLatched = false
    private var instagramShieldLatched = false
    private var facebookShieldLatched = false
    private var xShieldLatched = false
    private var recorderBindings = IOSRecorderBindings()
    private var detectionRestGrants: [String: IOSDetectionRest] = [:]
    private var lastRestGrantRead = -Double.infinity
    private var youtubeGraceUntil: Date?
    private var instagramGraceUntil: Date?
    private var facebookGraceUntil: Date?
    private var xGraceUntil: Date?
    private var lastHandledYouTubeUnlockAt: String?
    private var lastHandledInstagramUnlockAt: String?
    private var lastHandledFacebookUnlockAt: String?
    private var lastHandledXUnlockAt: String?
    private var lastWatchAttempt: TimeInterval = 0
    private var observations = SurfaceObservationState()
    private var recordingBackend: ModelBackend = ModelSettings.defaultBackend

    private func admitRecording() -> Bool {
        AppGroup.defaults.synchronize()
        guard admission.enter(hasSelection: SharedStore.hasRecordingSelection()) else {
            // A resumed session has already applied its at-rest policy in pause.
            // Rejection only closes local resources; it must not touch the ledger,
            // shields, startup grace, or broadcastActive (including in finished).
            stopRestWatchdog()
            finishBroadcastWithError(NSError(domain: "Slowth.Recording", code: 1,
                userInfo: [NSLocalizedDescriptionKey: AppLocalization.string(
                    "First open Slowth and choose at least one app")]))
            return false
        }
        return true
    }

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        processingLock.lock()
        defer { processingLock.unlock() }
        guard admitRecording() else { return }
        RTLog.sampleHandler.notice("broadcastStarted — loading selected surface classifier")
        do { recordingHealthSession = try RecordingHealthStore.shared().start() }
        catch {
            finishBroadcastWithError(NSError(domain: "Slowth.RecordingHealth", code: 1,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Could not start recording. Please try again.", table: "ApplicationNavigation", bundle: ShieldLocalization.bundle(in: .main))]))
            return
        }
        // Only now: a recording that failed to start must leave soft blocking armed.
        SoftYouTubeActivityMonitoring.stop()
        GroupedSoftActivityMonitoring.stop()
        RecordingWatchMonitoring.start()
        WidgetCenter.shared.reloadTimelines(ofKind: BroadcastShortcut.widgetKind)
        resetSessionState()
        recordingGroupRules = GroupedApps.contentRules
        // Freeze the choice before a delayed load or a retry after pause/failure.
        #if DEBUG
        recordingBackend = DebugModelSettings.resolve(
            stored: AppGroup.defaults.string(forKey: DebugModelSettings.storageKey),
            debugEnabled: DebugMode.isEnabled,
            cascadeAvailable: DebugModelSettings.cascadeAvailable)
        #else
        recordingBackend = ModelSettings.defaultBackend
        #endif
        let sharedState = SharedStore.snapshot()
        if sharedState.realtimeShieldEnabled && (!GroupedApps.isEnabled || recordingGroupRules.hasEnabledContent) {
            loadClassifier()
        } else {
            classifierStatus = "disabled"
        }
        publishDiagnostics(force: true)
        do {
            try publishClassifierAvailability(sharedState)
            try IOSPauseCoordinator.beginRecordingGrace()
        } catch { RTLog.sampleHandler.error("Could not persist recording startup grace: \(String(describing: error), privacy: .public)") }
        prepareEnabledSurfacesForActiveBroadcast(sharedState)
        startRestWatchdog()
    }

    override func broadcastPaused() {
        processingLock.lock()
        defer { processingLock.unlock() }
        guard admission.active else { return }
        admission.pause()
        RTLog.sampleHandler.notice("broadcastPaused — applying at-rest shield policy")
        stopRestWatchdog()
        guard let session = recordingHealthSession,
              (try? RecordingHealthStore.shared().stopForGood(session: session)) == true else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: BroadcastShortcut.widgetKind)
        resetStreaks()
        prepareEnabledSurfacesAfterBroadcastStops()
        _ = try? IOSPauseCoordinator.snapshot()
        publishDiagnostics(force: true)
        reshieldEnabledSurfaces()
        // Last: until shields are back, the watch is what would notice a crash.
        RecordingWatchMonitoring.stop()
    }

    override func broadcastResumed() {
        processingLock.lock()
        defer { processingLock.unlock() }
        guard admitRecording() else { return }
        RTLog.sampleHandler.notice("broadcastResumed — restoring surface classifier state")
        do { recordingHealthSession = try RecordingHealthStore.shared().start() }
        catch {
            finishBroadcastWithError(NSError(domain: "Slowth.RecordingHealth", code: 1,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Could not start recording. Please try again.", table: "ApplicationNavigation", bundle: ShieldLocalization.bundle(in: .main))]))
            return
        }
        // Only now: a recording that failed to start must leave soft blocking armed.
        SoftYouTubeActivityMonitoring.stop()
        GroupedSoftActivityMonitoring.stop()
        RecordingWatchMonitoring.start()
        WidgetCenter.shared.reloadTimelines(ofKind: BroadcastShortcut.widgetKind)
        recordingGroupRules = GroupedApps.contentRules
        resetStreaks()
        resetLatchesForActiveBroadcast()
        lastInferenceTimestamp = nil
        timestampClock = CascadeTimestampClock()
        classifierRetry = ClassifierRetry()
        let sharedState = SharedStore.snapshot()
        if classifier == nil {
            if sharedState.realtimeShieldEnabled && (!GroupedApps.isEnabled || recordingGroupRules.hasEnabledContent) {
                loadClassifier()
            } else {
                classifierStatus = "disabled" // An earlier failure must not keep the model from loading later.
            }
        }
        publishDiagnostics(force: true)
        do {
            try publishClassifierAvailability(sharedState)
            try IOSPauseCoordinator.beginRecordingGrace()
        } catch { RTLog.sampleHandler.error("Could not persist recording startup grace: \(String(describing: error), privacy: .public)") }
        prepareEnabledSurfacesForActiveBroadcast(sharedState)
        startRestWatchdog()
    }

    override func broadcastFinished() {
        processingLock.lock()
        defer { processingLock.unlock() }
                guard admission.admitted else { return }
        admission.finish()
        RTLog.sampleHandler.notice("broadcastFinished — applying at-rest shield policy")
        stopRestWatchdog()
        guard let session = recordingHealthSession,
              (try? RecordingHealthStore.shared().stopForGood(session: session)) == true else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: BroadcastShortcut.widgetKind)
        recordingHealthSession = nil
        resetStreaks()
        prepareEnabledSurfacesAfterBroadcastStops()
        _ = try? IOSPauseCoordinator.snapshot()
        publishDiagnostics(force: true)
        reshieldEnabledSurfaces()
        // Last: until shields are back, the watch is what would notice a crash.
        RecordingWatchMonitoring.stop()
    }

    override func processSampleBuffer(
        _ sampleBuffer: CMSampleBuffer,
        with sampleBufferType: RPSampleBufferType
    ) {
        processingLock.lock()
        defer { processingLock.unlock() }
        guard admission.active, sampleBufferType == .video else { return }
        var sharedState = SharedStore.snapshot()
        guard sharedState.broadcastActive, sharedState.realtimeShieldEnabled else { return }
        let now = Date()
        consumeUnlockRequests(at: now)
        if GroupedApps.isEnabled {
            sharedState.realtimeYouTubeBlockingEnabled = recordingGroupRules.shortVideos
            sharedState.realtimeInstagramReelsBlockingEnabled = recordingGroupRules.shortVideos
            sharedState.realtimeInstagramStoriesBlockingEnabled = recordingGroupRules.stories
            sharedState.realtimeFacebookReelsBlockingEnabled = recordingGroupRules.shortVideos && recordingBackend.supportsFacebook
            sharedState.realtimeFacebookStoriesBlockingEnabled = recordingGroupRules.stories && recordingBackend.supportsFacebook
            sharedState.realtimeXReelsBlockingEnabled = recordingGroupRules.shortVideos && recordingBackend.supportsX
        }
        if classifier == nil && classifierStatus == "disabled" && (!GroupedApps.isEnabled || recordingGroupRules.hasEnabledContent) {
            loadClassifier()
            try? publishClassifierAvailability(sharedState)
        }
        if classifierStatus == "failed", classifier == nil, !GroupedApps.isEnabled || recordingGroupRules.hasEnabledContent,
           classifierRetry.shouldLoad(at: ProcessInfo.processInfo.systemUptime) {
            loadClassifier()
            // A loaded model may fail again: shields and the shown failure stay until its first prediction.
            classifierStatus = "failed"
        }
        receivedVideoFrames += 1

        if GroupedApps.isEnabled && !recordingGroupRules.hasEnabledContent {
            // No model is needed. Coordinator still enforces unfinished rests,
            // ordinary pauses and recording-stop protection.
            let uptime = ProcessInfo.processInfo.systemUptime
            if uptime - lastDisabledGroupWrite >= 0.25 {
                lastDisabledGroupWrite = uptime
                ManagedSettingsApplier.clear(surface: .apps)
            }
            classifierStatus = "disabled"
            publishDiagnostics(force: false)
            return
        }

        guard let classifier else {
            failCloseEnabledSurfaces(sharedState)
            publishDiagnostics(force: false)
            return
        }

        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let observation = timestampClock.resolve(
            pts: timestamp.isValid ? CMTimeGetSeconds(timestamp) : .nan,
            uptime: ProcessInfo.processInfo.systemUptime)
        let interval = metadata?.inferenceIntervalSeconds ?? 0.25
        let sampling = observation.reset ? CascadeSampling.sample(reset: true)
            : CascadeSampling.decide(timestamp: observation.seconds, previous: lastInferenceTimestamp, interval: interval)
        switch sampling {
        case .skip:
            publishDiagnostics(force: false)
            return
        case .sample(let reset):
            if reset { resetStreaks() }
        }
        if classifier is FlatClassifier, let previous = lastInferenceTimestamp,
           observation.seconds - previous > 1.25 { resetStreaks() }
        lastInferenceTimestamp = observation.seconds

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            failInference("sample has no pixel buffer", sharedState: sharedState)
            return
        }

        let startedAt = CFAbsoluteTimeGetCurrent()
        do {
            let enabledApps = CascadePolicy.enabledApps(
                youtube: sharedState.realtimeYouTubeBlockingEnabled,
                reels: sharedState.realtimeInstagramReelsBlockingEnabled,
                stories: sharedState.realtimeInstagramStoriesBlockingEnabled,
                facebookReels: sharedState.realtimeFacebookReelsBlockingEnabled,
                facebookStories: sharedState.realtimeFacebookStoriesBlockingEnabled,
                xReels: sharedState.realtimeXReelsBlockingEnabled)
            let prediction = try classifier.predict(pixelBuffer: pixelBuffer, enabledApps: enabledApps)
            guard let youtubeThreshold = classifier.metadata.threshold(for: .youtubeShorts),
                  let instagramReelsThreshold = classifier.metadata.threshold(for: .instagramReels),
                  let instagramStoriesThreshold = classifier.metadata.threshold(
                      for: .instagramStories
                  ) else {
                throw SurfaceClassifierError.invalidMetadata
            }
            classifierRetry.succeeded()
            if awaitingPrediction {
                awaitingPrediction = false
                do { try publishClassifierAvailability(sharedState) } catch {
                    // The model works, only the shared state was not saved. Keep the model and the shields:
                    // the next frame publishes again.
                    awaitingPrediction = true
                    failCloseEnabledSurfaces(sharedState)
                    publishDiagnostics(force: false)
                    RTLog.sampleHandler.error("Could not publish the recovered model: \(String(describing: error), privacy: .public)")
                    return
                }
                resetLatchesForActiveBroadcast()
                resetStreaks()
            }
            let durationMS = (CFAbsoluteTimeGetCurrent() - startedAt) * 1_000
            if let routing = prediction.routing {
                var boundary = cascadeEvidenceBoundary
                if boundary.observe(app: routing.app, timestamp: observation.seconds,
                                    maxGap: routing.maxEvidenceGapSeconds) {
                    resetStreaks()
                }
                cascadeEvidenceBoundary = boundary
                if routing.app != lastPrediction?.routing?.app || routing.reason != lastPrediction?.routing?.reason {
                    RTLog.sampleHandler.debug("Cascade route=\(routing.app?.rawValue ?? "unknown", privacy: .public) reason=\(routing.reason, privacy: .public)")
                }
            }
            recordInference(prediction, durationMS: durationMS)
            let youtubeVerdict = !ignoresDetection("youtube") && sharedState.realtimeYouTubeBlockingEnabled && prediction.probability(for: .youtubeShorts) >= youtubeThreshold
            let instagramReelsVerdict = !ignoresDetection("instagram") && sharedState.realtimeInstagramReelsBlockingEnabled
                && prediction.probability(for: .instagramReels) >= instagramReelsThreshold
            let instagramStoriesVerdict = !ignoresDetection("instagram") && sharedState.realtimeInstagramStoriesBlockingEnabled
                && prediction.probability(for: .instagramStories) >= instagramStoriesThreshold
            let facebookReelsVerdict = !ignoresDetection("facebook") && sharedState.realtimeFacebookReelsBlockingEnabled
                && prediction.probability(for: .facebookReels) >= (classifier.metadata.threshold(for: .facebookReels) ?? .infinity)
            let xReelsVerdict = !ignoresDetection("x") && sharedState.realtimeXReelsBlockingEnabled
                && prediction.probability(for: .xReels) >= (classifier.metadata.threshold(for: .xReels) ?? .infinity)
            let facebookStoriesVerdict = !ignoresDetection("facebook") && sharedState.realtimeFacebookStoriesBlockingEnabled
                && prediction.probability(for: .facebookStories) >= (classifier.metadata.threshold(for: .facebookStories) ?? .infinity)
            updateCandidateStreaks(
                youtubeVerdict: youtubeVerdict,
                instagramReelsVerdict: instagramReelsVerdict,
                instagramStoriesVerdict: instagramStoriesVerdict,
                facebookReelsVerdict: facebookReelsVerdict,
                xReelsVerdict: xReelsVerdict,
                facebookStoriesVerdict: facebookStoriesVerdict,
                requiredHits: classifier.metadata.requiredConsecutiveHits,
                observationWindowFrames: classifier.metadata.effectiveObservationWindowFrames
            )
            if GroupedApps.isEnabled {
                enforceGroup(requiredHits: classifier.metadata.requiredConsecutiveHits, state: sharedState, now: now)
            } else {
            enforceYouTube(
                requiredHits: classifier.metadata.requiredConsecutiveHits,
                sharedState: sharedState,
                now: now
            )
            enforceInstagram(
                reelsVerdict: instagramReelsVerdict,
                storiesVerdict: instagramStoriesVerdict,
                requiredHits: classifier.metadata.requiredConsecutiveHits,
                sharedState: sharedState,
                now: now
            )
            enforceFacebook(
                reelsVerdict: facebookReelsVerdict,
                storiesVerdict: facebookStoriesVerdict,
                requiredHits: classifier.metadata.requiredConsecutiveHits,
                sharedState: sharedState,
                now: now
            )
            enforceX(verdict: xReelsVerdict, requiredHits: classifier.metadata.requiredConsecutiveHits, sharedState: sharedState, now: now)
            }
            classifierStatus = "ready"
            classifierError = nil
        } catch {
            self.classifier = nil
            metadata = nil
            failInference(error.localizedDescription, sharedState: sharedState)
        }
        publishDiagnostics(force: classifierStatus == "failed")
    }

    private func resetSessionState() {
        classifier = nil
        metadata = nil
        classifierRetry = ClassifierRetry()
        awaitingPrediction = false
        resetStreaks()
        resetLatchesForActiveBroadcast()
        receivedVideoFrames = 0
        inferenceCount = 0
        lastPrediction = nil
        lastInferenceDurationMS = nil
        inferenceDurationsMS.removeAll(keepingCapacity: true)
        peakFootprintMB = 0
        lastInferenceTimestamp = nil
        timestampClock = CascadeTimestampClock()
        observations.resetSession()
    }

    private func resetStreaks() {
        cascadeEvidenceBoundary = CascadeEvidenceBoundary()
        observations.resetObservations()
    }

    private func resetLatchesForActiveBroadcast() {
        groupShieldLatched = false
        groupDetectedKinds.removeAll()
        lastDisabledGroupWrite = -Double.infinity
        lastGroupGrantID = nil
        detectionRestGrants = [:]
        lastRestGrantRead = -Double.infinity
        youtubeShieldLatched = false
        instagramShieldLatched = false
        facebookShieldLatched = false
        xShieldLatched = false
        youtubeGraceUntil = nil
        instagramGraceUntil = nil
        facebookGraceUntil = nil
        xGraceUntil = nil
        lastHandledYouTubeUnlockAt = nil
        lastHandledInstagramUnlockAt = nil
        lastHandledFacebookUnlockAt = nil
        lastHandledXUnlockAt = nil
    }

    private func publishClassifierAvailability(_ state: SharedState) throws {
        if GroupedApps.isEnabled && !recordingGroupRules.hasEnabledContent {
            try IOSPauseCoordinator.setInferenceFailure(false, state: state)
            return
        }
        try IOSPauseCoordinator.setInferenceFailure(!classifierUsable, state: state)
        if metadata?.threshold(for: .youtubeShorts) == nil {
            try IOSPauseCoordinator.setInferenceFailure(true, state: state, target: "youtube")
        }
        if metadata?.threshold(for: .instagramReels) == nil || metadata?.threshold(for: .instagramStories) == nil {
            try IOSPauseCoordinator.setInferenceFailure(true, state: state, target: "instagram")
        }
        if recordingBackend.supportsFacebook && (metadata?.threshold(for: .facebookReels) == nil || metadata?.threshold(for: .facebookStories) == nil) {
            try IOSPauseCoordinator.setInferenceFailure(true, state: state, target: "facebook")
        }
        if recordingBackend.supportsX && metadata?.threshold(for: .xReels) == nil {
            try IOSPauseCoordinator.setInferenceFailure(true, state: state, target: "x")
        }
    }

    private func prepareEnabledSurfacesForActiveBroadcast(_ sharedState: SharedState) {
        if GroupedApps.isEnabled {
            ManagedSettingsApplier.apply(surface: .apps, selection: recordingGroupRules.hasEnabledContent && !classifierUsable ? GroupedApps.selection : nil)
            return
        }
        for surface in [ManagedSettingsApplier.Surface.youtube, .instagram, .facebook, .x] {
            let supported = (surface != .facebook || metadata?.threshold(for: .facebookReels) != nil)
                && (surface != .x || metadata?.threshold(for: .xReels) != nil)
            let context = BlockingContext(target: surface.rawValue,
                enabled: surface == .youtube ? sharedState.realtimeYouTubeBlockingEnabled :
                    surface == .instagram ? sharedState.realtimeInstagramBlockingEnabled :
                    surface == .facebook ? sharedState.realtimeFacebookBlockingEnabled : sharedState.realtimeXBlockingEnabled,
                recording: true, inferenceFailed: !classifierUsable || !supported)
            let decision = BlockingRules.decide(context, .recordingStarted)
            if decision.shield == .block { applyShield(surface: surface) }
            else { ManagedSettingsApplier.clear(surface: surface) }
        }
    }

    private func prepareEnabledSurfacesAfterBroadcastStops() {
        let sharedState = SharedStore.snapshot()
        youtubeShieldLatched = BlockingCoordinator.recordingStopped(sharedState)
        instagramShieldLatched = sharedState.realtimeInstagramBlockingEnabled
        facebookShieldLatched = sharedState.realtimeFacebookBlockingEnabled
        xShieldLatched = sharedState.realtimeXBlockingEnabled
    }

    private func recordInference(_ prediction: SurfacePrediction, durationMS: Double) {
        inferenceCount += 1
        lastPrediction = prediction
        lastInferenceDurationMS = durationMS
        inferenceDurationsMS.append(durationMS)
        if inferenceDurationsMS.count > 256 {
            inferenceDurationsMS.removeFirst(inferenceDurationsMS.count - 256)
        }
    }

    private func updateCandidateStreaks(
        youtubeVerdict: Bool,
        instagramReelsVerdict: Bool,
        instagramStoriesVerdict: Bool,
        facebookReelsVerdict: Bool,
        xReelsVerdict: Bool,
        facebookStoriesVerdict: Bool,
        requiredHits: Int,
        observationWindowFrames: Int
    ) {
        let previousYouTube = observations.youtubeCandidateEvents
        let previousInstagram = observations.instagramCandidateEvents
        let previousStories = observations.instagramStoriesCandidateEvents
        observations.append(
            youtubeVerdict: youtubeVerdict, instagramReelsVerdict: instagramReelsVerdict,
            instagramStoriesVerdict: instagramStoriesVerdict, facebookReelsVerdict: facebookReelsVerdict,
            xReelsVerdict: xReelsVerdict, facebookStoriesVerdict: facebookStoriesVerdict,
            requiredHits: requiredHits, observationWindowFrames: observationWindowFrames)
        if observations.youtubeCandidateEvents > previousYouTube {
            RTLog.sampleHandler.notice("Surface candidate — youtube/shorts")
        }
        if observations.instagramCandidateEvents > previousInstagram {
            RTLog.sampleHandler.notice("Surface candidate — instagram/reels")
        }
        if observations.instagramStoriesCandidateEvents > previousStories {
            RTLog.sampleHandler.notice("Surface candidate — instagram/stories")
        }
    }


    private func enforceGroup(requiredHits: Int, state: SharedState, now: Date) {
        if ignoresDetection("apps") {
            groupShieldLatched = false
            groupDetectedKinds.removeAll()
            resetStreaks()
        } else {
            let kinds = recordingGroupRules.detectedKinds(
                shortVideoHits: [observations.youtubeShortsStreak, observations.instagramReelsStreak,
                                 observations.facebookReelsStreak, observations.xReelsStreak],
                storyHits: [observations.instagramStoriesStreak, observations.facebookStoriesStreak],
                requiredHits: requiredHits).subtracting(groupDetectedKinds)
            if !kinds.isEmpty {
                do {
                    let result = try IOSPauseCoordinator.requestRest(target: "apps",
                        expectedSelection: IOSPauseCoordinator.selection("apps", state: state),
                        expectedRevision: recorderBindings.revision, contentKinds: kinds)
                    switch result {
                    case .accepted:
                        groupShieldLatched = true
                        groupDetectedKinds.formUnion(kinds)
                        if let app = detectedApp(requiredHits: requiredHits) {
                            Insights.record(InsightsMetric.stopped(app))
                        }
                        RTLog.sampleHandler.notice("Content detected — shielding apps without an exception")
                    case .noBlockedApplications:
                        groupDetectedKinds.formUnion(kinds)
                    case .suppressedByPause:
                        groupShieldLatched = false
                        groupDetectedKinds.removeAll()
                        resetStreaks()
                    }
                } catch {
                    ManagedSettingsApplier.apply(surface: .apps, selection: GroupedApps.selection)
                    return
                }
            }
        }
        ManagedSettingsApplier.apply(surface: .apps, selection: groupShieldLatched ? GroupedApps.selection : nil)
    }

    /// The app whose streak triggered a grouped detection, for Insights only.
    private func detectedApp(requiredHits: Int) -> String? {
        let streaks: [(String, Int)] = [
            ("youtube", observations.youtubeShortsStreak),
            ("instagram", max(observations.instagramReelsStreak, observations.instagramStoriesStreak)),
            ("facebook", max(observations.facebookReelsStreak, observations.facebookStoriesStreak)),
            ("x", observations.xReelsStreak),
        ]
        return streaks.filter { $0.1 >= requiredHits }.max { $0.1 < $1.1 }?.0
    }

    private func registerDetection(_ target: String, state: SharedState) -> Bool {
        do {
            let accepted = try IOSPauseCoordinator.requestRest(target: target,
                expectedSelection: IOSPauseCoordinator.selection(target, state: state),
                expectedRevision: recorderBindings.revision) == .accepted
            if accepted { Insights.record(InsightsMetric.stopped(target)) }
            return accepted
        } catch {
            // Retain protection on storage failure, but retry the durable event
            // on subsequent frames instead of latching an unrecorded detection.
            if let surface = ManagedSettingsApplier.Surface(rawValue: target) { applyShield(surface: surface) }
            return false
        }
    }

    private func enforceYouTube(
        requiredHits: Int,
        sharedState: SharedState,
        now: Date
    ) {
        guard sharedState.realtimeYouTubeBlockingEnabled else {
            youtubeShieldLatched = false
            observations.reset(service: .youtube)
            ManagedSettingsApplier.clear(surface: .youtube)
            return
        }
        if !ignoresDetection("youtube") {
            if !youtubeShieldLatched && observations.youtubeShortsStreak >= requiredHits {
                guard registerDetection("youtube", state: sharedState) else { return }
                youtubeShieldLatched = true
                RTLog.sampleHandler.notice("YouTube Shorts detected — shielding youtube")
                SharedStore.setLastYouTubeShortsDetectionAt(now)
                publishDiagnostics(force: true)
                applyShield(surface: .youtube)
            }
        }
        if !youtubeShieldLatched {
            ManagedSettingsApplier.clear(surface: .youtube)
        }
    }

    private func enforceInstagram(
        reelsVerdict: Bool,
        storiesVerdict: Bool,
        requiredHits: Int,
        sharedState: SharedState,
        now: Date
    ) {
        guard sharedState.realtimeInstagramBlockingEnabled else {
            instagramShieldLatched = false
            observations.reset(service: .instagram)
            ManagedSettingsApplier.clear(surface: .instagram)
            return
        }
        let detectedReels = reelsVerdict && observations.instagramReelsStreak >= requiredHits
        let detectedStories = storiesVerdict && observations.instagramStoriesStreak >= requiredHits
        if !ignoresDetection("instagram") {
            if !instagramShieldLatched && (detectedReels || detectedStories) {
                guard registerDetection("instagram", state: sharedState) else { return }
                instagramShieldLatched = true
                let content = detectedStories ? "stories" : "reels"
                RTLog.sampleHandler.notice(
                    "Instagram \(content, privacy: .public) detected — shielding instagram"
                )
                if detectedStories {
                    SharedStore.setLastInstagramStoriesDetectionAt(now)
                } else {
                    SharedStore.setLastInstagramReelsDetectionAt(now)
                }
                publishDiagnostics(force: true)
                applyShield(surface: .instagram)
            }
        }
        if !instagramShieldLatched {
            ManagedSettingsApplier.clear(surface: .instagram)
        }
    }

    private func enforceFacebook(
        reelsVerdict: Bool,
        storiesVerdict: Bool,
        requiredHits: Int,
        sharedState: SharedState,
        now: Date
    ) {
        guard recordingBackend.supportsFacebook, sharedState.realtimeFacebookBlockingEnabled else {
            facebookShieldLatched = false
            observations.reset(service: .facebook)
            ManagedSettingsApplier.clear(surface: .facebook)
            return
        }
        guard metadata?.threshold(for: .facebookReels) != nil,
              metadata?.threshold(for: .facebookStories) != nil else {
            try? IOSPauseCoordinator.setInferenceFailure(true, state: sharedState, target: "facebook")
            facebookShieldLatched = true
            applyShield(surface: .facebook)
            return
        }
        let detectedReels = reelsVerdict && observations.facebookReelsStreak >= requiredHits
        let detectedStories = storiesVerdict && observations.facebookStoriesStreak >= requiredHits
        if !ignoresDetection("facebook") {
            if !facebookShieldLatched && (detectedReels || detectedStories) {
                guard registerDetection("facebook", state: sharedState) else { return }
                facebookShieldLatched = true
                let content = detectedStories ? "stories" : "reels"
                RTLog.sampleHandler.notice(
                    "Facebook \(content, privacy: .public) detected — shielding facebook"
                )
                if detectedStories {
                    SharedStore.setLastFacebookStoriesDetectionAt(now)
                } else {
                    SharedStore.setLastFacebookReelsDetectionAt(now)
                }
                publishDiagnostics(force: true)
                applyShield(surface: .facebook)
            }
        }
        if !facebookShieldLatched {
            ManagedSettingsApplier.clear(surface: .facebook)
        }
    }

    private func enforceX(verdict: Bool, requiredHits: Int, sharedState: SharedState, now: Date) {
        guard recordingBackend.supportsX, sharedState.realtimeXBlockingEnabled else {
            xShieldLatched = false
            observations.reset(service: .x)
            ManagedSettingsApplier.clear(surface: .x)
            return
        }
        guard let threshold = metadata?.threshold(for: .xReels) else {
            try? IOSPauseCoordinator.setInferenceFailure(true, state: sharedState, target: "x")
            xShieldLatched = true
            applyShield(surface: .x)
            return
        }
        if !ignoresDetection("x"), !xShieldLatched,
           verdict, observations.xReelsStreak >= requiredHits {
            guard registerDetection("x", state: sharedState) else { return }
            xShieldLatched = true
            SharedStore.setLastXReelsDetectionAt(now)
            publishDiagnostics(force: true)
            applyShield(surface: .x)
        }
        if !xShieldLatched { ManagedSettingsApplier.clear(surface: .x) }
    }

    private func loadClassifier() {
        // Release the previous backend before allocating another model bundle.
        classifier = nil
        metadata = nil
        do {
            let loaded = try SurfaceClassifierFactory.make(backend: recordingBackend)
            classifier = loaded
            metadata = loaded.metadata
            classifierStatus = "ready"
            classifierError = nil
            RTLog.sampleHandler.notice(
                "SurfaceDetector loaded — version=\(loaded.metadata.modelVersion, privacy: .public) availableMemoryMB=\(RealtimeShieldMemory.availableMB, privacy: .public)"
            )
        } catch {
            classifier = nil
            metadata = nil
            classifierStatus = "failed"
            classifierError = error.localizedDescription
            classifierRetry.failed(at: ProcessInfo.processInfo.systemUptime)
            awaitingPrediction = true
            RTLog.sampleHandler.error(
                "SurfaceDetector load failed — fail-closing enabled surfaces: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func failInference(_ message: String, sharedState: SharedState) {
        classifierStatus = "failed"
        classifierError = message
        classifierRetry.failed(at: ProcessInfo.processInfo.systemUptime)
        awaitingPrediction = true
        resetStreaks()
        publishDiagnostics(force: true)
        failCloseEnabledSurfaces(sharedState)
        RTLog.sampleHandler.error(
            "SurfaceDetector inference failed — fail-closing enabled surfaces: \(message, privacy: .public)"
        )
    }

    private func failCloseEnabledSurfaces(_ sharedState: SharedState) {
        try? IOSPauseCoordinator.setInferenceFailure(true, state: sharedState)
        if GroupedApps.isEnabled {
            groupShieldLatched = true
            ManagedSettingsApplier.apply(surface: .apps, selection: GroupedApps.selection)
            return
        }
        if sharedState.realtimeYouTubeBlockingEnabled {
            youtubeShieldLatched = true
            applyShield(surface: .youtube)
        }
        if sharedState.realtimeInstagramBlockingEnabled {
            instagramShieldLatched = true
            applyShield(surface: .instagram)
        }
        if sharedState.realtimeFacebookBlockingEnabled {
            facebookShieldLatched = true
            applyShield(surface: .facebook)
        }
        if sharedState.realtimeXBlockingEnabled {
            xShieldLatched = true
            applyShield(surface: .x)
        }
    }

    private func startRestWatchdog() {
        stopRestWatchdog()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "slowth.rest.watchdog", qos: .utility))
        timer.schedule(deadline: .now(), repeating: .milliseconds(250), leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.processingLock.lock()
            defer { self.processingLock.unlock() }
            guard self.restWatchdog != nil else { return }
            let ownsSession: Bool
            do {
                ownsSession = try self.recordingHealthSession.map {
                    try RecordingHealthStore.shared().respond(session: $0)
                } ?? false
            } catch {
                // Temporary lock/storage unavailability is not a revoked session.
                return
            }
            guard ownsSession else {
                self.stopRestWatchdog()
                self.admission.finish()
                self.finishBroadcastWithError(NSError(domain: "Slowth.RecordingHealth", code: 2,
                    userInfo: [NSLocalizedDescriptionKey: String(localized: "Recording was interrupted. Stop the old recording if it is still shown by iOS, then start recording again.", table: "ApplicationNavigation", bundle: ShieldLocalization.bundle(in: .main))]))
                return
            }
            if RecordingWatchMonitoring.isMissing {
                let now = RecordingLiveness.uptime()
                if now - self.lastWatchAttempt >= 60 { self.lastWatchAttempt = now; RecordingWatchMonitoring.start() }
            }
            self.consumeUnlockRequests(at: Date())
        }
        lastWatchAttempt = RecordingLiveness.uptime()
        restWatchdog = timer
        timer.resume()
    }

    private func stopRestWatchdog() {
        restWatchdog?.cancel()
        restWatchdog = nil
    }

    deinit { restWatchdog?.cancel() }

    private func ignoresDetection(_ requestedTarget: String) -> Bool {
        let target = GroupedApps.isEnabled ? "apps" : requestedTarget
        let context = BlockingContext(activePause: recorderBindings.pausedTarget == target,
            graceActive: detectionRestGrants[target].map { $0.graceRemaining(IOSPauseCoordinator.restClock()) > 0 } ?? false)
        return BlockingRules.decide(context, .observation).resetObservations
    }

    private func consumeUnlockRequests(at now: Date) {
        // One shared read at most ten times a second, rather than opening SQLite
        // per service on every video frame. Deadlines still use continuous time.
        let continuous = IOSPauseCoordinator.restClock().continuous
        if continuous - lastRestGrantRead >= 0.1 {
            let state = SharedStore.snapshot()
            let policy = try? IOSPauseCoordinator.recordingPolicy()
            let rulesChanged = policy.map { $0.groupRules != recordingGroupRules } ?? false
            if let policy { recordingGroupRules = policy.groupRules }
            let changed = recorderBindings.update(policy?.selections ?? [:], pausedTarget: policy?.pausedTarget,
                                                  revision: policy?.revision ?? -1)
            if !changed.isEmpty || rulesChanged {
                resetStreaks()
                if changed.contains("apps") { groupShieldLatched = false; groupDetectedKinds.removeAll() }
                if changed.contains("youtube") { youtubeShieldLatched = false }
                if changed.contains("instagram") { instagramShieldLatched = false }
                if changed.contains("facebook") { facebookShieldLatched = false }
                if changed.contains("x") { xShieldLatched = false }
            }
            if GroupedApps.isEnabled && (rulesChanged || changed.contains("apps")) {
                if !recordingGroupRules.hasEnabledContent { classifierStatus = "disabled" }
                try? publishClassifierAvailability(state)
            }
            detectionRestGrants = IOSPauseCoordinator.restGrants()
            lastRestGrantRead = continuous
        }
        if GroupedApps.isEnabled {
            if let grant = detectionRestGrants["apps"], lastGroupGrantID != grant.id {
                lastGroupGrantID = grant.id
                groupShieldLatched = false
                groupDetectedKinds.removeAll()
                resetStreaks()
                ManagedSettingsApplier.clear(surface: .apps)
            }
            return
        }
        if let grant = detectionRestGrants["youtube"],
           lastHandledYouTubeUnlockAt != grant.id {
            lastHandledYouTubeUnlockAt = grant.id
            youtubeShieldLatched = false
            observations.reset(service: .youtube)
            youtubeGraceUntil = now.addingTimeInterval(grant.graceRemaining(IOSPauseCoordinator.restClock()))
            ManagedSettingsApplier.clear(surface: .youtube)
            RTLog.sampleHandler.notice("YouTube shield released for navigation grace")
        }

        let sharedState = SharedStore.snapshot()
        if sharedState.realtimeInstagramBlockingEnabled,
           let grant = detectionRestGrants["instagram"],
           lastHandledInstagramUnlockAt != grant.id {
            lastHandledInstagramUnlockAt = grant.id
            instagramShieldLatched = false
            observations.reset(service: .instagram)
            instagramGraceUntil = now.addingTimeInterval(grant.graceRemaining(IOSPauseCoordinator.restClock()))
            ManagedSettingsApplier.clear(surface: .instagram)
            RTLog.sampleHandler.notice("Instagram shield released for navigation grace")
        }

        if sharedState.realtimeFacebookBlockingEnabled,
           let grant = detectionRestGrants["facebook"],
           lastHandledFacebookUnlockAt != grant.id {
            lastHandledFacebookUnlockAt = grant.id
            facebookShieldLatched = false
            observations.reset(service: .facebook)
            facebookGraceUntil = now.addingTimeInterval(grant.graceRemaining(IOSPauseCoordinator.restClock()))
            ManagedSettingsApplier.clear(surface: .facebook)
            RTLog.sampleHandler.notice("Facebook shield released for navigation grace")
        }
        if sharedState.realtimeXBlockingEnabled,
           let grant = detectionRestGrants["x"],
           lastHandledXUnlockAt != grant.id {
            lastHandledXUnlockAt = grant.id
            xShieldLatched = false
            observations.reset(service: .x)
            xGraceUntil = now.addingTimeInterval(grant.graceRemaining(IOSPauseCoordinator.restClock()))
            ManagedSettingsApplier.clear(surface: .x)
            RTLog.sampleHandler.notice("X shield released for navigation grace")
        }
    }

    private func p95(_ values: [Double]) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let index = min(Int(ceil(Double(sorted.count) * 0.95)) - 1, sorted.count - 1)
        return sorted[max(index, 0)]
    }

    private func publishDiagnostics(force: Bool) {
        let now = Date()
        guard force || now.timeIntervalSince(lastDiagnosticsWrite) >= 2 else { return }
        lastDiagnosticsWrite = now
        let currentFootprint = RealtimeShieldMemory.currentFootprintMB
        if let currentFootprint {
            peakFootprintMB = max(peakFootprintMB, currentFootprint)
        }
        let appProbabilities = lastPrediction.map { prediction in
            Dictionary(
                uniqueKeysWithValues: SurfaceApp.allCases.map { app in
                    (app.rawValue, prediction.appProbabilities[app] ?? 0)
                }
            )
        }
        let contentProbabilities: [String: Double]? = lastPrediction.flatMap { prediction in
            switch prediction.topApp {
            case .youtube:
                return Dictionary(
                    uniqueKeysWithValues: YouTubeContent.allCases.map { content in
                        (content.rawValue, prediction.youtubeContentProbabilities[content] ?? 0)
                    }
                )
            case .instagram:
                return Dictionary(
                    uniqueKeysWithValues: InstagramContent.allCases.map { content in
                        (content.rawValue, prediction.instagramContentProbabilities[content] ?? 0)
                    }
                )
            case .facebook:
                return Dictionary(uniqueKeysWithValues: FacebookContent.allCases.map { ($0.rawValue, prediction.facebookContentProbabilities[$0] ?? 0) })
            case .x:
                return Dictionary(uniqueKeysWithValues: XContent.allCases.map { ($0.rawValue, prediction.xContentProbabilities[$0] ?? 0) })
            case .other:
                return ["normal": 1]
            case nil:
                return nil
            }
        }
        let jointProbabilities = lastPrediction.map { prediction in
            Dictionary(
                uniqueKeysWithValues: SurfaceClass.allCases.map { surface in
                    (surface.rawValue, prediction.probability(for: surface))
                }
            )
        }
        let diagnostics = RealtimeShieldDiagnostics(
            modelStatus: classifierStatus,
            modelVersion: metadata?.modelVersion,
            receivedVideoFrames: receivedVideoFrames,
            inferenceCount: inferenceCount,
            lastApp: lastPrediction?.topApp?.rawValue,
            lastContent: lastPrediction?.topContent,
            appProbabilities: appProbabilities,
            contentProbabilities: contentProbabilities,
            jointProbabilities: jointProbabilities,
            confidenceThresholds: metadata?.confidenceThresholds,
            requiredConsecutiveHits: metadata?.requiredConsecutiveHits,
            lastInferenceDurationMS: lastInferenceDurationMS,
            inferenceP95MS: p95(inferenceDurationsMS),
            youtubeShortsStreak: observations.youtubeShortsStreak,
            instagramReelsStreak: observations.instagramReelsStreak,
            instagramStoriesStreak: observations.instagramStoriesStreak,
            youtubeCandidateEvents: observations.youtubeCandidateEvents,
            instagramCandidateEvents: observations.instagramCandidateEvents,
            instagramStoriesCandidateEvents: observations.instagramStoriesCandidateEvents,
            youtubeShieldLatched: youtubeShieldLatched,
            instagramShieldLatched: instagramShieldLatched,
            youtubeGraceRemainingSeconds: youtubeGraceUntil.map { max($0.timeIntervalSince(now), 0) },
            instagramGraceRemainingSeconds: instagramGraceUntil.map { max($0.timeIntervalSince(now), 0) },
            lastClassifierError: classifierError,
            availableMemoryMB: RealtimeShieldMemory.availableMB,
            currentFootprintMB: currentFootprint,
            peakFootprintMB: peakFootprintMB > 0 ? peakFootprintMB : nil,
            updatedAt: now,
            facebookReelsStreak: observations.facebookReelsStreak,
            xReelsStreak: observations.xReelsStreak,
            facebookStoriesStreak: observations.facebookStoriesStreak,
            facebookCandidateEvents: observations.facebookCandidateEvents,
            xCandidateEvents: observations.xCandidateEvents,
            facebookStoriesCandidateEvents: observations.facebookStoriesCandidateEvents,
            facebookShieldLatched: facebookShieldLatched,
            xShieldLatched: xShieldLatched,
            facebookGraceRemainingSeconds: facebookGraceUntil.map { max($0.timeIntervalSince(now), 0) },
            xGraceRemainingSeconds: xGraceUntil.map { max($0.timeIntervalSince(now), 0) }
        )
        SharedStore.setRealtimeShieldDiagnostics(diagnostics)

        if force || now.timeIntervalSince(lastTelemetryLog) >= 10 {
            lastTelemetryLog = now
            if let timings = lastPrediction?.timings {
                let specialistMS = timings.specialistMS.map { String($0) } ?? "not_run"
                RTLog.sampleHandler.notice("cascade timings resizeMS=\(timings.resizeMS) routerMS=\(timings.routerMS) specialist=\(timings.specialist, privacy: .public) specialistMS=\(specialistMS, privacy: .public) totalMS=\(timings.totalMS)")
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let data = try? encoder.encode(diagnostics),
               let json = String(data: data, encoding: .utf8) {
                RTLog.sampleHandler.notice("metrics \(json, privacy: .public)")
            }
        }
    }

    private func reshieldEnabledSurfaces() {
        let sharedState = SharedStore.snapshot()
        if GroupedApps.isEnabled {
            ManagedSettingsApplier.apply(surface: .apps, selection: sharedState.realtimeShieldEnabled ? GroupedApps.selection : nil)
            return
        }
        if sharedState.realtimeShieldEnabled
            && sharedState.realtimeYouTubeBlockingEnabled
            && !sharedState.youtubeShieldRestoreDeferred {
            applyShield(surface: .youtube)
        } else {
            ManagedSettingsApplier.clear(surface: .youtube)
        }
        if sharedState.realtimeInstagramBlockingEnabled {
            applyShield(surface: .instagram)
        } else {
            ManagedSettingsApplier.clear(surface: .instagram)
        }
        if sharedState.realtimeFacebookBlockingEnabled {
            applyShield(surface: .facebook)
        } else {
            ManagedSettingsApplier.clear(surface: .facebook)
        }
        if sharedState.realtimeXBlockingEnabled {
            applyShield(surface: .x)
        } else {
            ManagedSettingsApplier.clear(surface: .x)
        }
    }

    private func applyShield(surface: ManagedSettingsApplier.Surface) {
        if GroupedApps.isEnabled && surface == .apps {
            ManagedSettingsApplier.apply(surface: .apps, selection: GroupedApps.selection)
            return
        }
        #if canImport(FamilyControls)
        let sharedState = SharedStore.snapshot()
        guard sharedState.realtimeShieldEnabled else {
            ManagedSettingsApplier.clear(surface: surface)
            return
        }
        if surface == .youtube && !sharedState.realtimeYouTubeBlockingEnabled {
            ManagedSettingsApplier.clear(surface: .youtube)
            return
        }
        if surface == .instagram && !sharedState.realtimeInstagramBlockingEnabled {
            ManagedSettingsApplier.clear(surface: .instagram)
            return
        }
        if surface == .facebook && (!recordingBackend.supportsFacebook || !sharedState.realtimeFacebookBlockingEnabled) {
            ManagedSettingsApplier.clear(surface: .facebook)
            return
        }

        if surface == .x && (!recordingBackend.supportsX || !sharedState.realtimeXBlockingEnabled) {
            ManagedSettingsApplier.clear(surface: .x)
            return
        }
        let data = surface == .youtube
            ? SharedStore.youtubeSelectionData()
            : surface == .x ? SharedStore.xSelectionData()
            : surface == .facebook ? SharedStore.facebookSelectionData()
            : SharedStore.instagramSelectionData()
        guard let data,
              let selection = try? JSONDecoder().decode(
                  FamilyActivitySelection.self,
                  from: data
              ) else {
            RTLog.sampleHandler.error(
                "applyShield(\(surface.rawValue, privacy: .public)): no decodable selection stored"
            )
            return
        }
        ManagedSettingsApplier.apply(surface: surface, selection: selection)
        #endif
    }
}
