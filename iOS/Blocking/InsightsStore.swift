#if os(iOS) || PAUSE_TESTS
import Foundation
import SQLite3

/// Opt-in, on-device progress counters ("Insights").
///
/// Several processes count at once (the host, the recording extension, the
/// Shield action and the Safari/web-app extension), so counts live in one
/// SQLite row guarded by BEGIN IMMEDIATE instead of read-modify-write
/// UserDefaults. Nothing here is ever sent off the device, and nothing here
/// shares state with the pause ledger: erasing Insights never touches leaves.
enum InsightsKey {
    static let enabled = "insights.enabled"
    static let startedAt = "insights.startedAt"
    static let offerHandled = "insights.offerHandled"
    static let firstLaunchAt = "app.firstLaunchAt"
    static let siteSnapshot = "insights.siteSnapshot"
    static let screenTimeSince = "insights.screenTimeSince"
}

enum InsightsMetric {
    static let rest = "rest"
    static let pause = "pause"
    static let stoppedApps = ["youtube", "instagram", "facebook", "x"]
    static let sites = ["youtube", "instagram", "facebook", "x", "tiktok"]

    enum WebKind: String, CaseIterable {
        case shortsHidden = "shorts"
        case feedHidden = "feed"
        case redirect
        case blockedAttempt = "blocked"
    }

    static func stopped(_ app: String) -> String { "stop." + app }
    static func web(_ site: String, _ kind: WebKind) -> String { "web.\(site).\(kind.rawValue)" }
    static func webAppSeconds(_ service: String) -> String { "webapp.\(service).seconds" }

    /// Accepts only metric names this build can produce. Input from the web
    /// extension is untrusted page-adjacent data and must not grow the ledger.
    static func isValid(_ metric: String) -> Bool {
        if metric == rest || metric == pause { return true }
        let parts = metric.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        switch parts.first {
        case "stop": return parts.count == 2 && stoppedApps.contains(parts[1])
        case "web": return parts.count == 3 && sites.contains(parts[1]) && WebKind(rawValue: parts[2]) != nil
        case "webapp":
            return parts.count == 3 && parts[2] == "seconds" && (1...32).contains(parts[1].count) &&
                parts[1].allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
        default: return false
        }
    }
}

