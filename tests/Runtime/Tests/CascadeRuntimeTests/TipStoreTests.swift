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
}
