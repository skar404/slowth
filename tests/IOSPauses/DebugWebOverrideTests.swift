import Foundation

/// Runs the real Safari/in-app browser message handler with a stored override window.
@main enum DebugWebOverrideTests {
    static func main() throws {
        let defaults = AppGroup.defaults
        defer { defaults.removePersistentDomain(forName: AppGroup.identifier) }
        defaults.removePersistentDomain(forName: AppGroup.identifier)
        func toggles() -> [String: [String: Bool]] {
            let reply = NativeExtensionMessageHandler.handle(payload: ["action": "getState"])
            return (reply["state"] as! [String: Any])["toggles"] as! [String: [String: Bool]]
        }
        func anyRule() -> Bool { toggles().values.contains { $0.values.contains(true) } }
        _ = try SharedStore.setToggle(site: "instagram", feature: .stories, enabled: true)
        _ = try SharedStore.setStrictMode(true)
        let before = toggles(), saved = SharedStore.snapshot()
        precondition(anyRule())

        let now = Date().timeIntervalSince1970
        defaults.set([now - 10, now + 600], forKey: "debug.blockingOverride.v1")
        #if DEBUG
        precondition(!anyRule(), "Every web rule is off, Strict mode included")
        precondition(toggles().mapValues { Set($0.keys) } == before.mapValues { Set($0.keys) }, "Explicit false, not defaults")
        #else
        precondition(toggles() == before, "Release ignores a stored window")
        #endif
        precondition(SharedStore.snapshot() == saved, "Saved settings and Strict mode are untouched")

        defaults.set([now - 600, now - 1], forKey: "debug.blockingOverride.v1")
        precondition(toggles() == before, "Expired window restores the rules")
        print("PASS: web rules follow the Debug override and stay saved")
    }
}
