import XCTest
@testable import CascadeRuntime

final class TipStoreTests: XCTestCase {
    private func entry(_ id: UInt64, _ product: TipStore.TipProductID, day: Double) -> TipStore.TipHistoryEntry {
        .init(id: id, productID: product.rawValue, date: Date(timeIntervalSince1970: 1_780_315_200 + day * 86_400))
    }

    /// A relaunch: nothing is bought and no view asks for the history.
    @MainActor
    func testPastTipsAppearAfterRelaunchWithoutANewPurchase() async throws {
        let old = entry(1, .coffee, day: 0), recent = entry(2, .beans, day: 5)
        let store = TipStore(fetchHistory: { [old, recent] })
        for _ in 0..<200 where store.history.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(store.history, [recent, old])
    }

    @MainActor
    func testNoTipsMeansEmptyHistory() async throws {
        let loaded = expectation(description: "history read at launch")
        let store = TipStore(fetchHistory: { loaded.fulfill(); return [] })
        await fulfillment(of: [loaded], timeout: 2)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(store.history.isEmpty)
    }

    /// The launch load finishes after the one a purchase started: the newer result stays.
    @MainActor
    func testSlowLaunchLoadDoesNotOverwriteNewerHistory() async throws {
        let old = entry(1, .coffee, day: 0), bought = entry(2, .beans, day: 5)
        let launchStarted = expectation(description: "launch load started")
        var calls = 0
        var finishLaunchLoad: CheckedContinuation<Void, Never>?
        let store = TipStore(fetchHistory: {
            calls += 1
            guard calls == 1 else { return [old, bought] }
            await withCheckedContinuation { finishLaunchLoad = $0; launchStarted.fulfill() }
            return [old]
        })
        await fulfillment(of: [launchStarted], timeout: 2)
        // Without a launch load the call below would wait forever; fail instead.
        let finish = try XCTUnwrap(finishLaunchLoad)
        await store.loadHistory()
        XCTAssertEqual(store.history, [bought, old])
        finish.resume()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(store.history, [bought, old])
        XCTAssertFalse(store.isLoadingHistory)
    }
}
