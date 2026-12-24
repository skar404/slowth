// Compiles the production coordinator on macOS with only OS boundaries replaced.
import Foundation
import os

enum CoordinatorTestEnvironment {
    static var now = IOSPauseClock(wall: 1_792_000_000, continuous: 1000, boot: "test")
    static var databaseURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static var inExtension = false
    static var foreground = false
    static var generation: String?
}
// Replace process identity at the OS boundary so production Broadcast detection runs.
enum Bundle {
    struct Identity { var bundleIdentifier: String? }
    static var main = Identity(bundleIdentifier: "test.Slowth")
}
typealias ApplicationToken = String
struct FamilyActivitySelection: Codable {
    var applicationTokens: Set<String> = []
    var categoryTokens: Set<String> = []
    var webDomainTokens: Set<String> = []
}
enum AuthorizationStatus { case approved, approvedWithDataAccess, denied }
final class AuthorizationCenter {
    static let shared = AuthorizationCenter()
    var authorizationStatus = AuthorizationStatus.approved
}
enum IOSProtectionAuthorization {
    static func approved(_ status: AuthorizationStatus) -> Bool {
        status == .approved || status == .approvedWithDataAccess
    }
}
final class ManagedSettingsStore {
    struct Name: Hashable { let rawValue: String; init(_ value: String) { rawValue = value }
}
    enum Categories { case specific(Set<String>) }
    final class Shield {
        var applications: Set<String>? {
            didSet { precondition((applications?.count ?? 0) <= 50, "Exceeded the system Shield limit") }
        }
        var applicationCategories: Categories?
    }
    static var stores: [Name: Shield] = [:]
    let shield: Shield
    init(named name: Name) {
        if let existing = Self.stores[name] { shield = existing }
        else { shield = Shield(); Self.stores[name] = shield }
    }
}
struct DeviceActivityName { let rawValue: String; init(_ value: String) { rawValue = value } }
struct DeviceActivitySchedule { let intervalStart: DateComponents; let intervalEnd: DateComponents; let repeats: Bool }
struct DeviceActivityCenter {
    // Like iOS, an ended one-shot schedule stays registered until stopped.
    static var schedules: [String: DeviceActivitySchedule] = [:]
    static var monitored: Set<String> { Set(schedules.keys) }
    var activities: [DeviceActivityName] { Self.schedules.keys.map(DeviceActivityName.init) }
    func schedule(for activity: DeviceActivityName) -> DeviceActivitySchedule? { Self.schedules[activity.rawValue] }
    func startMonitoring(_ name: DeviceActivityName, during: DeviceActivitySchedule) throws {
        guard Self.schedules[name.rawValue] != nil || Self.schedules.count < 20 else { throw IOSPauseError.unavailable }
        Self.schedules[name.rawValue] = during
    }
    func stopMonitoring(_ names: [DeviceActivityName]) {
        // Like iOS: an empty list stops every activity.
        if names.isEmpty { Self.schedules.removeAll() }
        for name in names { Self.schedules.removeValue(forKey: name.rawValue) }
    }
}
struct SiteFlags { var dictionary = ["shorts": true] }
struct SharedState {
    static let supportedSites = WebAppService.allCases.map(\.id)
    var isStrictModeActive = false
    var broadcastActive = true
    var realtimeShieldEnabled = true
    var realtimeYouTubeBlockingEnabled = true
    var realtimeInstagramBlockingEnabled = true
    var realtimeInstagramReelsBlockingEnabled = true
    var realtimeInstagramStoriesBlockingEnabled = true
    var realtimeFacebookBlockingEnabled = false
    var realtimeFacebookReelsBlockingEnabled = true
    var realtimeFacebookStoriesBlockingEnabled = false
    var realtimeXBlockingEnabled = false
    var softYouTubeBlockingEnabled = false
    var youtubeShieldRestoreDeferred = false
    var youtubeSelectionData: Data?
    var instagramSelectionData: Data?
    var facebookSelectionData: Data?
    var xSelectionData: Data?
    var toggles = ["youtube": SiteFlags()]
}
enum SharedStore {
    static var state = SharedState()
    static var pausesAllowedInStrictMode = true
    static func snapshot() -> SharedState { state }
    static func isSlowthAppForeground() -> Bool { CoordinatorTestEnvironment.foreground }
    static func setSlowthAppForeground(_ value: Bool) { CoordinatorTestEnvironment.foreground = value }
    static func softYouTubeMonitorGeneration() -> String? { CoordinatorTestEnvironment.generation }
    static func setYouTubeShieldRestoreDeferred(_ value: Bool) { state.youtubeShieldRestoreDeferred = value }
    static func syncRealtimeShieldAuthorization(_ status: AuthorizationStatus) {
        state.realtimeShieldEnabled = IOSProtectionAuthorization.approved(status)
    }
}
enum AppGroup {
    static let identifier = "slowth.coordinator.tests." + UUID().uuidString
    static let defaults = UserDefaults(suiteName: identifier)!
}
enum PauseOnlyApps {
    static let targets = ["tiktok", "snapchat"]
    static var selections: [String: Data] = [:]
    static func contains(_ target: String) -> Bool { targets.contains(target) }
    static func data(_ target: String) -> Data? { selections[target] }
    static func selection(_ target: String) -> FamilyActivitySelection? {
        data(target).flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
    }
}
enum GroupedApps {
    static var usesAppSettings = false
    static var softTokens = Set<String>()
    static var wholeTokens = Set<String>()
    static var softSession: GroupedSoftSession<String>?
    static func migrateSettings() throws {}

    static var rules = GroupedContentRules()
    static var contentRules: GroupedContentRules { rules }
    static var exceptions: [GroupedContentException<String>] = []
    static func blockedSelection(for kinds: Set<GroupedContentRules.Kind>) -> FamilyActivitySelection? {
        guard var selected = selection else { return nil }
        selected.applicationTokens = rules.blockedTokens(from: selected.applicationTokens, kinds: kinds, exceptions: exceptions)
        return selected.applicationTokens.isEmpty && selected.categoryTokens.isEmpty ? nil : selected
    }
    static var isEnabled = false
    static var data: Data?
    static var selection: FamilyActivitySelection? {
        data.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
    }
    static var softSelection: FamilyActivitySelection? {
        guard SharedStore.state.softYouTubeBlockingEnabled else { return nil }
        return SharedStore.state.youtubeSelectionData.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
    }
}
enum DeviceActivityEvent { struct Name { let rawValue: String; init(_ value: String) { rawValue = value } } }
enum RTLog { static let activityMonitor = Logger(subsystem: "slowth.tests", category: "monitor") }
enum RecordingWatchMonitoring {
    static var armed = false
    static func owns(_ activity: DeviceActivityName) -> Bool { activity.rawValue.hasPrefix("recordingWatch.") }
    static func start(replacing fired: DeviceActivityName? = nil) { armed = true }
    static func stop() { armed = false }
    static func stop(_ activity: DeviceActivityName) { armed = false }
}
struct RecordingHealthStore {
    enum Liveness { case alive, stopped, dead }
    static var liveness: Liveness? = .alive
    static func shared() throws -> Self { .init() }
    func declareDeadIfSilent() throws -> Liveness {
        guard let value = Self.liveness else { throw IOSPauseError.storage }
        if value == .dead { SharedStore.state.broadcastActive = false }
        return value
    }
}
enum GroupedSoftActivityMonitoring {
    static var fails = false
    static var armed: String?
    static func start(_ session: GroupedSoftSession<String>) -> Bool {
        armed = fails ? nil : session.generation
        shieldAtStart = ManagedSettingsStore(named: .init("RealtimeShield.group")).shield.applications
        return !fails
    }
    static var shieldAtStart: Set<String>?
    static func isArmed(_ generation: String) -> Bool { armed == generation }
    static func stop(except current: () -> Set<String>) { if let armed, !current().contains(armed) { stop() } }
    // Same as production, which this macOS build can't compile.
    static func stop(generation: String? = nil) {
        armed = nil
        let center = DeviceActivityCenter()
        center.stopOnly(center.activities.filter { $0.rawValue.hasPrefix("groupedSoft.v2.") })
    }
    static func generation(_ activity: DeviceActivityName) -> String? {
        activity.rawValue.hasPrefix("groupedSoft.v2.") ? String(activity.rawValue.dropFirst("groupedSoft.v2.".count)) : nil
    }
}
enum SoftYouTubeActivityMonitoring {
    static var fails = false
    static func start() -> Bool {
        if fails { return false }
        CoordinatorTestEnvironment.generation = UUID().uuidString
        return true
    }
    static func stop() { CoordinatorTestEnvironment.generation = nil }
    static func generation(for activity: DeviceActivityName, event: DeviceActivityEvent.Name) -> String? {
        activity.rawValue == event.rawValue ? activity.rawValue : nil
    }
    static func stop(activity: DeviceActivityName, generation: String) {
        if CoordinatorTestEnvironment.generation == generation { CoordinatorTestEnvironment.generation = nil }
    }
}
enum ManagedSettingsApplier {
    enum Surface: String { case apps, youtube, instagram, facebook, x, tiktok, snapchat }
    static func apply(surface: Surface, selection: FamilyActivitySelection?) {
        _ = IOSPauseCoordinator.intercept(target: surface.rawValue, requested: selection)
    }
    static func clear(surface: Surface) { apply(surface: surface, selection: nil) }
}
actor IOSPauseLiveActivity {
    static let shared = IOSPauseLiveActivity()
    func synchronize() {}
}
enum DebugMode { static var isEnabled = true }

