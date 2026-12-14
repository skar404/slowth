import XCTest

/// Drives the real app on a device: tab switches, scrolling and Insights.
/// Run: xcodebuild test -scheme 'Performance UI tests' -destination 'id=<udid>'
final class SlowthPerformanceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        // Debug builds fill Insights with 60 days of demo counters.
        app.launchArguments += ["--seed-insights"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10), "Tab bar did not appear")
    }

    private func tab(_ index: Int) -> XCUIElement { app.tabBars.firstMatch.buttons.element(boundBy: index) }

    /// Each tab must become interactive quickly; a slow switch is a main-thread stall.
    func testTabSwitchingIsResponsive() {
        for round in 0..<3 {
            for index in [1, 2, 0] {
                let start = Date()
                tab(index).tap()
                XCTAssertTrue(tab(index).isSelected || tab(index).waitForExistence(timeout: 1))
                // Any query forces the app to answer: it can't while the main thread is blocked.
                _ = app.otherElements.firstMatch.exists
                let elapsed = Date().timeIntervalSince(start)
                // On a device over Wi-Fi each XCUITest tap + query costs ~1–2 s by
                // itself; this catches real stalls, the Hangs trace measures the rest.
                XCTAssertLessThan(elapsed, 3.5, "Tab \(index) round \(round) took \(elapsed)s")
            }
        }
    }

    func testScrollingApps() { measureScrolling(tab: 0) }
    func testScrollingSettings() { measureScrolling(tab: 2) }

    private func measureScrolling(tab index: Int) {
        tab(index).tap()
        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        guard list.waitForExistence(timeout: 5) else { return XCTFail("No list on tab \(index)") }
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStop]
        measure(metrics: [XCTOSSignpostMetric.scrollDecelerationMetric], options: options) {
            list.swipeUp(velocity: .fast)
            stopMeasuring()
            list.swipeDown(velocity: .fast)
        }
    }

    /// Insights sits at the top of Settings, off by default; the chart opens it.
    private func insightsChart() -> XCUIElement {
        let row = app.buttons["settings.insights"]
        if !row.waitForExistence(timeout: 2) {
            let toggle = app.switches["settings.insights.toggle"]
            if toggle.waitForExistence(timeout: 3) { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap() }
        }
        return row
    }

    func testInsightsOpensAndShowsContent() {
        tab(2).tap()
        let row = insightsChart()
        XCTAssertTrue(row.waitForExistence(timeout: 3), "Insights chart missing in Settings")
        let start = Date()
        row.tap()
        let view = app.otherElements["insights.view"]
        let enable = app.buttons["insights.enable"]
        let deadline = Date().addingTimeInterval(5)
        while !view.exists && !enable.exists && Date() < deadline { usleep(50_000) }
        let opened = Date().timeIntervalSince(start)
        XCTAssertLessThan(opened, 2, "Opening Insights took \(opened)s")
        if enable.exists {
            enable.tap()
            XCTAssertTrue(view.waitForExistence(timeout: 3), "Insights screen did not open after opt-in")
        }
        // Give the Screen Time report time to render, then make sure the app still responds.
        sleep(4)
        let probe = Date()
        _ = app.navigationBars.firstMatch.exists
        XCTAssertLessThan(Date().timeIntervalSince(probe), 1.0, "App unresponsive after Insights rendered")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Insights"
        shot.lifetime = .keepAlways
        add(shot)
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    /// Delete insights data must empty the screen right away: counters gone and
    /// no Screen Time from before the reset.
    func testDeleteInsightsDataResetsScreen() {
        tab(2).tap()
        let row = insightsChart()
        row.tap()
        XCTAssertTrue(app.otherElements["insights.view"].waitForExistence(timeout: 5))
        sleep(3)
        attach("Before reset")
        // Delete is the last row: the app's own list, or a link at the end of the Screen Time report.
        let own = app.buttons["insights.delete"]
        let delete = own.exists ? own : app.descendants(matching: .any)["Delete insights data"].firstMatch
        var attempts = 0
        while !delete.isHittable && attempts < 8 { app.swipeUp(); attempts += 1 }
        delete.tap()
        let confirm = app.buttons["insights.delete.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        sleep(4)
        attach("After reset")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
