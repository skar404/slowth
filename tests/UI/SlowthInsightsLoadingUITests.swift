import XCTest

/// Screen Time report loading on a real device, with the user's real data (no demo
/// seeding): screenshots over time after opening Insights, and after leaving and
/// coming back quickly — the case that used to keep loading for minutes.
/// Run: xcodebuild test -scheme 'Performance UI tests' -destination 'id=<udid>'
///      -only-testing:SlowthUITests/SlowthInsightsLoadingUITests
final class SlowthInsightsLoadingUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10), "Tab bar did not appear")
    }

    private func tab(_ index: Int) -> XCUIElement { app.tabBars.firstMatch.buttons.element(boundBy: index) }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Screenshots at growing intervals, named with the seconds since `start`.
    private func watch(_ label: String, from start: Date, until seconds: Int) {
        for mark in [1, 3, 6, 10, 20, 40, 60, 90, 120] where mark <= seconds {
            let wait = start.addingTimeInterval(TimeInterval(mark)).timeIntervalSinceNow
            if wait > 0 { usleep(UInt32(wait * 1_000_000)) }
            shoot(String(format: "%@ %03ds", label, mark))
        }
    }

    func testReportLoadingAfterQuickReentry() {
        tab(2).tap()
        let details = app.buttons["settings.insights"]
        XCTAssertTrue(details.waitForExistence(timeout: 5), "Insights is off or its details row is missing")
        watch("1-settings", from: Date(), until: 20)

        // Quick in and out, as when loading hung.
        for _ in 0..<3 {
            details.tap()
            _ = app.otherElements["insights.view"].waitForExistence(timeout: 3)
            usleep(300_000)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            usleep(300_000)
        }

        details.tap()
        watch("2-details", from: Date(), until: 120)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        watch("3-settings-again", from: Date(), until: 20)

        // Switching tabs away and back.
        tab(0).tap(); usleep(500_000); tab(2).tap()
        watch("4-after-tabs", from: Date(), until: 40)
    }
}
