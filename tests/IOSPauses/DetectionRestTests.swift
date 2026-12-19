import Foundation

@main enum DetectionRestChecks {
    static func main() throws {
        func clock(_ seconds: Double, wall: Double = 100, boot: String = "A") -> IOSPauseClock {
            .init(wall: wall, continuous: seconds, boot: boot)
        }
        // Real-device regression: host is approved but extension reports no local grant.
        assert(IOSRestAuthorization.allows(inExtension: true, localApproved: false, sharedApproved: true))
        assert(!IOSRestAuthorization.allows(inExtension: true, localApproved: false, sharedApproved: false))
        assert(!IOSRestAuthorization.allows(inExtension: false, localApproved: false, sharedApproved: true))
        assert(IOSRestAuthorization.allows(inExtension: false, localApproved: true, sharedApproved: true))
        // Each new cycle advances one per-app daily rest step. Persisting,
        // repeated detector frames, Shield taps and reboot do not advance it.
        var progressive = IOSPauseLedger()
        let midnight: Double = 1_792_022_400
        var elapsed: Double = 100
        func progressionClock(_ t: Double, day: Double = 0, boot: String = "A") -> IOSPauseClock {
            .init(wall: midnight + day * 86400 + t, continuous: t, boot: boot)
        }
        for expected in [1, 1, 1, 1, 1, 3, 3, 3, 3, 3, 5, 5, 5, 5] {
            let now = progressionClock(elapsed)
            progressive.requestDetectionRest(target: "youtube", selection: nil, now: now,
                fromShieldAction: false, currentZone: "UTC")
            let original = progressive.detectionRests!["youtube"]!
            assert(original.effectiveDuration == Double(expected))
            let count = progressive.detectionRestProgress!["youtube"]!.count
            for fromShield in [false, true, false] {
                progressive.requestDetectionRest(target: "youtube", selection: nil, now: now,
                    fromShieldAction: fromShield, currentZone: "UTC")
                assert(progressive.detectionRests!["youtube"]!.id == original.id)
                assert(progressive.detectionRestProgress!["youtube"]!.count == count)
            }
            progressive = try JSONDecoder().decode(IOSPauseLedger.self, from: JSONEncoder().encode(progressive))
            var current = progressive.detectionRests!["youtube"]!
            current.startIfNeeded(now)
            assert(current.remaining(progressionClock(elapsed + Double(expected) - 0.01)) > 0)
            assert(current.remaining(progressionClock(elapsed + Double(expected))) == 0)
            current.startIfNeeded(progressionClock(1, boot: "B"))
            assert(current.remaining(progressionClock(1, boot: "B")) == Double(expected))
            // Continue on the new boot with the same committed duration.
            let end = progressionClock(1 + Double(expected), boot: "B")
            current.finishIfElapsed(end)
            try current.release(id: current.id, now: end, revision: progressive.revision)
            progressive.detectionRests?["youtube"] = current
            elapsed += Double(expected) + 6
        }
        progressive.requestDetectionRest(target: "instagram", selection: nil,
            now: progressionClock(elapsed), fromShieldAction: false, currentZone: "UTC")
        assert(progressive.detectionRests!["instagram"]!.effectiveDuration == 1)
        let instagramID = progressive.detectionRests!["instagram"]!.id
        // An already pending rest is retained across midnight, without a second count.
        progressive.requestDetectionRest(target: "instagram", selection: nil,
            now: progressionClock(elapsed, day: 1), fromShieldAction: true, currentZone: "UTC")
        assert(progressive.detectionRests!["instagram"]!.id == instagramID)
        progressive.requestDetectionRest(target: "youtube", selection: nil,
            now: progressionClock(elapsed, day: 1), fromShieldAction: false, currentZone: "UTC")
        assert(progressive.detectionRests!["youtube"]!.effectiveDuration == 1)
        assert(progressive.detectionRestProgress!["youtube"]!.count == 1)
        assert(progressive.detectionRestProgress!["instagram"]!.count == 1)
        // Removing/rebinding an app does not reset its daily escalation.
        progressive.invalidateBinding("youtube")
        progressive.requestDetectionRest(target: "youtube", selection: Data([9]),
            now: progressionClock(elapsed + 10, day: 1), fromShieldAction: false, currentZone: "UTC")
        assert(progressive.detectionRests!["youtube"]!.effectiveDuration == 1)
        progressive.invalidateBinding("youtube")
        progressive.requestDetectionRest(target: "youtube", selection: Data([8]),
            now: progressionClock(elapsed + 20, day: 0), fromShieldAction: false, currentZone: "UTC")
        assert(progressive.detectionRests!["youtube"]!.effectiveDuration == 1) // Clock rollback cannot reset.
        assert(progressive.detectionRestProgress!["youtube"]!.count == 3)
        assert(progressive.lease == nil && progressive.spent.isEmpty && progressive.savedLeaves == 0)
        print("PASS: per-app progressive rest, cap, daily reset, duplicates, persistence, reboot and binding changes")

        let duration = IOSDetectionRest.duration
        assert(duration == 5)
        assert(duration == Double(IOSPauseLedger.restSecondSteps.max()!))
        // Older serialized pauses obey the new cap without restarting the clock.
        for savedDuration in [nil, 1, 3, 5, 10, 15, 60] as [TimeInterval?] {
            let old = IOSDetectionRest(target: "apps", started: clock(100), durationSeconds: savedDuration)
            let decoded = try JSONDecoder().decode(IOSDetectionRest.self, from: JSONEncoder().encode(old))
            let expected = min(savedDuration ?? 5, 5)
            assert(decoded.effectiveDuration == expected)
            assert(decoded.remaining(clock(100 + expected - 0.5)) == 0.5)
            assert(decoded.remaining(clock(100 + expected)) == 0)
            assert(decoded.started?.continuous == 100)
        }
        var oldProgress = IOSPauseLedger()
        oldProgress.requestDetectionRest(target: "apps", selection: nil, now: progressionClock(100),
            fromShieldAction: false, currentZone: "UTC")
        oldProgress.detectionRestProgress?["apps"]?.count = 9
        oldProgress.invalidateBinding("apps")
        oldProgress = try JSONDecoder().decode(IOSPauseLedger.self, from: JSONEncoder().encode(oldProgress))
        oldProgress.requestDetectionRest(target: "apps", selection: nil, now: progressionClock(200),
            fromShieldAction: false, currentZone: "UTC")
        assert(oldProgress.detectionRests?["apps"]?.effectiveDuration == 3)
        var invalidWall = IOSPauseLedger()
        invalidWall.requestDetectionRest(target: "apps", selection: nil, now: clock(100, wall: .infinity),
            fromShieldAction: false, currentZone: "UTC")
        assert(invalidWall.detectionRests?["apps"]?.effectiveDuration == 5)
        print("PASS: 5-second cap for old records, persisted progression and invalid wall clock")
        // Reproduce denied kern.bootsessionuuid, as on sandboxed iOS devices.
        let fallback = IOSPauseClock.restBootIdentity(session: nil, bootTime: "100:0")
        assert(fallback == IOSPauseClock.restBootIdentity(session: nil, bootTime: "100:0"))
        // Host and extension permissions differ, but must use the same clock identity.
        let hostBoot = IOSPauseClock.restBootIdentity(session: "host-visible-uuid", bootTime: "100:0")
        assert(hostBoot == fallback)
        var crossProcessRest = IOSDetectionRest(target: "youtube")
        crossProcessRest.startIfNeeded(clock(1000, boot: hostBoot))
        crossProcessRest.finishIfElapsed(clock(1000 + duration, boot: fallback))
        assert(crossProcessRest.completed == true)
        try crossProcessRest.release(id: crossProcessRest.id, now: clock(1000 + duration, boot: fallback), revision: 0)
        assert(crossProcessRest.graceRemaining(clock(1000 + duration + 1, boot: hostBoot)) == 2)
        assert(fallback != IOSPauseClock.restBootIdentity(session: nil, bootTime: "200:0"))
        var fallbackRest = IOSDetectionRest(target: "youtube")
        fallbackRest.startIfNeeded(clock(1000, boot: fallback))
        assert(fallbackRest.remaining(clock(1001, boot: IOSPauseClock.restBootIdentity(session: nil, bootTime: "100:0"))) == duration - 1)
        assert(fallbackRest.remaining(clock(1000 + duration, boot: fallback)) == 0)
        var rest = IOSDetectionRest(target: "youtube")
        assert(rest.remaining(clock(10000)) == duration) // Legacy record awaits Shield application or host open.
        rest.startIfNeeded(clock(10000))
        rest.startIfNeeded(clock(10000 + duration / 2))
        assert(rest.remaining(clock(10000 + duration - 0.1)) > 0)
        assert(rest.remaining(clock(10000 + duration)) == 0)
        assert(rest.remaining(clock(10000 + duration / 2, wall: 999999)) == duration / 2)
        assert(rest.remaining(clock(10000 + duration / 2, wall: -999999)) == duration / 2)
        rest = try JSONDecoder().decode(IOSDetectionRest.self, from: JSONEncoder().encode(rest))
        assert(rest.remaining(clock(10000 + duration)) == 0) // Process restart / suspension.
        rest.startIfNeeded(clock(1, boot: "B"))
        assert(rest.remaining(clock(1, boot: "B")) == duration)
        do { try rest.release(id: rest.id, now: clock(duration + 0, boot: "B"), revision: 0); fatalError("Early release") } catch {}
        do { try rest.release(id: "old-cycle", now: clock(duration + 1, boot: "B"), revision: 0); fatalError("Stale release") } catch {}
        try rest.release(id: rest.id, now: clock(duration + 1, boot: "B"), revision: 0)
        do { try rest.release(id: rest.id, now: clock(duration + 2, boot: "B"), revision: 0); fatalError("Duplicate release") } catch {}
        rest.startIfNeeded(clock(duration + 3, boot: "B"))
        assert(rest.graceRemaining(clock(duration + 3, wall: 999999, boot: "B")) == 1)
        assert(rest.graceRemaining(clock(duration + 4, boot: "B")) == 0)
        assert(rest.graceRemaining(clock(1, boot: "C")) == 0)
        var startup = IOSDetectionRest.recordingGrace(target: "instagram", selection: nil,
            now: clock(2000), revision: 0)
        assert(startup.completed == true)
        assert(startup.graceRemaining(clock(2000)) == 3)
        assert(startup.graceRemaining(clock(2002.9)) > 0)
        startup = try JSONDecoder().decode(IOSDetectionRest.self, from: JSONEncoder().encode(startup))
        startup.startIfNeeded(clock(2001))
        assert(startup.graceRemaining(clock(2002, wall: 999999)) == 1)
        assert(startup.graceRemaining(clock(2003)) == 0)
        assert(startup.graceRemaining(clock(2006)) == 0)
        var routing = IOSPauseLedger()
        routing.detectionRests = ["instagram": startup]
        routing.requestDetectionRest(target: "instagram", selection: nil, now: clock(2020), fromShieldAction: true)
        assert(routing.detectionRests?["instagram"]?.id == startup.id)
        assert(routing.detectionRests?["instagram"]?.released?.continuous == 2000)
        assert(routing.detectionRests?["instagram"]?.graceRemaining(clock(2020)) == 0)
        // Only a fresh detector event may create the next cycle after grace.
        routing.requestDetectionRest(target: "instagram", selection: nil, now: clock(2021), fromShieldAction: false)
        let nextID = routing.detectionRests?["instagram"]?.id
        assert(nextID != startup.id)
        routing.detectionRests?["instagram"]?.startIfNeeded(clock(2022))
        routing.requestDetectionRest(target: "instagram", selection: nil, now: clock(2023), fromShieldAction: true)
        assert(routing.detectionRests?["instagram"]?.id == nextID)
        assert(routing.detectionRests?["instagram"]?.started?.continuous == 2022)
        var presentation = IOSRestPresentation()
        let pending = routing.detectionRests!["instagram"]!
        assert(presentation.shouldPresent(pending))
        presentation.acknowledge(pending)
        assert(!presentation.shouldPresent(pending)) // Dismissal / normal foreground refresh.
        routing.requestDetectionRest(target: "instagram", selection: nil, now: clock(2024), fromShieldAction: true)
        let requestedAgain = routing.detectionRests!["instagram"]!
        assert(presentation.shouldPresent(requestedAgain)) // Explicit Continue reopens same cycle.
        assert(requestedAgain.id == pending.id)
        assert(requestedAgain.remaining(clock(2025)) == pending.remaining(clock(2025)))
        presentation.acknowledge(requestedAgain) // Also acknowledge requests while already visible.
        assert(!presentation.shouldPresent(requestedAgain))
        // Expiry removes the rest from openRests(), but must leave its sheet open.
        let retained = presentation.refreshedRest(pending, activeRests: [])
        assert(retained.id == pending.id)
        assert(retained.remaining(clock(3000)) == 0)
        assert(retained.started?.continuous == pending.started?.continuous)
        assert(presentation.refreshedRest(pending, activeRests: [requestedAgain]).requestedOrder == requestedAgain.requestedOrder)
        let nextCycle = IOSDetectionRest(target: pending.target, started: clock(3000), durationSeconds: 10)
        assert(presentation.refreshedRest(retained, activeRests: [nextCycle]).id == nextCycle.id)
        let unrelated = IOSDetectionRest(target: "youtube", started: clock(3000))
        assert(presentation.refreshedRest(retained, activeRests: [unrelated]).id == retained.id)
        assert(!presentation.shouldPresent(requestedAgain)) // Manual dismissal still stays dismissed.
        assert(presentation.shouldPresent(IOSDetectionRest(target: "youtube")))
        var unsolicited = IOSDetectionRest(target: "youtube")
        assert(presentation.shouldPresent(unsolicited))
        presentation.acknowledge(unsolicited)
        assert(!presentation.shouldPresent(unsolicited)) // A nil request must still be remembered.
        unsolicited.requestedOrder = 2026
        assert(presentation.shouldPresent(unsolicited))
        var automatic = IOSDetectionRest(target: "instagram")
        automatic.finishIfElapsed(clock(10000))
        assert(automatic.completed != true) // No host open: no automatic completion.
        automatic.startIfNeeded(clock(10000))
        automatic.finishIfElapsed(clock(10000 + duration - 0.1))
        assert(automatic.completed != true)
        automatic.finishIfElapsed(clock(10000 + duration))
        assert(automatic.completed == true && automatic.released == nil) // Recording off: hide, no grant.
        automatic.startIfNeeded(clock(1, boot: "B"))
        assert(automatic.completed == true) // Completed rests never start again.
        try automatic.release(id: automatic.id, now: clock(10, boot: "B"), revision: 0)
        assert(automatic.graceRemaining(clock(12, boot: "B")) == 1)
        do { try automatic.release(id: automatic.id, now: clock(14, boot: "B"), revision: 0); fatalError("Extended automatic grant") } catch {}
        assert(automatic.graceRemaining(clock(13, boot: "B")) == 0)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let db = IOSPauseDatabase(url: url)
        try db.transaction { ledger in
            ledger.detectionRests = ["youtube": rest, "instagram": IOSDetectionRest(target: "instagram")]
        }
        let saved = try IOSPauseDatabase(url: url).transaction { $0 }
        assert(saved.detectionRests?["youtube"]?.id == rest.id)
        assert(saved.detectionRests?["instagram"]?.started == nil)
        assert(saved.lease == nil && saved.spent.isEmpty && saved.savedLeaves == 0)
        enum WriteFailure: Error { case injected }
        do {
            try db.transaction { ledger in
                ledger.requestDetectionRest(target: "facebook", selection: nil,
                    now: progressionClock(100), fromShieldAction: false, currentZone: "UTC")
                throw WriteFailure.injected
            }
            fatalError("Expected rollback")
        } catch WriteFailure.injected {}
        let rolledBack = try db.transaction { $0 }
        assert(rolledBack.detectionRestProgress?["facebook"] == nil)
        assert(rolledBack.detectionRests?["facebook"] == nil)
        try db.transaction { ledger in
            ledger.requestDetectionRest(target: "facebook", selection: nil,
                now: progressionClock(100), fromShieldAction: false, currentZone: "UTC")
        }
        let reopened = try IOSPauseDatabase(url: url).transaction { $0 }
        assert(reopened.detectionRestProgress?["facebook"]?.count == 1)
        assert(reopened.detectionRests?["facebook"]?.effectiveDuration == 1)
        print("Detection rest clock, persistence, independence and quota checks passed")
    }
}