enum InsightsDay {
    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(_ key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

struct InsightsLedger: Codable, Equatable {
    static let retentionDays = 120
    static let maxPerCall = 100_000

    var version = 1
    /// Day key (`yyyy-MM-dd`, local calendar at the time of the event) → metric → count.
    var days: [String: [String: Int]] = [:]

    mutating func add(_ metric: String, count: Int, day: String) {
        guard count != 0, InsightsMetric.isValid(metric) else { return }
        let bounded = max(-Self.maxPerCall, min(Self.maxPerCall, count))
        var bucket = days[day] ?? [:]
        let value = max(0, bucket[metric, default: 0] + bounded)
        bucket[metric] = value == 0 ? nil : value
        days[day] = bucket.isEmpty ? nil : bucket
    }

    mutating func prune(now: Date, calendar: Calendar = .current) {
        guard let cutoff = calendar.date(byAdding: .day, value: -(Self.retentionDays - 1),
                                         to: calendar.startOfDay(for: now)) else { return }
        let oldest = InsightsDay.key(cutoff, calendar: calendar)
        days = days.filter { $0.key >= oldest }
    }

    func total(_ metric: String, days keys: Set<String>) -> Int {
        keys.reduce(0) { $0 + (days[$1]?[metric] ?? 0) }
    }

    func total(where match: (String) -> Bool, days keys: Set<String>) -> Int {
        keys.reduce(0) { sum, key in
            sum + (days[key] ?? [:]).filter { match($0.key) }.values.reduce(0, +)
        }
    }
}

final class InsightsDatabase {
    let url: URL
    init(url: URL) { self.url = url }

    func transaction<T>(_ edit: (inout InsightsLedger) throws -> T) throws -> T {
        // Share the host's background-assertion bookkeeping: an App Group SQLite
        // lock held across suspension gets the host terminated.
        let access = try IOSPauseDatabase.beginHostAccess?() ?? IOSPauseDatabaseAccess()
        defer { access.finish() }
        try access.start()
        var connection: OpaquePointer?
        guard sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let db = connection else {
            if let connection { sqlite3_close(connection) }; throw IOSPauseError.storage
        }
        defer { access.close(db) }
        try access.attach(db)
        sqlite3_busy_timeout(db, 1000)
        func execute(_ sql: String) throws {
            try access.check()
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw IOSPauseError.storage }
        }
        try execute("CREATE TABLE IF NOT EXISTS insights (id INTEGER PRIMARY KEY CHECK(id=1), value BLOB NOT NULL)")
        try execute("BEGIN IMMEDIATE")
        do {
            var query: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT value FROM insights WHERE id=1", -1, &query, nil) == SQLITE_OK else { throw IOSPauseError.storage }
            var old: Data?
            let step = sqlite3_step(query)
            if step == SQLITE_ROW, let bytes = sqlite3_column_blob(query, 0) {
                old = Data(bytes: bytes, count: Int(sqlite3_column_bytes(query, 0)))
            }
            sqlite3_finalize(query)
            guard step == SQLITE_ROW || step == SQLITE_DONE else { throw IOSPauseError.storage }
            // A corrupt or future record is replaced: these are best-effort counts.
            var ledger = old.flatMap { try? JSONDecoder().decode(InsightsLedger.self, from: $0) } ?? InsightsLedger()
            if ledger.version != 1 { ledger = InsightsLedger() }
            let result = try edit(&ledger)
            try access.check()
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(ledger)
            if data != old {
                var insert: OpaquePointer?
                guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO insights(id,value) VALUES(1,?)", -1, &insert, nil) == SQLITE_OK else { throw IOSPauseError.storage }
                defer { sqlite3_finalize(insert) }
                let bound = data.withUnsafeBytes { ptr in
                    sqlite3_bind_blob(insert, 1, ptr.baseAddress, Int32(ptr.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                }
                guard bound == SQLITE_OK, sqlite3_step(insert) == SQLITE_DONE else { throw IOSPauseError.storage }
            }
            try execute("COMMIT")
            return result
        } catch {
            sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    func read() throws -> InsightsLedger {
        guard FileManager.default.fileExists(atPath: url.path) else { return InsightsLedger() }
        let access = try IOSPauseDatabase.beginHostAccess?() ?? IOSPauseDatabaseAccess()
        defer { access.finish() }
        try access.start()
        var connection: OpaquePointer?
        guard sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let db = connection else {
            if let connection { sqlite3_close(connection) }; throw IOSPauseError.storage
        }
        defer { access.close(db) }
        try access.attach(db)
        sqlite3_busy_timeout(db, 1000)
        var query: OpaquePointer?
        // No table yet (first writer still creating it) is an empty ledger.
        guard sqlite3_prepare_v2(db, "SELECT value FROM insights WHERE id=1", -1, &query, nil) == SQLITE_OK else { return InsightsLedger() }
        defer { sqlite3_finalize(query) }
        guard sqlite3_step(query) == SQLITE_ROW, let bytes = sqlite3_column_blob(query, 0) else { return InsightsLedger() }
        let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(query, 0)))
        guard let ledger = try? JSONDecoder().decode(InsightsLedger.self, from: data), ledger.version == 1 else { return InsightsLedger() }
        return ledger
    }
}

enum Insights {
    #if PAUSE_TESTS
    static var testDirectory: URL?
    #endif

    private static var defaults: UserDefaults { AppGroup.defaults }

    static var isEnabled: Bool { defaults.bool(forKey: InsightsKey.enabled) }
    static var startedAt: Date? {
        let value = defaults.double(forKey: InsightsKey.startedAt)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }
    static var offerHandled: Bool { defaults.bool(forKey: InsightsKey.offerHandled) }
    /// Screen Time from before this date stays hidden: set when the data is deleted
    /// while Insights stays on. Turning Insights on clears it, so the report shows
    /// the two weeks before, as on the first time.
    static var screenTimeSince: Date? {
        let value = defaults.double(forKey: InsightsKey.screenTimeSince)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }
    static var firstLaunchAt: Date? {
        let value = defaults.double(forKey: InsightsKey.firstLaunchAt)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }

    static func database() throws -> InsightsDatabase {
        #if PAUSE_TESTS
        if let testDirectory { return InsightsDatabase(url: testDirectory.appendingPathComponent("insights.sqlite")) }
        #endif
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier) else { throw IOSPauseError.storage }
        let folder = root.appendingPathComponent("Insights", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return InsightsDatabase(url: folder.appendingPathComponent("insights.sqlite"))
    }

    /// Best-effort: a failed count must never affect blocking.
    static func record(_ metric: String, count: Int = 1, at date: Date = Date()) {
        record([metric: count], at: date)
    }

    /// Serial, so writes from one process never contend with each other.
    private static let writeQueue = DispatchQueue(label: "slowth.insights.write", qos: .utility)

    static func record(_ batch: [String: Int], at date: Date = Date()) {
        guard isEnabled, !batch.isEmpty else { return }
        let day = InsightsDay.key(date)
        let write = {
            _ = try? database().transaction { ledger in
                for (metric, count) in batch { ledger.add(metric, count: count, day: day) }
                ledger.prune(now: date)
            }
        }
        // SQLite may wait up to a second for another process's lock: never on
        // the UI thread (the host's web apps call this from WebKit on main).
        // Extensions record from background threads and stay synchronous, so a
        // count isn't lost if the process is suspended right after.
        if Thread.isMainThread { writeQueue.async(execute: write) } else { write() }
    }

    #if PAUSE_TESTS
    static func waitForPendingWrites() { writeQueue.sync {} }
    #endif

    /// Read-only snapshot: takes no writer lock, so it never blocks counting.
    static func ledger() -> InsightsLedger {
        (try? database().read()) ?? InsightsLedger()
    }

    // MARK: Host-only lifecycle

    static func markFirstLaunchIfNeeded(now: Date = Date()) {
        if firstLaunchAt == nil { defaults.set(now.timeIntervalSince1970, forKey: InsightsKey.firstLaunchAt) }
    }

    static func enable(now: Date = Date()) {
        if !isEnabled { defaults.removeObject(forKey: InsightsKey.screenTimeSince) }
        if startedAt == nil { defaults.set(now.timeIntervalSince1970, forKey: InsightsKey.startedAt) }
        defaults.set(true, forKey: InsightsKey.offerHandled)
        defaults.set(true, forKey: InsightsKey.enabled)
    }

    static func disable(erasingData: Bool) {
        defaults.set(false, forKey: InsightsKey.enabled)
        if erasingData { erase() }
    }

    static func setOfferHandled() { defaults.set(true, forKey: InsightsKey.offerHandled) }

    /// Clears counts and the start date. Pause ledger, leaves and app icons are untouched.
    #if DEBUG
    /// Debug-only (launch argument `--seed-insights`): 60 days of plausible
    /// counters, so the screens and their performance can be checked on a device.
    static func seedDemoData(now: Date = Date()) {
        let start = Calendar.current.date(byAdding: .day, value: -59, to: now) ?? now
        defaults.set(start.timeIntervalSince1970, forKey: InsightsKey.startedAt)
        defaults.set(true, forKey: InsightsKey.offerHandled)
        defaults.set(true, forKey: InsightsKey.enabled)
        _ = try? database().transaction { ledger in
            ledger = InsightsLedger()
            for offset in 0..<60 {
                guard let date = Calendar.current.date(byAdding: .day, value: -offset, to: now) else { continue }
                let day = InsightsDay.key(date)
                let fade = max(1, 60 - offset) / 6 + 1   // older days were heavier
                ledger.add(InsightsMetric.stopped("youtube"), count: 2 + fade + offset % 3, day: day)
                ledger.add(InsightsMetric.stopped("instagram"), count: 1 + fade / 2 + offset % 4, day: day)
                ledger.add(InsightsMetric.rest, count: offset % 3, day: day)
                ledger.add(InsightsMetric.pause, count: offset % 4 == 0 ? 2 : 1, day: day)
                ledger.add(InsightsMetric.web("youtube", .shortsHidden), count: 5 + offset % 7, day: day)
                ledger.add(InsightsMetric.web("instagram", .feedHidden), count: 1 + offset % 2, day: day)
                ledger.add(InsightsMetric.web("tiktok", .blockedAttempt), count: offset % 5 == 0 ? 1 : 0, day: day)
                ledger.add(InsightsMetric.webAppSeconds("youtube"), count: 600 + 37 * (offset % 11), day: day)
            }
        }
    }
    #endif

    static func erase(now: Date = Date()) {
        _ = try? database().transaction { $0 = InsightsLedger() }
        defaults.removeObject(forKey: InsightsKey.siteSnapshot)
        defaults.set(now.timeIntervalSince1970, forKey: InsightsKey.screenTimeSince)
        if isEnabled {
            defaults.set(now.timeIntervalSince1970, forKey: InsightsKey.startedAt)
        } else {
            defaults.removeObject(forKey: InsightsKey.startedAt)
        }
    }
}
#endif