@main enum CoordinatorChecks {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root); AppGroup.defaults.removePersistentDomain(forName: AppGroup.identifier) }
        func selected(_ token: String) throws -> Data { try JSONEncoder().encode(FamilyActivitySelection(applicationTokens: [token])) }
        let youtube = try selected("youtube-original"), instagram = try selected("instagram-original")
        func reset() {
            GroupedApps.usesAppSettings = false
            GroupedApps.softTokens = []
            GroupedApps.wholeTokens = []
            GroupedApps.softSession = nil
            GroupedSoftActivityMonitoring.fails = false
            GroupedApps.rules = GroupedContentRules()
            GroupedApps.exceptions = []
            GroupedApps.isEnabled = false
            GroupedApps.data = nil
            CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent(UUID().uuidString)
            CoordinatorTestEnvironment.now = .init(wall: 1_792_000_000, continuous: 1000, boot: "test")
            CoordinatorTestEnvironment.inExtension = false
            Bundle.main.bundleIdentifier = "test.Slowth"
            CoordinatorTestEnvironment.foreground = false
            CoordinatorTestEnvironment.generation = nil
            SoftYouTubeActivityMonitoring.fails = false
            SharedStore.state = SharedState(youtubeSelectionData: youtube, instagramSelectionData: instagram)
            AuthorizationCenter.shared.authorizationStatus = .approved
            ManagedSettingsStore.stores = [:]
            PauseOnlyApps.selections = [:]
            AppGroup.defaults.removePersistentDomain(forName: AppGroup.identifier)
        }
        let firstRestSeconds = Double(IOSPauseLedger.restSecondSteps[0])
        let legacyRestCap = IOSDetectionRest.duration
        func advance(_ seconds: Double) {
            CoordinatorTestEnvironment.now.wall += seconds
            CoordinatorTestEnvironment.now.continuous += seconds
        }
        func shield(_ target: String = "youtube") -> Set<String>? {
            ManagedSettingsStore(named: .init("RealtimeShield." + target)).shield.applications
        }
        func check(_ condition: @autoclosure () throws -> Bool) throws { let result = try condition(); assert(result) }
        func expectFailure(_ action: () throws -> Void) {
            do { try action(); fatalError("Expected rejection") } catch {}
        }
        for service in WebAppService.allCases {
            reset()
            SharedStore.state.toggles[service.id] = SiteFlags()
            try IOSPauseCoordinator.prepareSafari(target: service.id, id: "safari")
            try IOSPauseCoordinator.acknowledgeSafari("safari")
            try check(IOSPauseCoordinator.presentationSnapshot().lease?.target == service.id)
            try check(IOSPauseCoordinator.presentationSnapshot().lease?.phase == "active")
        }
        #if DEBUG
        reset()
        try IOSPauseCoordinator.requestRest(target: "youtube")
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: .init(applicationTokens: ["youtube-original"]))
        try IOSPauseCoordinator.startApplication(target: "instagram", id: "debug-reset-pause")
        try BlockingStorage.database().transaction { ledger in
            ledger.detectionRestProgress = [
                "youtube": .init(day: "2026-10-27", count: 7),
                "instagram": .init(day: "2026-10-27", count: 5)]
            ledger.detectionRestZone = "UTC"
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let beforeReset = try IOSPauseCoordinator.presentationSnapshot()
        let beforeShields = ManagedSettingsStore.stores.mapValues { $0.applications }
        DebugMode.isEnabled = false
        expectFailure { try IOSPauseCoordinator.resetRestProgressForDebug() }
        try check(encoder.encode(IOSPauseCoordinator.presentationSnapshot()) == encoder.encode(beforeReset))
        DebugMode.isEnabled = true
        try IOSPauseCoordinator.resetRestProgressForDebug()
        let afterReset = try IOSPauseCoordinator.presentationSnapshot()
        var expectedReset = beforeReset
        expectedReset.detectionRestProgress = nil
        expectedReset.detectionRestZone = nil
        try check(encoder.encode(afterReset) == encoder.encode(expectedReset))
        assert(ManagedSettingsStore.stores.mapValues { $0.applications } == beforeShields)
        var nextRest = afterReset
        nextRest.invalidateBinding("youtube")
        nextRest.requestDetectionRest(target: "youtube", selection: youtube,
            now: CoordinatorTestEnvironment.now, fromShieldAction: false, currentZone: "UTC")
        assert(nextRest.detectionRests?["youtube"]?.effectiveDuration == firstRestSeconds)
        print("PASS: Debug reset clears only progression; release gates, shields, pause, quota and rest clocks unchanged")
        #endif

        reset()
        try IOSPauseCoordinator.beginRecordingGrace()
        advance(6)
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "pause-1")
        let disposition = try IOSPauseCoordinator.requestRest(target: "youtube", expectedSelection: youtube)
        assert(disposition == .suppressedByPause && shield() == nil)
        try IOSPauseCoordinator.finish(id: "pause-1")
        try check(try IOSPauseCoordinator.returnToApplicationAfterRest(target: "youtube") == false)
        try IOSPauseCoordinator.requestRest(target: "youtube", prioritize: true)
        let rests = try IOSPauseCoordinator.openRests()
        assert(rests.count == 1 && rests[0].released == nil && rests[0].remaining(CoordinatorTestEnvironment.now) == firstRestSeconds)
        let notificationBefore = try Data(contentsOf: CoordinatorTestEnvironment.databaseURL)
        for _ in 0..<3 { try check(try IOSPauseCoordinator.hasRestForNotification(target: "youtube")) }
        try check(try !IOSPauseCoordinator.hasRestForNotification(target: "unknown"))
        try check(try Data(contentsOf: CoordinatorTestEnvironment.databaseURL) == notificationBefore)
        advance(firstRestSeconds)
        try check(try !IOSPauseCoordinator.hasRestForNotification(target: "youtube"))
        try check(try Data(contentsOf: CoordinatorTestEnvironment.databaseURL) == notificationBefore)
        try IOSPauseCoordinator.advanceRests()
        assert(shield() == nil)
        let released = try IOSPauseCoordinator.presentationSnapshot().detectionRests!["youtube"]!.released!
        advance(1)
        try IOSPauseCoordinator.advanceRests()
        try check(try IOSPauseCoordinator.presentationSnapshot().detectionRests!["youtube"]!.released!.continuous == released.continuous)
        print("PASS: pause suppression, stale cycle recovery, fixed rest deadline")

        // The Shield write starts the durable clock, before any host opening.
        reset()
        try IOSPauseCoordinator.requestRest(target: "youtube")
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: .init(applicationTokens: ["youtube-original"]))
        let cycle = try IOSPauseCoordinator.presentationSnapshot().detectionRests!["youtube"]!
        assert(cycle.started?.continuous == 1000 && shield() == ["youtube-original"])
        try check(try IOSPauseCoordinator.openRests()[0].remaining(CoordinatorTestEnvironment.now) == firstRestSeconds)
        advance(firstRestSeconds / 2)
        try check(try IOSPauseCoordinator.openRests()[0].remaining(CoordinatorTestEnvironment.now) > firstRestSeconds / 2 - 0.01)
        try IOSPauseCoordinator.requestRest(target: "youtube")
        try IOSPauseCoordinator.requestRest(target: "youtube", prioritize: true)
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: .init(applicationTokens: ["youtube-original"]))
        let repeated = try IOSPauseCoordinator.openRests()[0]
        assert(repeated.id == cycle.id && repeated.started?.continuous == 1000)
        advance(firstRestSeconds / 2)
        try IOSPauseCoordinator.advanceRests()
        assert(shield() == nil)
        try check(try IOSPauseCoordinator.openRests().isEmpty)
        assert(IOSPauseCoordinator.restGrants()["youtube"]?.graceRemaining(CoordinatorTestEnvironment.now) == 3)
        print("PASS: Shield starts progressive rest; opening, detection and repeated writes preserve deadline")

        for stopped in [false, true] {
            reset()
            try IOSPauseCoordinator.requestRest(target: "youtube")
            _ = IOSPauseCoordinator.intercept(target: "youtube", requested: .init(applicationTokens: ["youtube-original"]))
            // No host calls: the watchdog reloads persisted state after background/lock.
            advance(5)
            if stopped { SharedStore.state.broadcastActive = false }
            try IOSPauseCoordinator.advanceRests()
            assert((shield() != nil) == stopped)
            try check(try IOSPauseCoordinator.openRests().isEmpty)
        }
        reset()
        try IOSPauseCoordinator.requestRest(target: "youtube")
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: .init(applicationTokens: ["youtube-original"]))
        try IOSPauseCoordinator.setInferenceFailure(true, state: SharedStore.state, target: "youtube")
        advance(5)
        try IOSPauseCoordinator.advanceRests()
        assert(shield() == ["youtube-original"] && IOSPauseCoordinator.restGrants()["youtube"] == nil)
        try check(try IOSPauseCoordinator.openRests().isEmpty)
        print("PASS: no-host watchdog completion; stopped recording and faults retain protection")

        // Old records start on Shield application or host opening, never on a read.
        for useShield in [false, true] {
            reset()
            try BlockingStorage.database().transaction { ledger in
                ledger.detectionRests = ["youtube": IOSDetectionRest(target: "youtube", selection: youtube)]
            }
            try check(try IOSPauseCoordinator.hasRestForNotification(target: "youtube"))
            try IOSPauseCoordinator.advanceRests()
            try check(try IOSPauseCoordinator.presentationSnapshot().detectionRests!["youtube"]!.started == nil)
            if useShield {
                _ = IOSPauseCoordinator.intercept(target: "youtube", requested: .init(applicationTokens: ["youtube-original"]))
            } else { _ = try IOSPauseCoordinator.openRests() }
            advance(legacyRestCap - 2)
            try check(try IOSPauseCoordinator.openRests()[0].remaining(CoordinatorTestEnvironment.now) == 2)
            CoordinatorTestEnvironment.now = .init(wall: 1_792_000_100, continuous: 10, boot: "reboot")
            try IOSPauseCoordinator.advanceRests()
            try check(try IOSPauseCoordinator.presentationSnapshot().detectionRests!["youtube"]!.started?.continuous == 10)
            advance(legacyRestCap - 2)
            try check(try IOSPauseCoordinator.openRests()[0].remaining(CoordinatorTestEnvironment.now) == 2)
            advance(2)
            try IOSPauseCoordinator.advanceRests()
            try check(try IOSPauseCoordinator.openRests().isEmpty)
        }
        print("PASS: legacy start fallback and 5-second cap after reboot without host")

        // QA fault injection: vary independent runtime gates after a real Shield start.
        for bits in 0..<128 {
            func flag(_ bit: Int) -> Bool { bits & (1 << bit) != 0 }
            reset()
            try IOSPauseCoordinator.requestRest(target: "youtube")
            _ = IOSPauseCoordinator.intercept(target: "youtube", requested: .init(applicationTokens: ["youtube-original"]))
            if flag(5) { try IOSPauseCoordinator.startApplication(target: "youtube", id: "matrix-pause") }
            if flag(3) { try IOSPauseCoordinator.setInferenceFailure(true, state: SharedStore.state, target: "youtube") }
            SharedStore.state.broadcastActive = flag(0)
            AuthorizationCenter.shared.authorizationStatus = flag(1) ? .approved : .denied
            CoordinatorTestEnvironment.inExtension = flag(2)
            if flag(4) { SharedStore.state.youtubeSelectionData = try selected("matrix-replacement") }
            SharedStore.state.realtimeYouTubeBlockingEnabled = !flag(6)
            advance(5)
            try IOSPauseCoordinator.advanceRests()
            let result = try IOSPauseCoordinator.presentationSnapshot().detectionRests!["youtube"]!
            let shouldRelease = flag(0) && (flag(1) || flag(2)) && !flag(3) && !flag(4) && !flag(5) && !flag(6)
            precondition(result.completed == true, "Unfinished matrix case \(bits)")
            precondition((result.released != nil) == shouldRelease, "Release gate matrix case \(bits)")
            if shouldRelease { precondition(shield() == nil, "Shield not cleared in case \(bits)") }
            else if flag(3) && !flag(4) && !flag(5) && !flag(6) {
                precondition(shield() == ["youtube-original"], "Fault bypass in case \(bits)")
            }
        }
        print("PASS: 128 runtime gate combinations (recording/auth/extension/fault/binding/pause/enabled)")

        reset()
        try IOSPauseCoordinator.requestRest(target: "youtube")
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: .init(applicationTokens: ["youtube-original"]))
        advance(firstRestSeconds * 0.4)
        try IOSPauseCoordinator.requestRest(target: "instagram")
        _ = IOSPauseCoordinator.intercept(target: "instagram", requested: .init(applicationTokens: ["instagram-original"]))
        advance(firstRestSeconds * 0.6 - 0.001)
        try IOSPauseCoordinator.advanceRests()
        assert(shield() != nil && shield("instagram") != nil)
        advance(0.002)
        try IOSPauseCoordinator.advanceRests()
        assert(shield() == nil && shield("instagram") != nil)
        let firstGrant = try IOSPauseCoordinator.presentationSnapshot().detectionRests!["youtube"]!
        advance(2.999)
        try IOSPauseCoordinator.advanceRests()
        assert(firstGrant.graceRemaining(CoordinatorTestEnvironment.now) > 0)
        advance(0.002)
        assert(firstGrant.graceRemaining(CoordinatorTestEnvironment.now) == 0)
        try IOSPauseCoordinator.requestRest(target: "youtube")
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: .init(applicationTokens: ["youtube-original"]))
        let nextCycle = try IOSPauseCoordinator.presentationSnapshot().detectionRests!["youtube"]!
        assert(nextCycle.id != firstGrant.id && nextCycle.remaining(CoordinatorTestEnvironment.now) == Double(IOSPauseLedger.restSecondSteps[1]))
        advance(Double(IOSPauseLedger.restSecondSteps[1]) / 2)
        try IOSPauseCoordinator.advanceRests()
        assert(shield() != nil && shield("instagram") == nil)
        print("PASS: rest/3s grace boundary checks, independent services and next detection cycle")

        // A fault wins over startup grace, released rests, direct clears and restore.
        reset()
        try IOSPauseCoordinator.beginRecordingGrace()
        try IOSPauseCoordinator.setInferenceFailure(true, state: SharedStore.state, target: "youtube")
        assert(IOSPauseCoordinator.restGrants()["instagram"] != nil)
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: nil)
        assert(shield() == ["youtube-original"])
        assert(IOSPauseCoordinator.restGrants()["youtube"] == nil)
        try check(try IOSPauseCoordinator.returnToApplicationAfterRest(target: "youtube") == false)
        expectFailure { try IOSPauseCoordinator.requestRest(target: "youtube", prioritize: true) }
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "fault-pause")
        assert(shield() == nil)
        try IOSPauseCoordinator.finish(id: "fault-pause")
        assert(shield() == ["youtube-original"])
        try IOSPauseCoordinator.setInferenceFailure(false, state: SharedStore.state)
        assert(!IOSPauseCoordinator.inferenceUnavailable("youtube"))
        print("PASS: classifier fault cannot be cleared by stale grants; explicit pause still works")

        reset()
        try IOSPauseCoordinator.requestRest(target: "youtube")
        _ = try IOSPauseCoordinator.openRests()
        advance(0.2)
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "rest-pause")
        advance(0.2)
        try check(try IOSPauseCoordinator.openRests().isEmpty)
        try IOSPauseCoordinator.finish(id: "rest-pause")
        try check(try IOSPauseCoordinator.openRests()[0].remaining(CoordinatorTestEnvironment.now) > firstRestSeconds - 0.41)
        print("PASS: existing rest survives an ordinary pause")

        // Pauses that simply run out are finished by reconciliation without
        // stopping their monitor. They must not exhaust the 20-activity budget
        // that new pauses and soft blocking monitors need.
        reset()
        DeviceActivityCenter.schedules = [:]
        SharedStore.state.broadcastActive = false
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "expires")
        advance(3600)
        _ = try IOSPauseCoordinator.snapshot()
        assert(DeviceActivityCenter.monitored == ["slowth.pause.expires", "slowth.pause.expires.backup"], "Reconciliation leaves the ended registration")
        for index in 0..<18 {
            let end = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(secondsFromGMT: 0),
                                     year: 2026, month: 10, day: 1, hour: 0, minute: 0, second: index)
            try DeviceActivityCenter().startMonitoring(.init("slowth.pause.leaked-\(index)"),
                during: .init(intervalStart: end, intervalEnd: end, repeats: false))
        }
        let soft = DeviceActivitySchedule(intervalStart: DateComponents(hour: 0), intervalEnd: DateComponents(hour: 23), repeats: true)
        expectFailure { try DeviceActivityCenter().startMonitoring(.init("groupedSoft.v2.full"), during: soft) }
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "after-leak")
        assert(DeviceActivityCenter.monitored == ["slowth.pause.after-leak", "slowth.pause.after-leak.backup"], "Only ended pause registrations are released")
        BlockingPauseMonitor.stopEnded(now: Date(timeIntervalSince1970: CoordinatorTestEnvironment.now.wall))
        assert(DeviceActivityCenter.monitored == ["slowth.pause.after-leak", "slowth.pause.after-leak.backup"], "A running pause keeps its monitor")
        try DeviceActivityCenter().startMonitoring(.init("groupedSoft.v2.free"), during: soft)
        try IOSPauseCoordinator.finish(id: "after-leak")
        DeviceActivityCenter.schedules = [:]
        print("PASS: ended pause monitors are released before the activity budget runs out")

        reset()
        try IOSPauseCoordinator.beginRecordingGrace()
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "replace")
        let replacement = try selected("replacement")
        SharedStore.state.youtubeSelectionData = replacement
        try IOSPauseCoordinator.selectionDidChange(target: "youtube", previousSelection: youtube)
        assert(shield() == ["replacement"])
        let after = try IOSPauseCoordinator.presentationSnapshot()
        assert(after.lease == nil && after.detectionRests?["youtube"] == nil)
        assert(!DeviceActivityCenter.monitored.contains("slowth.pause.replace"))
        expectFailure { try IOSPauseCoordinator.requestRest(target: "youtube", expectedSelection: youtube) }
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: nil)
        assert(shield() == nil)
        SharedStore.state.instagramSelectionData = replacement
        assert(IOSPauseCoordinator.hasSelectionConflict("youtube", state: SharedStore.state))
        assert(!IOSPauseCoordinator.canStartApplicationPause(target: "youtube"))
        print("PASS: replacement retires old token/lease/rest; conflicting tokens cannot pause")

        reset()
        AuthorizationCenter.shared.authorizationStatus = .approvedWithDataAccess
        assert(IOSPauseCoordinator.canStartApplicationPause(target: "youtube"))
        AuthorizationCenter.shared.authorizationStatus = .denied
        assert(!IOSPauseCoordinator.canStartApplicationPause(target: "youtube"))
        CoordinatorTestEnvironment.inExtension = true
        assert(IOSPauseCoordinator.protectionAuthorized(SharedStore.state))
        SharedStore.state.realtimeShieldEnabled = false
        assert(!IOSPauseCoordinator.protectionAuthorized(SharedStore.state))
        print("PASS: host authorization and extension synchronized authorization")

        reset()
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "watchdog")
        advance(181)
        // No frames and no DeviceActivity callback: watchdog reconciliation suffices.
        try IOSPauseCoordinator.advanceRests()
        try check(try IOSPauseCoordinator.presentationSnapshot().lease == nil)
        assert(shield() == ["youtube-original"])
        print("PASS: watchdog restores an expired pause without video frames")

        // Freeze the stopped-recorder policy before moving production rules.
        for soft in [false, true] {
            reset()
            SharedStore.state.broadcastActive = false
            SharedStore.state.softYouTubeBlockingEnabled = soft
            SharedStore.state.youtubeShieldRestoreDeferred = soft
            try IOSPauseCoordinator.startApplication(target: "youtube", id: "stopped")
            assert(shield() == nil)
            try IOSPauseCoordinator.finish(id: "stopped")
            assert(shield() == (soft ? nil : ["youtube-original"]))
        }
        for target in PauseOnlyApps.targets {
            reset()
            SharedStore.state.broadcastActive = false
            PauseOnlyApps.selections[target] = try selected(target)
            try IOSPauseCoordinator.startApplication(target: target, id: target)
            assert(shield(target) == nil)
            try IOSPauseCoordinator.finish(id: target)
            assert(shield(target) == [target])
        }
        reset()
        SharedStore.state.isStrictModeActive = true
        SharedStore.pausesAllowedInStrictMode = false
        expectFailure { try IOSPauseCoordinator.startApplication(target: "youtube", id: "strict") }
        SharedStore.pausesAllowedInStrictMode = true
        // An unreadable ledger must not turn a clear request into permission.
        CoordinatorTestEnvironment.databaseURL = root
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: nil)
        assert(shield() == ["youtube-original"])
        print("PASS: normal/soft stopped recording, pause-only services, Strict and storage failure")

        reset()
        SharedStore.state.broadcastActive = false
        SharedStore.state.softYouTubeBlockingEnabled = true
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield() == nil && SharedStore.state.youtubeShieldRestoreDeferred)
        BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
        let oldGeneration = CoordinatorTestEnvironment.generation!
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        BlockingCoordinator.usageThreshold(.init(oldGeneration), activity: .init(oldGeneration))
        assert(shield() == nil)
        BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
        let currentGeneration = CoordinatorTestEnvironment.generation!
        BlockingCoordinator.usageThreshold(.init(oldGeneration), activity: .init(oldGeneration))
        assert(CoordinatorTestEnvironment.generation == currentGeneration)
        assert(shield() == nil)
        SharedStore.state.broadcastActive = true
        BlockingCoordinator.usageThreshold(.init(currentGeneration), activity: .init(currentGeneration))
        assert(shield() == nil)
        SharedStore.state.broadcastActive = false
        SoftYouTubeActivityMonitoring.fails = true
        BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
        assert(shield() == ["youtube-original"] && !SharedStore.state.youtubeShieldRestoreDeferred)
        SoftYouTubeActivityMonitoring.fails = false
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
        let threshold = CoordinatorTestEnvironment.generation!
        BlockingCoordinator.usageThreshold(.init(threshold), activity: .init(threshold))
        assert(shield() == ["youtube-original"] && !SharedStore.state.youtubeShieldRestoreDeferred)
        BlockingCoordinator.usageThreshold(.init(threshold), activity: .init(threshold))
        assert(shield() == ["youtube-original"])
        SharedStore.state.softYouTubeBlockingEnabled = false
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield() == ["youtube-original"])
        print("PASS: soft host/threshold sequences, stale generations, recording race, failure and duplicate callback")

        // Replay SampleHandler's stop -> deferred permission -> Shield write as Broadcast.
        func stopBroadcast(soft: Bool = true, monitorFails: Bool = false) -> Bool {
            SharedStore.state.softYouTubeBlockingEnabled = soft
            Bundle.main.bundleIdentifier = "test.Slowth.Broadcast"
            CoordinatorTestEnvironment.inExtension = true
            SoftYouTubeActivityMonitoring.fails = monitorFails
            SharedStore.state.broadcastActive = false
            let latch = BlockingCoordinator.recordingStopped(SharedStore.snapshot())
            ManagedSettingsApplier.apply(surface: .youtube,
                selection: latch ? .init(applicationTokens: ["youtube-original"]) : nil)
            return latch
        }
        reset()
        // Start with an existing Shield to prove this request actually removes it.
        ManagedSettingsApplier.apply(surface: .youtube, selection: .init(applicationTokens: ["youtube-original"]))
        assert(!stopBroadcast())
        assert(SharedStore.state.youtubeShieldRestoreDeferred && CoordinatorTestEnvironment.generation != nil)
        assert(AppGroup.defaults.object(forKey: "pause.runtime.youtube.shield") as? Bool == false)
        assert(shield() == nil, "Broadcast clear must honor the newly granted soft deferral")
        let stoppedGeneration = CoordinatorTestEnvironment.generation!
        Bundle.main.bundleIdentifier = "test.Slowth.ActivityMonitor"
        BlockingCoordinator.usageThreshold(.init(stoppedGeneration), activity: .init(stoppedGeneration))
        Bundle.main.bundleIdentifier = "test.Slowth.Broadcast"
        ManagedSettingsApplier.clear(surface: .youtube)
        assert(shield() == ["youtube-original"] && !SharedStore.state.youtubeShieldRestoreDeferred)

        for soft in [false, true] {
            reset()
            assert(stopBroadcast(soft: soft, monitorFails: soft))
            ManagedSettingsApplier.clear(surface: .youtube)
            assert(shield() == ["youtube-original"] && !SharedStore.state.youtubeShieldRestoreDeferred)
        }
        reset()
        try IOSPauseCoordinator.requestRest(target: "youtube")
        assert(!stopBroadcast())
        assert(shield() == ["youtube-original"], "Unfinished rest wins over soft deferral")
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "soft-rest-pause")
        ManagedSettingsApplier.clear(surface: .youtube)
        assert(shield() == nil, "Active user pause wins over unfinished rest")
        try IOSPauseCoordinator.finish(id: "soft-rest-pause")
        ManagedSettingsApplier.clear(surface: .youtube)
        assert(shield() == ["youtube-original"])

        reset()
        assert(!stopBroadcast())
        SharedStore.state.realtimeFacebookBlockingEnabled = true
        SharedStore.state.realtimeXBlockingEnabled = true
        SharedStore.state.facebookSelectionData = try selected("facebook")
        SharedStore.state.xSelectionData = try selected("x")
        for target in PauseOnlyApps.targets { PauseOnlyApps.selections[target] = try selected(target) }
        for target in IOSPauseCoordinator.apps where target != "youtube" {
            _ = IOSPauseCoordinator.intercept(target: target, requested: nil)
            assert(shield(target) != nil, "YouTube deferral must not open other apps")
        }
        for reopenHost in [false, true] {
            reset()
            assert(!stopBroadcast())
            let stale = CoordinatorTestEnvironment.generation!
            if reopenHost {
                Bundle.main.bundleIdentifier = "test.Slowth"
                CoordinatorTestEnvironment.inExtension = false
                BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
            } else {
                // Same monitor cancellation and recording-state transition as broadcastStarted.
                SoftYouTubeActivityMonitoring.stop()
                SharedStore.state.broadcastActive = true
                try IOSPauseCoordinator.beginRecordingGrace()
            }
            Bundle.main.bundleIdentifier = "test.Slowth.ActivityMonitor"
            BlockingCoordinator.usageThreshold(.init(stale), activity: .init(stale))
            assert(shield() == nil && CoordinatorTestEnvironment.generation == nil)
        }
        print("PASS: Broadcast stop deferral, threshold revocation, monitor failure, rest/pause priority, other apps and stale callbacks")

        var bindings = IOSRecorderBindings()
        let selections = ["youtube": youtube, "instagram": instagram]
        assert(bindings.update(selections, pausedTarget: nil, revision: 0) == ["youtube", "instagram"])
        assert(bindings.update(selections, pausedTarget: nil, revision: 0).isEmpty)
        assert(bindings.update(selections, pausedTarget: "youtube", revision: 1).contains("youtube"))
        assert(bindings.update(selections, pausedTarget: "instagram", revision: 2).contains("youtube"))
        assert(bindings.update(selections, pausedTarget: nil, revision: 3).contains("instagram"))
        // Start + end between watchdog polls still resets evidence by revision.
        assert(bindings.update(selections, pausedTarget: nil, revision: 5) == ["youtube", "instagram"])
        assert(bindings.update(["youtube": replacement, "instagram": instagram], pausedTarget: nil, revision: 5) == ["youtube"])
        reset()
        let oldRevision = try IOSPauseCoordinator.recordingPolicy().revision
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "race")
        try IOSPauseCoordinator.finish(id: "race")
        expectFailure { try IOSPauseCoordinator.requestRest(target: "youtube", expectedSelection: youtube, expectedRevision: oldRevision) }
        print("PASS: pause/switch/binding transitions reset evidence; in-flight stale detection rejected")

        reset()
        GroupedApps.isEnabled = true
        let group = FamilyActivitySelection(applicationTokens: ["youtube-original", "instagram-original", "arbitrary-app"])
        GroupedApps.data = try JSONEncoder().encode(group)
        assert(IOSPauseCoordinator.apps == ["apps"])
        SharedStore.state.broadcastActive = false
        BlockingCoordinator.enforceAtRest(SharedStore.state, facebookSupported: true, xSupported: true)
        assert(shield("group") == group.applicationTokens)
        assert(IOSPauseCoordinator.canStartApplicationPause(target: "apps"), "Blocking can be paused without recording")
        try IOSPauseCoordinator.startApplication(target: "apps", id: "group-pause")
        assert(shield("group") == nil && shield("youtube") == nil)
        assert(!SharedStore.state.broadcastActive, "Pausing blocking must not start recording")
        try check(IOSPauseCoordinator.applicationSwitchTargets(try IOSPauseCoordinator.snapshot(), state: SharedStore.state, now: CoordinatorTestEnvironment.now).isEmpty)
        try IOSPauseCoordinator.finish(id: "group-pause")
        assert(shield("group") == group.applicationTokens)
        SharedStore.state.broadcastActive = true
        try IOSPauseCoordinator.beginRecordingGrace()
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: nil)
        assert(shield("group") == nil)
        advance(6)
        try IOSPauseCoordinator.requestRest(target: "apps")
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        assert(shield("group") == group.applicationTokens)
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: nil)
        assert(shield("group") == group.applicationTokens, "Another service's clear cannot bypass the group rest")
        advance(6)
        try IOSPauseCoordinator.advanceRests()
        assert(shield("group") == nil)
        try IOSPauseCoordinator.setInferenceFailure(true, state: SharedStore.state)
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: nil)
        assert(shield("group") == group.applicationTokens)
        assert(IOSPauseCoordinator.canStartApplicationPause(target: "apps"), "Blocking can also be paused during recording")
        try IOSPauseCoordinator.startApplication(target: "apps", id: "group-fault-pause")
        assert(shield("group") == nil)
        assert(SharedStore.state.broadcastActive, "Pausing blocking must not stop recording")
        try IOSPauseCoordinator.finish(id: "group-fault-pause")
        assert(shield("group") == group.applicationTokens)
        print("PASS: multi-app group shares pause, detection rest, grace and inference-failure protection")

        reset()
        GroupedApps.isEnabled = true
        SharedStore.state.broadcastActive = false
        let maximumGroup = FamilyActivitySelection(applicationTokens: Set((0..<50).map { "app-\($0)" }))
        GroupedApps.data = try JSONEncoder().encode(maximumGroup)
        BlockingCoordinator.enforceAtRest(SharedStore.state, facebookSupported: true, xSupported: true)
        assert(shield("group") == maximumGroup.applicationTokens)
        var oversized = maximumGroup
        oversized.applicationTokens.insert("one-too-many")
        BlockingShield.write("apps", selection: oversized)
        assert(shield("group") == maximumGroup.applicationTokens,
               "An oversized extension request must preserve the last valid system shield")
        try IOSPauseCoordinator.startApplication(target: "apps", id: "maximum-selection-pause")
        assert(shield("group") == nil)
        try IOSPauseCoordinator.finish(id: "maximum-selection-pause")
        assert(shield("group") == maximumGroup.applicationTokens)
        GroupedApps.data = try JSONEncoder().encode(oversized)
        assert(!IOSPauseCoordinator.canStartApplicationPause(target: "apps"))
        SharedStore.state.broadcastActive = true
        expectFailure { try IOSPauseCoordinator.requestRest(target: "apps") }
        print("PASS: 50-app protection and pause restore; oversized requests never reach the system API")

        // Whole categories: shielded as categories, cleared by a pause, restored after it.
        reset()
        GroupedApps.isEnabled = true
        SharedStore.state.broadcastActive = false
        var withCategories = FamilyActivitySelection(applicationTokens: ["single-app"])
        withCategories.categoryTokens = ["social", "games"]
        GroupedApps.data = try JSONEncoder().encode(withCategories)
        func shieldedCategories() -> Set<String>? {
            guard case let .specific(tokens)? = ManagedSettingsStore(named: .init("RealtimeShield.group")).shield.applicationCategories else { return nil }
            return tokens
        }
        BlockingCoordinator.enforceAtRest(SharedStore.state, facebookSupported: true, xSupported: true)
        assert(shield("group") == ["single-app"] && shieldedCategories() == ["social", "games"])
        try IOSPauseCoordinator.startApplication(target: "apps", id: "category-pause")
        assert(shield("group") == nil && shieldedCategories() == nil)
        try IOSPauseCoordinator.finish(id: "category-pause")
        assert(shieldedCategories() == ["social", "games"])
        var categoriesOnly = FamilyActivitySelection()
        categoriesOnly.categoryTokens = ["social"]
        GroupedApps.data = try JSONEncoder().encode(categoriesOnly)
        BlockingCoordinator.enforceAtRest(SharedStore.state, facebookSupported: true, xSupported: true)
        assert(shield("group") == nil && shieldedCategories() == ["social"], "Categories alone are protected")
        assert(IOSPauseCoordinator.canStartApplicationPause(target: "apps"))
        print("PASS: whole categories shield, pause and restore without counting toward the app limit")

        reset()
        GroupedApps.isEnabled = true
        GroupedApps.data = try JSONEncoder().encode(group)
        SharedStore.state.broadcastActive = false
        SharedStore.state.softYouTubeBlockingEnabled = true
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield("group") == ["instagram-original", "arbitrary-app"] && shield("youtube") == nil)
        BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
        let groupGeneration = CoordinatorTestEnvironment.generation!
        BlockingCoordinator.usageThreshold(.init(groupGeneration), activity: .init(groupGeneration))
        assert(shield("youtube") == ["youtube-original"])
        assert(shield("group") == ["instagram-original", "arbitrary-app"])
        try IOSPauseCoordinator.startApplication(target: "apps", id: "group-soft-pause")
        assert(shield("group") == nil && shield("youtube") == nil)
        ManagedSettingsApplier.apply(surface: .youtube, selection: .init(applicationTokens: ["youtube-original"]))
        assert(shield("youtube") == nil, "Soft monitor cannot override the shared pause")
        try IOSPauseCoordinator.finish(id: "group-soft-pause")
        assert(shield("group") == ["instagram-original", "arbitrary-app"] && shield("youtube") == ["youtube-original"])
        SharedStore.state.broadcastActive = true
        try IOSPauseCoordinator.requestRest(target: "apps")
        SharedStore.state.broadcastActive = false
        SharedStore.state.youtubeShieldRestoreDeferred = true
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        assert(shield("youtube") == ["youtube-original"], "Pending group rest wins over soft deferral")
        let boundGroup = GroupedApps.data
        let replacementGroup = FamilyActivitySelection(applicationTokens: ["replacement-app"])
        var selectionSaved = false
        expectFailure {
            try IOSPauseCoordinator.selectionDidChange(target: "apps", previousSelection: boundGroup) {
                selectionSaved = true
                GroupedApps.data = try JSONEncoder().encode(replacementGroup)
            }
        }
        assert(!selectionSaved && GroupedApps.data == boundGroup)
        let selectionRest = try IOSPauseCoordinator.groupSelectionEditingRest()!
        advance(selectionRest.remaining(CoordinatorTestEnvironment.now))
        try check(IOSPauseCoordinator.groupSelectionEditingRest() == nil)
        try IOSPauseCoordinator.selectionDidChange(target: "apps", previousSelection: boundGroup) {
            GroupedApps.data = try JSONEncoder().encode(replacementGroup)
        }
        assert(shield("group") == ["replacement-app"] && shield("youtube") == nil)
        SharedStore.state.broadcastActive = true
        expectFailure { try IOSPauseCoordinator.requestRest(target: "apps", expectedSelection: boundGroup) }
        GroupedApps.data = try JSONEncoder().encode(FamilyActivitySelection())
        try IOSPauseCoordinator.selectionDidChange(target: "apps", previousSelection: try JSONEncoder().encode(replacementGroup))
        assert(shield("group") == nil && shield("youtube") == nil)
        print("PASS: soft YouTube is separate at rest, but shares the group's pause and detection-rest priority")

        // Content exceptions protect opaque tokens, independently of inferred app identity.
        reset()
        GroupedApps.isEnabled = true
        GroupedApps.data = try JSONEncoder().encode(group)
        GroupedApps.exceptions = [
            .init(token: "youtube-original", allowShortVideos: true, allowStories: true),
            .init(token: "instagram-original", allowShortVideos: false, allowStories: true),
            .init(token: "arbitrary-app", allowShortVideos: true, allowStories: false)]
        SharedStore.state.softYouTubeBlockingEnabled = true
        let accepted = try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.shortVideos])
        assert(accepted == .accepted)
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        assert(shield("group") == ["instagram-original"] && shield("youtube") == nil)
        // Host soft-mode writes must respect the persisted content subset too.
        _ = IOSPauseCoordinator.intercept(target: "youtube", requested: nil)
        assert(shield("youtube") == nil)
        let firstRest = try IOSPauseCoordinator.presentationSnapshot().detectionRests!["apps"]!
        advance(firstRestSeconds / 2)
        try IOSPauseCoordinator.startApplication(target: "apps", id: "exception-pause")
        assert(shield("group") == nil && shield("youtube") == nil)
        try IOSPauseCoordinator.finish(id: "exception-pause")
        assert(shield("group") == ["instagram-original"] && shield("youtube") == nil)
        try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.stories])
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: nil)
        assert(shield("group") == ["instagram-original", "arbitrary-app"] && shield("youtube") == nil)
        let mergedRest = try IOSPauseCoordinator.presentationSnapshot().detectionRests!["apps"]!
        assert(mergedRest.id == firstRest.id && mergedRest.started?.continuous == firstRest.started?.continuous)
        assert(mergedRest.contentKinds == [.shortVideos, .stories])
        // Codable persistence preserves the full binding and the narrower blocked subset.
        let restoredRest = try JSONDecoder().decode(IOSDetectionRest.self, from: JSONEncoder().encode(mergedRest))
        assert(restoredRest.selection == GroupedApps.data && restoredRest.blockedSelection == mergedRest.blockedSelection)
        SharedStore.state.broadcastActive = false
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        assert(shield("group") == ["instagram-original", "arbitrary-app"] && shield("youtube") == ["youtube-original"])
        SharedStore.state.broadcastActive = true
        try IOSPauseCoordinator.setInferenceFailure(true, state: SharedStore.state)
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: nil)
        assert(shield("youtube") == ["youtube-original"], "An inference fault remains fail-closed")
        print("PASS: token exceptions survive pause/host writes/persistence; mixed detections union subsets without extending rest")

        reset()
        GroupedApps.isEnabled = true
        GroupedApps.data = try JSONEncoder().encode(group)
        GroupedApps.exceptions = group.applicationTokens.map { .init(token: $0, allowShortVideos: true, allowStories: true) }
        let ignored = try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.shortVideos, .stories])
        assert(ignored == .noBlockedApplications)
        let emptyRestLedger = try IOSPauseCoordinator.presentationSnapshot()
        assert(emptyRestLedger.detectionRests?["apps"] == nil && emptyRestLedger.detectionRestProgress?["apps"] == nil)
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: nil)
        assert(shield("group") == nil && shield("youtube") == nil)
        GroupedApps.exceptions = []
        try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.stories])
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        SharedStore.state.broadcastActive = false
        GroupedApps.exceptions = group.applicationTokens.map { .init(token: $0, allowShortVideos: false, allowStories: true) }
        try IOSPauseCoordinator.refreshGroupedContentSettings()
        try check(IOSPauseCoordinator.presentationSnapshot().detectionRests?["apps"] == nil)
        print("PASS: all-exempt detection creates no rest/progression; stopped-recording edits retire an empty subset")

        reset()
        GroupedApps.isEnabled = true
        GroupedApps.data = try JSONEncoder().encode(group)
        GroupedApps.exceptions = [.init(token: "arbitrary-app", allowShortVideos: true, allowStories: true)]
        try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.shortVideos])
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        try IOSPauseCoordinator.startApplication(target: "apps", id: "completed-exception-rest")
        advance(6)
        try IOSPauseCoordinator.advanceRests()
        try check(IOSPauseCoordinator.presentationSnapshot().detectionRests?["apps"]?.completed == true)
        try IOSPauseCoordinator.finish(id: "completed-exception-rest")
        assert(shield("group") == ["youtube-original", "instagram-original"], "Completed but unreleased rest must not briefly block an exempt app")
        try IOSPauseCoordinator.advanceRests()
        assert(shield("group") == nil)
        print("PASS: exception subset retained when a rest completes during a user pause")

        reset()
        GroupedApps.isEnabled = true
        GroupedApps.data = try JSONEncoder().encode(group)
        try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.shortVideos])
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        let liveBefore = try IOSPauseCoordinator.presentationSnapshot()
        let liveRest = liveBefore.detectionRests!["apps"]!
        let livePolicy = try IOSPauseCoordinator.recordingPolicy()
        advance(firstRestSeconds / 2)
        var liveEditRan = false
        expectFailure {
            try IOSPauseCoordinator.refreshGroupedContentSettings {
                liveEditRan = true
                GroupedApps.exceptions = [.init(token: "arbitrary-app", allowShortVideos: true)]
            }
        }
        expectFailure {
            try IOSPauseCoordinator.refreshGroupedContentSettings { GroupedApps.rules.shortVideos = false }
        }
        expectFailure { try IOSPauseCoordinator.setPauseSeconds(30) }
        assert(!liveEditRan && GroupedApps.exceptions.isEmpty && GroupedApps.rules.shortVideos)
        assert(shield("group") == group.applicationTokens)
        try check(IOSPauseCoordinator.presentationSnapshot().revision == liveBefore.revision)
        advance(firstRestSeconds / 2)
        try IOSPauseCoordinator.advanceRests()
        try IOSPauseCoordinator.refreshGroupedContentSettings {
            GroupedApps.exceptions = [.init(token: "arbitrary-app", allowShortVideos: true)]
        }
        assert(shield("group") == nil)
        let liveAfter = try IOSPauseCoordinator.presentationSnapshot()
        assert(liveAfter.detectionRests?["apps"]?.id == liveRest.id)
        assert(liveAfter.detectionRests?["apps"]?.started?.continuous == liveRest.started?.continuous)
        assert(liveAfter.detectionRests?["apps"]?.durationSeconds == liveRest.durationSeconds)
        assert(liveAfter.detectionRestProgress?["apps"]?.count == liveBefore.detectionRestProgress?["apps"]?.count)
        expectFailure {
            try IOSPauseCoordinator.requestRest(target: "apps", expectedSelection: GroupedApps.data,
                expectedRevision: livePolicy.revision, contentKinds: [.shortVideos])
        }
        try IOSPauseCoordinator.refreshGroupedContentSettings { GroupedApps.exceptions = [] }
        assert(shield("group") == nil)
        try IOSPauseCoordinator.refreshGroupedContentSettings { GroupedApps.rules.shortVideos = false }
        assert(shield("group") == nil)
        let changedPolicy = try IOSPauseCoordinator.recordingPolicy()
        assert(!changedPolicy.groupRules.shortVideos && changedPolicy.groupRules.stories)
        assert(changedPolicy.selections["apps"] == GroupedApps.data)
        try IOSPauseCoordinator.setInferenceFailure(true, state: SharedStore.state)
        try IOSPauseCoordinator.refreshGroupedContentSettings { GroupedApps.rules.stories = false }
        assert(!IOSPauseCoordinator.inferenceUnavailable("apps") && shield("group") == nil)
        try IOSPauseCoordinator.refreshGroupedContentSettings { GroupedApps.rules.shortVideos = true }
        advance(4) // The next detection is outside the completed rest's navigation grace.
        try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.shortVideos])
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        assert(shield("group") == group.applicationTokens)
        print("PASS: detection rest locks rules, exceptions and pause duration; expiry permits live edits without extending the rest")

        SharedStore.state.broadcastActive = false
        SharedStore.state.softYouTubeBlockingEnabled = true
        SharedStore.state.youtubeShieldRestoreDeferred = true
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        expectFailure {
            try IOSPauseCoordinator.refreshGroupedContentSettings {
                GroupedApps.exceptions = [.init(token: "arbitrary-app", allowShortVideos: true)]
            }
        }
        assert(shield("youtube") == ["youtube-original"], "Settings edits cannot bypass an unfinished rest through soft deferral")
        SharedStore.state.broadcastActive = true
        SharedStore.state.softYouTubeBlockingEnabled = false

        try IOSPauseCoordinator.startApplication(target: "apps", id: "live-settings-pause")
        try check(IOSPauseCoordinator.groupSelectionEditingRest() == nil)
        let pausedBefore = try IOSPauseCoordinator.presentationSnapshot().lease!
        try IOSPauseCoordinator.refreshGroupedContentSettings {
            GroupedApps.exceptions = [.init(token: "arbitrary-app", allowShortVideos: true)]
        }
        let pausedAfter = try IOSPauseCoordinator.presentationSnapshot().lease!
        assert(pausedBefore.id == pausedAfter.id && pausedBefore.started.continuous == pausedAfter.started.continuous)
        assert(pausedBefore.durationSeconds == pausedAfter.durationSeconds)
        assert(shield("group") == nil)
        try IOSPauseCoordinator.finish(id: "live-settings-pause")
        assert(shield("group") == ["youtube-original", "instagram-original"])
        advance(20)
        try IOSPauseCoordinator.advanceRests()
        let graceBefore = try IOSPauseCoordinator.presentationSnapshot().detectionRests!["apps"]!
        assert(graceBefore.released != nil)
        try IOSPauseCoordinator.refreshGroupedContentSettings { GroupedApps.rules.stories = true }
        let graceAfter = try IOSPauseCoordinator.presentationSnapshot().detectionRests!["apps"]!
        assert(graceAfter.released?.continuous == graceBefore.released?.continuous)
        assert(IOSPauseCoordinator.restGrants()["apps"]?.id == graceBefore.id)
        assert(shield("group") == nil)

        let oldLiveSelection = GroupedApps.data
        GroupedApps.data = try JSONEncoder().encode(replacementGroup)
        try IOSPauseCoordinator.selectionDidChange(target: "apps", previousSelection: oldLiveSelection)
        assert(shield("group") == ["replacement-app"] && shield("youtube") == nil)
        assert(IOSPauseCoordinator.restGrants()["apps"] == nil)
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: nil)
        assert(shield("group") == nil)
        print("PASS: live edits preserve pauses/grace; changing the app list drops old shields and grants")

        reset()
        GroupedApps.isEnabled = true
        GroupedApps.data = try JSONEncoder().encode(group)
        try check(IOSPauseCoordinator.groupSelectionEditingRest() == nil)
        try IOSPauseCoordinator.startApplication(target: "apps", id: "selection-unlocked-pause")
        try check(IOSPauseCoordinator.groupSelectionEditingRest() == nil)
        try IOSPauseCoordinator.finish(id: "selection-unlocked-pause")
        try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.shortVideos])
        let beforeLockRead = try Data(contentsOf: CoordinatorTestEnvironment.databaseURL)
        let unstartedLock = try IOSPauseCoordinator.groupSelectionEditingRest()!
        assert(unstartedLock.started == nil && unstartedLock.effectiveDuration == firstRestSeconds)
        let afterLockRead = try Data(contentsOf: CoordinatorTestEnvironment.databaseURL)
        assert(afterLockRead == beforeLockRead)
        // Even a picker opened before detection cannot clear this pending rest.
        selectionSaved = false
        expectFailure {
            try IOSPauseCoordinator.selectionDidChange(target: "apps", previousSelection: GroupedApps.data) {
                selectionSaved = true
            }
        }
        assert(!selectionSaved)
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        advance(firstRestSeconds / 2)
        let runningLock = try IOSPauseCoordinator.groupSelectionEditingRest()!
        assert(runningLock.remaining(CoordinatorTestEnvironment.now) == firstRestSeconds / 2)
        advance(firstRestSeconds / 2)
        try check(IOSPauseCoordinator.groupSelectionEditingRest() == nil)
        try IOSPauseCoordinator.advanceRests()
        try check(IOSPauseCoordinator.groupSelectionEditingRest() == nil)
        print("PASS: selection locks only during detection rest, reads without writes and unlocks exactly at expiry")
        reset()
        GroupedApps.isEnabled = true
        GroupedApps.usesAppSettings = true
        GroupedApps.data = try JSONEncoder().encode(group)
        GroupedApps.softTokens = ["youtube-original", "arbitrary-app"]
        SharedStore.state.broadcastActive = false
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield("group") == ["instagram-original"])
        BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
        let session = GroupedApps.softSession!
        let firstEvent = session.events.first { $0.value == "youtube-original" }!.key
        let secondEvent = session.events.first { $0.value == "arbitrary-app" }!.key
        try check(!IOSPauseCoordinator.groupedSoftThreshold(generation: "stale", event: firstEvent))
        assert(shield("group") == ["instagram-original"])
        try check(!IOSPauseCoordinator.groupedSoftThreshold(generation: session.generation, event: firstEvent))
        assert(shield("group") == ["instagram-original", "youtube-original"])
        try check(IOSPauseCoordinator.groupedSoftThreshold(generation: session.generation, event: secondEvent))
        assert(shield("group") == group.applicationTokens)
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield("group") == ["instagram-original"])
        try check(!IOSPauseCoordinator.groupedSoftThreshold(generation: session.generation, event: secondEvent))
        GroupedSoftActivityMonitoring.fails = true
        GroupedSoftActivityMonitoring.armed = nil
        BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
        assert(shield("group") == group.applicationTokens && GroupedApps.softSession == nil)
        GroupedSoftActivityMonitoring.fails = false
        SharedStore.state.broadcastActive = true
        try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.shortVideos])
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        SharedStore.state.broadcastActive = false
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield("group") == group.applicationTokens, "Rest must override all soft-app deferrals")
        try IOSPauseCoordinator.startApplication(target: "apps", id: "multi-soft-pause")
        assert(shield("group") == nil)
        BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
        let pausedSession = GroupedApps.softSession!
        let event = pausedSession.events.keys.first!
        _ = try IOSPauseCoordinator.groupedSoftThreshold(generation: pausedSession.generation, event: event)
        assert(shield("group") == nil, "A usage event cannot end the user's pause")
        print("PASS: independent soft apps, stale events, registration failure, rest priority and active user pause")

        // Slowth closed, recording off: only the system's end callback runs, once.
        for seconds in IOSPauseLedger.pauseSecondOptions {
            func pausedGroup() throws -> DeviceActivityName {
                reset()
                DeviceActivityCenter.schedules = [:]
                GroupedApps.isEnabled = true
                GroupedApps.usesAppSettings = true
                GroupedApps.data = try JSONEncoder().encode(group)
                SharedStore.state.broadcastActive = false
                BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
                try IOSPauseCoordinator.setPauseSeconds(seconds)
                try IOSPauseCoordinator.startApplication(target: "apps", id: "closed-\(seconds)")
                CoordinatorTestEnvironment.inExtension = true
                assert(shield("group") == nil)
                return DeviceActivityName(IOSPauseCoordinator.activityPrefix + "closed-\(seconds)")
            }
            let length = Double(seconds)
            var activity = try pausedGroup()
            IOSPauseCoordinator.callback(activity)
            IOSPauseCoordinator.intervalEnded(activity)
            assert(shield("group") == nil, "A callback at the start is not the end")
            advance(length - 1)
            IOSPauseCoordinator.intervalEnded(.init("slowth.pause.other"))
            assert(shield("group") == nil, "Another pause's end changes nothing")
            IOSPauseCoordinator.intervalEnded(activity)
            assert(shield("group") == group.applicationTokens, "An early end callback must restore protection")
            assert(DeviceActivityCenter.monitored.isEmpty)
            try check(IOSPauseCoordinator.presentationSnapshot().spent.values.reduce(0, +) == 1)

            // The wall clock was corrected forward: the callback is on time by the
            // wall, but two seconds of the pause remain on the continuous clock.
            activity = try pausedGroup()
            CoordinatorTestEnvironment.now.wall += length
            CoordinatorTestEnvironment.now.continuous += length - 2
            IOSPauseCoordinator.intervalEnded(activity)
            assert(shield("group") == group.applicationTokens)

            // The first callback is lost or can't open storage: the backup restores.
            activity = try pausedGroup()
            let backup = DeviceActivityName(activity.rawValue + ".backup")
            assert(DeviceActivityCenter.monitored == [activity.rawValue, backup.rawValue])
            for (name, delay) in [(activity, 0), (backup, BlockingPauseMonitor.backupDelay)] {
                // Right whether or not iOS honours the components' own time zone.
                var end = DeviceActivityCenter.schedules[name.rawValue]!.intervalEnd
                let expected = Date(timeIntervalSince1970: ceil(CoordinatorTestEnvironment.now.wall + length + delay))
                assert(end.date == expected)
                end.timeZone = nil; end.calendar = nil
                var device = Calendar(identifier: .gregorian); device.timeZone = .current
                assert(device.date(from: end) == expected, "The end is named in the device's time zone")
            }
            IOSPauseCoordinator.callback(backup)
            assert(shield("group") == nil)
            advance(length)
            let storage = CoordinatorTestEnvironment.databaseURL
            CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent("missing/state.sqlite")
            IOSPauseCoordinator.intervalEnded(activity)
            assert(shield("group") == nil)
            CoordinatorTestEnvironment.databaseURL = storage
            advance(BlockingPauseMonitor.backupDelay)
            IOSPauseCoordinator.intervalEnded(backup)
            assert(shield("group") == group.applicationTokens)

            // Far too early: the pause goes on and the later end still restores.
            activity = try pausedGroup()
            advance(length - 10)
            assert(IOSPauseCoordinator.intervalEnded(activity) == .tooEarly && shield("group") == nil)
            advance(10 + BlockingPauseMonitor.backupDelay)
            assert(IOSPauseCoordinator.intervalEnded(backup) == .restored)
            assert(shield("group") == group.applicationTokens)

            // The phone's date moved forward: both ends come early, and no other will.
            activity = try pausedGroup()
            assert(IOSPauseCoordinator.intervalEnded(activity) == .tooEarly)
            assert(IOSPauseCoordinator.intervalEnded(backup) == .restored && shield("group") == group.applicationTokens)

            // Leaving Slowth with no soft app must not cancel the running pause's end.
            activity = try pausedGroup()
            CoordinatorTestEnvironment.inExtension = false
            BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
            assert(DeviceActivityCenter.monitored == [activity.rawValue, backup.rawValue],
                   "Slowth in the background keeps the end of the pause registered")
            advance(length)
            assert(IOSPauseCoordinator.intervalEnded(activity) == .restored)
            assert(shield("group") == group.applicationTokens, "The pause ends with Slowth never reopened")

            // Storage stays unreadable: the last end protects without it.
            activity = try pausedGroup()
            advance(length + BlockingPauseMonitor.backupDelay)
            CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent("missing/state.sqlite")
            assert(IOSPauseCoordinator.intervalEnded(activity) == .storageFailed && shield("group") == nil)
            assert(IOSPauseCoordinator.intervalEnded(backup) == .failedClosed)
            assert(shield("group") == group.applicationTokens)

            // The recorder was killed: its stale flag must not leave the group open.
            activity = try pausedGroup()
            SharedStore.state.broadcastActive = true
            AppGroup.defaults.set(Date().timeIntervalSince1970 - 10, forKey: "pause.runtime.apps.at")
            CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent("missing/state.sqlite")
            assert(IOSPauseCoordinator.intervalEnded(backup) == .failedClosed)
            assert(shield("group") == group.applicationTokens)
            // A live recorder owns protection.
            activity = try pausedGroup()
            SharedStore.state.broadcastActive = true
            AppGroup.defaults.set(Date().timeIntervalSince1970, forKey: "pause.runtime.apps.at")
            CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent("missing/state.sqlite")
            assert(IOSPauseCoordinator.intervalEnded(backup) == .storageFailed && shield("group") == nil)

            // Revoked before its deadline (Strict mode from Safari): any callback ends it.
            activity = try pausedGroup()
            SharedStore.state.isStrictModeActive = true
            SharedStore.pausesAllowedInStrictMode = false
            assert(IOSPauseCoordinator.intervalEnded(activity) == .restored)
            assert(shield("group") == group.applicationTokens)
            SharedStore.state.isStrictModeActive = false
            SharedStore.pausesAllowedInStrictMode = true

            // A finished pause: its leftover backup never blocks without the ledger.
            activity = try pausedGroup()
            advance(length)
            assert(IOSPauseCoordinator.intervalEnded(activity) == .restored)
            ManagedSettingsStore(named: .init("RealtimeShield.group")).shield.applications = nil // e.g. a soft session
            CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent("missing/state.sqlite")
            assert(IOSPauseCoordinator.intervalEnded(backup) == .storageFailed && shield("group") == nil)

            // Back to back: late ends of the first pause never touch the second.
            activity = try pausedGroup()
            advance(length)
            CoordinatorTestEnvironment.inExtension = false
            try IOSPauseCoordinator.startApplication(target: "apps", id: "next-\(seconds)")
            CoordinatorTestEnvironment.inExtension = true
            assert(IOSPauseCoordinator.intervalEnded(activity) == .alreadyEnded)
            assert(IOSPauseCoordinator.intervalEnded(backup) == .alreadyEnded && shield("group") == nil)
            let current = CoordinatorTestEnvironment.databaseURL
            CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent("missing/state.sqlite")
            assert(IOSPauseCoordinator.intervalEnded(backup) == .storageFailed && shield("group") == nil)
            CoordinatorTestEnvironment.databaseURL = current
            advance(length)
            assert(IOSPauseCoordinator.intervalEnded(.init("slowth.pause.next-\(seconds)")) == .restored)
            assert(shield("group") == group.applicationTokens)
        }
        // Slowth killed on screen: no hostClosed, and the foreground flag stays on.
        reset()
        GroupedApps.isEnabled = true
        GroupedApps.usesAppSettings = true
        GroupedApps.data = try JSONEncoder().encode(group)
        GroupedApps.softTokens = [group.applicationTokens.first!]
        SharedStore.state.broadcastActive = false
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield("group") == group.applicationTokens.subtracting(GroupedApps.softTokens))
        let onScreen = GroupedApps.softSession!
        assert(GroupedSoftActivityMonitoring.armed == onScreen.generation, "Open soft apps always have a monitor")
        assert(GroupedSoftActivityMonitoring.shieldAtStart == group.applicationTokens, "Shielded until the monitor is armed")
        BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
        assert(GroupedApps.softSession!.generation == onScreen.generation, "An unused session isn't closed and reopened")
        BlockingCoordinator.usageThreshold(.init(onScreen.events.first!.key), activity: .init("groupedSoft.v2." + onScreen.generation))
        assert(shield("group") == group.applicationTokens)
        // Used one of two soft apps: the other, maybe playing, is never closed meanwhile.
        GroupedApps.softTokens = ["youtube-original", "arbitrary-app"]
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        let both = GroupedApps.softSession!
        let used = both.events.first { $0.value == "youtube-original" }!.key
        BlockingCoordinator.usageThreshold(.init(used), activity: .init("groupedSoft.v2." + both.generation))
        assert(shield("group") == ["instagram-original", "youtube-original"])
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(GroupedSoftActivityMonitoring.shieldAtStart == ["instagram-original", "youtube-original"])
        assert(shield("group") == ["instagram-original"] && GroupedApps.softSession!.generation != both.generation)
        assert(GroupedSoftActivityMonitoring.armed == GroupedApps.softSession!.generation)
        // Killed before the new monitor was armed: the old one still closes everything.
        var interrupted = GroupedApps.softSession!
        interrupted.pending = true; interrupted.kept = ["arbitrary-app"]; interrupted.keptBy = both.generation
        assert(interrupted.watchedGenerations == [interrupted.generation, both.generation])
        GroupedApps.softSession = interrupted
        BlockingCoordinator.usageThreshold(.init("old"), activity: .init("groupedSoft.v2." + both.generation))
        assert(shield("group") == group.applicationTokens && GroupedApps.softSession == nil)
        // Storage is busy when the only event comes: closed, and armed anew next time.
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        let busy = GroupedApps.softSession!, softStorage = CoordinatorTestEnvironment.databaseURL
        CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent("missing/state.sqlite")
        BlockingCoordinator.usageThreshold(.init(busy.events.keys.first!), activity: .init("groupedSoft.v2." + busy.generation))
        CoordinatorTestEnvironment.databaseURL = softStorage
        assert(shield("group") == group.applicationTokens && GroupedApps.softSession == nil)
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield("group") == ["instagram-original"])
        // Killed after dropping the session: a leftover event still closes the apps.
        let leftover = GroupedApps.softSession!
        GroupedApps.softSession = nil
        BlockingCoordinator.usageThreshold(.init("any"), activity: .init("groupedSoft.v2." + leftover.generation))
        assert(shield("group") == group.applicationTokens)
        // Storage busy during a pause: the pause stays, its end closes the soft apps too.
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        try IOSPauseCoordinator.startApplication(target: "apps", id: "busy-pause")
        let inPause = GroupedApps.softSession!
        CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent("missing/state.sqlite")
        BlockingCoordinator.usageThreshold(.init(inPause.events.keys.first!), activity: .init("groupedSoft.v2." + inPause.generation))
        CoordinatorTestEnvironment.databaseURL = softStorage
        assert(shield("group") == nil, "A paid pause is never cut short by busy storage")
        try IOSPauseCoordinator.finish(id: "busy-pause")
        assert(shield("group") == group.applicationTokens && !BlockingPauseMonitor.hasRunningPause)
        GroupedSoftActivityMonitoring.armed = nil
        // No room for the monitor: soft apps stay blocked instead of open unwatched.
        GroupedSoftActivityMonitoring.fails = true
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield("group") == group.applicationTokens && GroupedApps.softSession == nil)

        // A category added during a pause ends it, like an added app.
        reset()
        GroupedApps.isEnabled = true
        GroupedApps.usesAppSettings = true
        GroupedApps.data = try JSONEncoder().encode(group)
        SharedStore.state.broadcastActive = false
        try IOSPauseCoordinator.startApplication(target: "apps", id: "category")
        assert(shield("group") == nil)
        var withCategory = group
        withCategory.categoryTokens = ["social"]
        let beforeCategory = GroupedApps.data
        try IOSPauseCoordinator.selectionDidChange(target: "apps", previousSelection: beforeCategory) {
            GroupedApps.data = try JSONEncoder().encode(withCategory)
        }
        let afterCategory = try IOSPauseCoordinator.presentationSnapshot()
        assert(afterCategory.lease == nil)
        assert(shield("group") == group.applicationTokens, "A new category isn't open for the rest of a pause")

        // The first shared list takes over apps from the older settings, rules included.
        reset()
        SharedStore.state.realtimeInstagramReelsBlockingEnabled = false
        SharedStore.state.softYouTubeBlockingEnabled = true
        SharedStore.state.facebookSelectionData = try selected("facebook-off")
        SharedStore.state.realtimeShieldEnabled = false
        PauseOnlyApps.selections = ["tiktok": try selected("tiktok"), "snapchat": try selected("youtube-original")]
        let legacy = Dictionary(uniqueKeysWithValues: IOSPauseCoordinator.legacyApplications(SharedStore.state).map { ($0.token, $0) })
        assert(Set(legacy.keys) == ["youtube-original", "instagram-original", "tiktok"], "Switched-off services aren't added")
        assert(legacy["instagram-original"] == .init(token: "instagram-original", shortVideos: false))
        assert(legacy["tiktok"] == .init(token: "tiktok", whole: true))
        assert(legacy["youtube-original"] == .init(token: "youtube-original", whole: true), "The stricter rule wins")
        SharedStore.state.realtimeFacebookBlockingEnabled = true
        assert(IOSPauseCoordinator.legacyApplications(SharedStore.state).contains(.init(token: "facebook-off", stories: false)))
        GroupedApps.isEnabled = true
        assert(IOSPauseCoordinator.legacyApplications(SharedStore.state).isEmpty, "Only once")

        // Closed during recording too: only a pause opens it.
        reset()
        GroupedApps.isEnabled = true
        GroupedApps.usesAppSettings = true
        GroupedApps.data = try JSONEncoder().encode(group)
        let whole: Set<String> = [group.applicationTokens.sorted()[0]]
        GroupedApps.wholeTokens = whole
        SharedStore.state.broadcastActive = true
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield("group") == whole, "Recording opens only the other apps")
        Bundle.main.bundleIdentifier = "test.Slowth.Broadcast"
        try IOSPauseCoordinator.beginRecordingGrace()
        ManagedSettingsApplier.clear(surface: .apps)
        assert(shield("group") == whole, "The recorder's clears and grace leave it shielded")
        advance(10)
        try IOSPauseCoordinator.requestRest(target: "apps")
        ManagedSettingsApplier.apply(surface: .apps, selection: group)
        assert(shield("group") == group.applicationTokens)
        advance(10)
        try IOSPauseCoordinator.advanceRests()
        assert(shield("group") == whole, "A finished rest opens only the other apps")
        advance(10)
        try IOSPauseCoordinator.startApplication(target: "apps", id: "whole")
        assert(shield("group") == nil, "A pause opens the whole list")
        ManagedSettingsApplier.clear(surface: .apps)
        try IOSPauseCoordinator.refreshGroupedContentSettings()
        assert(shield("group") == nil)
        try IOSPauseCoordinator.finish(id: "whole")
        assert(shield("group")?.isSuperset(of: whole) == true, "The end of the pause closes it again")
        ManagedSettingsApplier.clear(surface: .apps)
        assert(shield("group") == whole)
        SharedStore.state.realtimeShieldEnabled = false
        ManagedSettingsApplier.clear(surface: .apps)
        assert(shield("group") == nil, "Turned-off protection blocks nothing")
        SharedStore.state.realtimeShieldEnabled = true
        SharedStore.state.broadcastActive = false
        ManagedSettingsApplier.apply(surface: .apps, selection: group)
        assert(shield("group") == group.applicationTokens)

        // The recorder died without a callback while selected apps were open.
        for usesSettings in [true, false] {
            reset()
            GroupedApps.isEnabled = true
            GroupedApps.usesAppSettings = usesSettings
            GroupedApps.data = try JSONEncoder().encode(group)
            BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
            BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
            ManagedSettingsApplier.clear(surface: .apps)
            assert(shield("group") == nil)
            func minuteOfUse() { BlockingCoordinator.usageThreshold(.init("any"), activity: .init("recordingWatch.v1.any")) }
            RecordingWatchMonitoring.armed = false
            RecordingHealthStore.liveness = .alive
            minuteOfUse()
            assert(RecordingWatchMonitoring.armed && shield("group") == nil, "A live recording keeps being watched")
            RecordingWatchMonitoring.armed = false
            RecordingHealthStore.liveness = nil
            minuteOfUse()
            assert(RecordingWatchMonitoring.armed && shield("group") == nil, "Unreadable storage proves nothing")
            // Stopped, but killed before it restored the shields.
            SharedStore.state.broadcastActive = false
            RecordingHealthStore.liveness = .stopped
            minuteOfUse()
            assert(shield("group") == group.applicationTokens)
            SharedStore.state.broadcastActive = true
            ManagedSettingsApplier.clear(surface: .apps)
            RecordingWatchMonitoring.armed = false
            BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
            assert(RecordingWatchMonitoring.armed && shield("group") == nil, "An edited list is watched too")
            CoordinatorTestEnvironment.foreground = true
            RecordingHealthStore.liveness = .dead
            minuteOfUse()
            assert(!CoordinatorTestEnvironment.foreground)
            assert(!RecordingWatchMonitoring.armed)
            assert(shield("group") == group.applicationTokens, "A dead recording must not leave apps open")
            RecordingHealthStore.liveness = .alive
        }
        // No room for the backup: the pause still starts and ends.
        reset()
        SharedStore.state.broadcastActive = false
        DeviceActivityCenter.schedules = [:]
        for index in 0..<19 { DeviceActivityCenter.schedules["other-\(index)"] =
            DeviceActivitySchedule(intervalStart: .init(), intervalEnd: .init(), repeats: true) }
        try IOSPauseCoordinator.startApplication(target: "youtube", id: "no-backup")
        assert(shield("youtube") == nil && DeviceActivityCenter.monitored.count == 20)
        advance(180)
        // The only end there will be: protect even if storage can't be read.
        let readable = CoordinatorTestEnvironment.databaseURL
        CoordinatorTestEnvironment.databaseURL = root.appendingPathComponent("missing/state.sqlite")
        assert(IOSPauseCoordinator.intervalEnded(.init("slowth.pause.no-backup")) == .failedClosed)
        assert(shield("youtube") == ["youtube-original"])
        CoordinatorTestEnvironment.databaseURL = readable
        IOSPauseCoordinator.intervalEnded(.init("slowth.pause.no-backup"))
        assert(shield("youtube") == ["youtube-original"] && DeviceActivityCenter.monitored.count == 19)
        DeviceActivityCenter.schedules = [:]
        print("PASS: an early, shifted or lost end callback restores protection with Slowth closed")

        #if DEBUG
        // Debug blocking override: one clock for the window and the pause ledger.
        DebugBlockingOverride.now = { Date(timeIntervalSince1970: CoordinatorTestEnvironment.now.wall) }
        func ledger() throws -> Data { try encoder.encode(IOSPauseCoordinator.presentationSnapshot()) }
        func category() -> Set<String>? {
            guard case let .specific(tokens)? = ManagedSettingsStore(named: .init("RealtimeShield.group")).shield.applicationCategories else { return nil }
            return tokens
        }
        func protectedGroup(recording: Bool = false) throws {
            reset()
            GroupedApps.isEnabled = true
            GroupedApps.usesAppSettings = true
            GroupedApps.data = try JSONEncoder().encode(FamilyActivitySelection(
                applicationTokens: group.applicationTokens, categoryTokens: ["social"]))
            SharedStore.state.broadcastActive = recording
            SharedStore.state.isStrictModeActive = true
            SharedStore.pausesAllowedInStrictMode = false
            DeviceActivityCenter.schedules = [:]
            BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        }
        func everyWriter() {
            BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
            BlockingCoordinator.hostClosed(facebookSupported: true, xSupported: true)
            BlockingCoordinator.enforceAtRest(SharedStore.state, facebookSupported: true, xSupported: true)
            BlockingCoordinator.settingsChanged(.recordingProtection, enabled: true, facebookSupported: true, xSupported: true)
            for target in IOSPauseCoordinator.apps {
                _ = IOSPauseCoordinator.intercept(target: target, requested: group)
            }
            try? IOSPauseCoordinator.refreshGroupedContentSettings()
            if let session = GroupedApps.softSession {
                for event in session.events.keys {
                    _ = try? IOSPauseCoordinator.groupedSoftThreshold(generation: session.generation, event: event)
                }
            }
        }
        func open() -> Bool {
            ManagedSettingsStore.stores.values.allSatisfy { $0.applications == nil && $0.applicationCategories == nil }
        }
        let callback = DebugBlockingOverride.activity

        try protectedGroup()
        assert(!DebugBlockingOverride.isActive, "Off by default")
        assert(shield("group") == group.applicationTokens && category() == ["social"])
        DebugMode.isEnabled = false
        expectFailure { try DebugBlockingOverride.begin() }
        assert(!open() && !DebugBlockingOverride.isActive)
        DebugMode.isEnabled = true
        let ledgerBefore = try ledger()
        try DebugBlockingOverride.begin()
        assert(open(), "Strict mode must not keep a shield")
        try check(ledger() == ledgerBefore)
        everyWriter()
        Bundle.main.bundleIdentifier = "test.Slowth.Broadcast"
        everyWriter()
        Bundle.main.bundleIdentifier = "test.Slowth"
        assert(open(), "No process may shield again")
        IOSPauseCoordinator.callback(callback)
        assert(open() && DebugBlockingOverride.isActive, "The interval start callback is not the end")
        try DebugBlockingOverride.end()
        assert(shield("group") == group.applicationTokens && category() == ["social"])
        assert(SharedStore.state.isStrictModeActive && !SharedStore.pausesAllowedInStrictMode)
        assert(!DeviceActivityCenter.monitored.contains(callback.rawValue))

        // Expiry with Slowth closed: only the system callback runs.
        try DebugBlockingOverride.begin()
        assert(DeviceActivityCenter.monitored.contains(callback.rawValue))
        CoordinatorTestEnvironment.inExtension = true
        advance(DebugBlockingOverride.duration - 61)
        IOSPauseCoordinator.callback(callback)
        assert(open() && DebugBlockingOverride.isActive)
        advance(61)
        assert(!DebugBlockingOverride.isActive)
        IOSPauseCoordinator.callback(callback)
        assert(shield("group") == group.applicationTokens && category() == ["social"])
        IOSPauseCoordinator.callback(callback)
        assert(shield("group") == group.applicationTokens)

        // A clock moved back ends the window; a failed monitor never opens anything.
        try protectedGroup()
        try DebugBlockingOverride.begin()
        CoordinatorTestEnvironment.now.wall -= 60
        assert(!DebugBlockingOverride.isActive)
        try DebugBlockingOverride.end()
        for index in 0..<20 { DeviceActivityCenter.schedules["other-\(index)"] =
            DeviceActivitySchedule(intervalStart: .init(), intervalEnd: .init(), repeats: true) }
        expectFailure { try DebugBlockingOverride.begin() }
        assert(!DebugBlockingOverride.isActive && shield("group") == group.applicationTokens)
        DeviceActivityCenter.schedules = [:]

        // Recording: detections during the window leave no rest; an older rest still applies.
        try protectedGroup(recording: true)
        try DebugBlockingOverride.begin()
        try check(IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.shortVideos]) == .suppressedByPause)
        try check(IOSPauseCoordinator.presentationSnapshot().detectionRests?["apps"] == nil)
        try DebugBlockingOverride.end()
        try IOSPauseCoordinator.requestRest(target: "apps", contentKinds: [.shortVideos])
        _ = IOSPauseCoordinator.intercept(target: "apps", requested: group)
        let restShield = shield("group")
        assert(restShield != nil)
        try DebugBlockingOverride.begin()
        everyWriter()
        assert(open())
        try DebugBlockingOverride.end()
        assert(shield("group") == restShield)

        // A running pause stays open after the override and still ends normally.
        try protectedGroup()
        SharedStore.pausesAllowedInStrictMode = true
        try IOSPauseCoordinator.startApplication(target: "apps", id: "override-pause")
        try DebugBlockingOverride.begin()
        try DebugBlockingOverride.end()
        assert(open())
        try check(IOSPauseCoordinator.presentationSnapshot().lease?.id == "override-pause")
        try IOSPauseCoordinator.finish(id: "override-pause")
        assert(shield("group") == group.applicationTokens)

        // Per-service stores and pause-only apps from older installs.
        reset()
        PauseOnlyApps.selections = ["tiktok": try selected("tiktok-app")]
        SharedStore.state.broadcastActive = false
        BlockingCoordinator.hostOpened(facebookSupported: true, xSupported: true)
        assert(shield("youtube") == ["youtube-original"] && shield("tiktok") == ["tiktok-app"])
        try DebugBlockingOverride.begin()
        everyWriter()
        assert(open())
        try DebugBlockingOverride.end()
        assert(shield("youtube") == ["youtube-original"] && shield("instagram") == ["instagram-original"]
               && shield("tiktok") == ["tiktok-app"])
        print("PASS: Debug override opens every shield path in Strict mode and restores it on end and expiry")
        #endif

    }
}
