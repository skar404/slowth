import XCTest

/// Pages must scroll when the drag starts on a Screen Time report, which another
/// process draws: it used to keep the drag, so Insights got stuck once data appeared.
/// Runs on a real device with the user's own data (no demo seeding, nothing deleted).
/// Needs Insights on, Screen Time access and Slowth in English.
/// Run: xcodebuild test -scheme 'Performance UI tests' -destination 'id=<udid>'
///      -only-testing:SlowthUITests/SlowthInsightsScrollUITests
final class SlowthInsightsScrollUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10), "Tab bar did not appear")
        app.tabBars.firstMatch.buttons.element(boundBy: 2).tap()
        XCTAssertTrue(app.buttons["settings.insights"].waitForExistence(timeout: 5), "Insights is off")
    }

    /// Waits for text only the report has: while it loads, an empty page scrolls anyway.
    private func waitForReport(_ text: String) {
        let drawn = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH[c] %@", text)).firstMatch
        XCTAssertTrue(drawn.waitForExistence(timeout: 120), "The report was not drawn")
        sleep(2)
    }

    private func drag(from start: CGFloat, to end: CGFloat) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
            .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end)))
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testInsightsScrollsToItsEnd() {
        app.buttons["settings.insights"].tap()
        let opened = Date()
        usleep(1_500_000)
        shoot("1-loading")
        waitForReport("Days since you started")
        // Used to take a minute: iOS holds back a report asked for after the Settings chart.
        XCTAssertLessThan(Date().timeIntervalSince(opened), 20, "The report loaded too slowly")
        shoot("2-report")
        for _ in 0..<4 { drag(from: 0.7, to: 0.25) }
        sleep(1)
        shoot("3-scrolled")
        let footer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Sites count Safari")).firstMatch
        XCTAssertTrue(footer.exists, "The end of the report was not reached")
        XCTAssertLessThanOrEqual(footer.frame.maxY, app.tabBars.firstMatch.frame.minY + 1, "The end is hidden by the tab bar")
    }

    /// Going in and out quickly, and leaving the app, must not bring the long loading back.
    func testQuickReentryKeepsTheReport() {
        continueAfterFailure = true
        let details = app.buttons["settings.insights"]
        let header = app.descendants(matching: .any)["insights.view"].firstMatch.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Days since you started")).firstMatch
        func openAndCheck(_ name: String) {
            details.tap()
            let shown = header.waitForExistence(timeout: 8)
            sleep(1)
            shoot(name)
            XCTAssertTrue(shown && header.isHittable, "\(name): still loading")
        }
        func back() {
            let button = app.buttons["insights.back"]
            button.tap()
            // A tap while the button is still animating in can be ignored, as by any bar button.
            if !button.waitForNonExistence(timeout: 1) {
                button.tap()
                XCTAssertTrue(button.waitForNonExistence(timeout: 3), "Back did not close Insights")
            }
        }

        for (round, pause) in [0, 200_000, 600_000, 1_000_000, 0, 600_000].enumerated() {
            for _ in 0..<3 {
                details.tap(); usleep(UInt32(pause))
                back(); usleep(UInt32(pause))
            }
            openAndCheck("\(round + 1)-after-quick-\(pause / 1000)ms")
            back()
        }
        // Leaving the app with the report open, then in the middle of opening it.
        for wait in [2, 0] {
            details.tap()
            sleep(UInt32(wait))
            XCUIDevice.shared.press(.home)
            sleep(3)
            app.activate()
            sleep(2)
            shoot("9-after-background-\(wait)s")
            XCTAssertTrue(header.exists && header.isHittable, "Loading again after leaving the app, \(wait) s after opening")
            back()
        }
    }

    /// Delete must ask first. Never confirm: this is the user's data.
    func testDeleteAsks() {
        app.buttons["settings.insights"].tap()
        let gear = app.buttons["insights.settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 5))
        gear.tap()
        let delete = app.buttons["insights.settings.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let asked = app.buttons["insights.delete.confirm"].firstMatch.waitForExistence(timeout: 5)
        shoot("4-delete-asks")
        app.terminate()
        XCTAssertTrue(asked, "Delete did not ask")
    }

    func testDraggingTheChartScrollsSettings() {
        waitForReport("Total screen time")
        let details = app.buttons["settings.insights"]
        let before = details.frame.minY
        shoot("1-settings")
        drag(from: 0.36, to: 0.18)
        shoot("2-settings-scrolled")
        XCTAssertTrue(!details.exists || details.frame.minY < before - 50, "Dragging the chart did not scroll Settings")
    }
}
