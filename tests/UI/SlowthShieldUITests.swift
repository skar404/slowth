import XCTest

/// Opens protected apps on a real device and attaches what is on screen, so a
/// person can see whether the Screen Time shield appeared. Needs apps already
/// chosen in Slowth and screen recording off.
/// Run: xcodebuild test -scheme 'Performance UI tests' -destination 'id=<udid>'
///      -only-testing:SlowthUITests/SlowthShieldUITests
final class SlowthShieldUITests: XCTestCase {
    /// Common apps across the selection: system apps and popular third-party ones.
    private let bundleIDs = [
        "com.google.ios.youtube", "com.burbn.instagram", "com.facebook.Facebook",
        "com.zhiliaoapp.musically", "com.reddit.Reddit", "ph.telegra.Telegraph",
        "net.whatsapp.WhatsApp", "com.apple.mobilenotes", "com.apple.weather",
        "com.apple.calculator", "com.apple.Maps", "com.google.Maps",
    ]

    func testProtectedAppsShowShield() {
        continueAfterFailure = true
        // Launching Slowth first re-applies protection at rest.
        let slowth = XCUIApplication()
        slowth.launch()
        XCTAssertTrue(slowth.tabBars.firstMatch.waitForExistence(timeout: 15), "Slowth did not open")
        sleep(2)
        attach(slowth, "0-Slowth")

        for (index, id) in bundleIDs.enumerated() {
            let app = XCUIApplication(bundleIdentifier: id)
            app.launch()
            sleep(4)
            attach(app, "\(index + 1)-\(id)")
            app.terminate()
        }
        // Slowth itself must stay reachable even when whole categories are shielded.
        slowth.terminate()
        slowth.launch()
        sleep(4)
        attach(slowth, "13-Slowth-again")
    }

    /// Picks whole categories in Screen Time's picker from onboarding, then
    /// opens apps from them. Needs Screen Time access and no working app list.
    func testCategoriesBlockTheirApps() {
        continueAfterFailure = true
        let slowth = XCUIApplication()
        slowth.launch()
        XCTAssertTrue(slowth.tabBars.firstMatch.waitForExistence(timeout: 15))
        let setup = slowth.buttons["welcome.setup"]
        if setup.waitForExistence(timeout: 5) { setup.tap() }
        let choose = slowth.buttons["welcome.chooseApps"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10), "No Choose apps step")
        choose.tap()
        for category in ["Social", "Entertainment"] {
            let row = slowth.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", category, category + ",")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), "No \(category) in the picker")
            // The selection circle sits at the row's leading edge.
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
            sleep(1)
        }
        attach(slowth, "1-picked")
        let add = slowth.navigationBars["Add apps"].buttons["Add"]
        XCTAssertTrue(add.isEnabled, "Add stayed disabled")
        add.tap()
        sleep(3)
        attach(slowth, "2-after-add")
        let skip = slowth.buttons["welcome.skip"]
        if skip.waitForExistence(timeout: 5) { skip.tap() }
        sleep(2)
        attach(slowth, "3-apps")
        slowth.swipeUp()
        sleep(1)
        attach(slowth, "4-apps-scrolled")
        for (index, id) in ["com.burbn.instagram", "com.facebook.Facebook", "com.zhiliaoapp.musically",
                            "com.google.ios.youtube", "com.apple.calculator", "com.apple.mobilenotes"].enumerated() {
            let app = XCUIApplication(bundleIdentifier: id)
            app.launch()
            sleep(4)
            attach(app, "\(index + 5)-\(id)")
            app.terminate()
        }
        slowth.terminate()
        slowth.launch()
        sleep(3)
        attach(slowth, "11-Slowth-again")
    }

    /// Opens Choose apps with a large list of known apps and checks it stays light.
    func testChooseAppsStaysLight() {
        let slowth = XCUIApplication()
        slowth.launch()
        XCTAssertTrue(slowth.tabBars.firstMatch.waitForExistence(timeout: 15))
        let edit = slowth.buttons["Edit apps"]
        for _ in 0..<4 where !edit.isHittable { slowth.swipeUp() }
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "No Edit apps row")
        let started = Date()
        edit.tap()
        XCTAssertTrue(slowth.navigationBars["Choose apps"].waitForExistence(timeout: 10))
        let opened = Date().timeIntervalSince(started)
        sleep(2)
        attach(slowth, "1-choose-apps")
        let rows = slowth.buttons.matching(identifier: "apps.add.known").count
        XCTAssertLessThanOrEqual(rows, 50, "Choose apps drew \(rows) app rows")
        for _ in 0..<12 { slowth.swipeUp() }
        attach(slowth, "2-choose-apps-bottom")
        let note = XCTAttachment(string: "opened in \(opened)s, app rows \(rows), hidden note \(slowth.staticTexts["apps.add.hidden"].exists)")
        note.name = "timing"
        note.lifetime = .keepAlways
        add(note)
    }

    /// Ticks one more category and checks that only the category is saved.
    func testCategoryAddsNoApps() {
        let slowth = XCUIApplication()
        slowth.launch()
        XCTAssertTrue(slowth.tabBars.firstMatch.waitForExistence(timeout: 15))
        let edit = slowth.buttons["Edit apps"]
        for _ in 0..<4 where !edit.isHittable { slowth.swipeUp() }
        edit.tap()
        let addApps = slowth.buttons["apps.add.all"]
        XCTAssertTrue(slowth.navigationBars["Choose apps"].waitForExistence(timeout: 10))
        for _ in 0..<15 where !addApps.isHittable { slowth.swipeUp() }
        addApps.tap()
        let row = slowth.buttons.matching(NSPredicate(format: "label == 'Games' OR label BEGINSWITH 'Games,'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No Games in the picker")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        sleep(1)
        attach(slowth, "1-games-ticked")
        slowth.navigationBars["Add apps"].buttons["Add"].tap()
        sleep(3)
        for _ in 0..<3 { slowth.swipeUp() }
        attach(slowth, "2-after-add")
        let tree = XCTAttachment(string: slowth.debugDescription)
        tree.name = "tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    /// Opens app protection onboarding from the Apps tab and records it.
    func testOnboardingLooksLikeMockup() {
        let slowth = XCUIApplication()
        slowth.launch()
        XCTAssertTrue(slowth.tabBars.firstMatch.waitForExistence(timeout: 30))
        let setup = slowth.buttons["welcome.setup"]
        XCTAssertTrue(setup.waitForExistence(timeout: 10), "No Set up app protection")
        setup.tap()
        XCTAssertTrue(slowth.buttons["welcome.continue"].waitForExistence(timeout: 10))
        sleep(1)
        attach(slowth, "onboarding")
    }

    /// Records the top of each tab: titles stay small and inline.
    func testTabHeaders() {
        let slowth = XCUIApplication()
        slowth.launch()
        XCTAssertTrue(slowth.tabBars.firstMatch.waitForExistence(timeout: 15))
        for (index, tab) in ["Apps", "Web apps", "Settings"].enumerated() {
            slowth.tabBars.buttons[tab].tap()
            sleep(2)
            attach(slowth, "\(index + 1)-\(tab)")
        }
    }

    /// Web apps asks for one level only on the first visit; later it lives in
    /// Settings, and applying it asks first because it changes every site.
    func testWebAppsSharedLevel() {
        let slowth = XCUIApplication()
        slowth.launch()
        XCTAssertTrue(slowth.tabBars.firstMatch.waitForExistence(timeout: 15))
        slowth.tabBars.buttons["Web apps"].tap()
        sleep(2)
        let firstVisit = slowth.buttons["webapps.sharedLevel.standard"].exists
        if firstVisit { slowth.buttons["Cancel"].firstMatch.tap(); sleep(1) }
        XCTAssertFalse(slowth.buttons["webapps.sharedLevel"].exists, "The level row moved to Settings")
        attach(slowth, "1-web-apps")
        slowth.tabBars.buttons["Settings"].tap()
        let row = slowth.buttons["settings.webLevel"]
        for _ in 0..<4 where !row.isHittable { slowth.swipeUp() }
        attach(slowth, "2-settings")
        row.tap()
        let standard = slowth.buttons["webapps.sharedLevel.standard"]
        XCTAssertTrue(standard.waitForExistence(timeout: 5))
        standard.tap()
        sleep(4) // Moving down from Strict waits 3 s.
        slowth.buttons["webapps.sharedLevel.continue"].tap()
        let confirm = slowth.buttons["webapps.sharedLevel.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Applying must ask first")
        attach(slowth, "3-confirm")
        confirm.tap()
        sleep(2)
        attach(slowth, "4-settings-standard")
        XCTAssertEqual(row.value as? String, "Standard", "Settings shows the applied mode")
        row.tap()
        // Back to the mode this phone had before the test.
        let strict = slowth.buttons["webapps.sharedLevel.strict"]
        XCTAssertTrue(strict.waitForExistence(timeout: 5))
        strict.tap()
        sleep(1)
        slowth.buttons["webapps.sharedLevel.continue"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        sleep(2)
        XCTAssertEqual(row.value as? String, "Strict")
        slowth.tabBars.buttons["Web apps"].tap()
        sleep(1)
        attach(slowth, "5-web-apps-strict")
    }

    /// The first softer change waits 3 s; the next one within 30 s doesn't.
    /// Ends on Strict, the mode this phone uses.
    func testSofteningWindow() {
        let slowth = XCUIApplication()
        slowth.launch()
        XCTAssertTrue(slowth.tabBars.firstMatch.waitForExistence(timeout: 15))
        slowth.tabBars.buttons["Settings"].tap()
        let row = slowth.buttons["settings.webLevel"]
        for _ in 0..<4 where !row.isHittable { slowth.swipeUp() }
        let next = slowth.buttons["webapps.sharedLevel.continue"]
        let confirm = slowth.buttons["webapps.sharedLevel.confirm"].firstMatch
        func choose(_ level: String) {
            row.tap()
            let option = slowth.buttons["webapps.sharedLevel." + level]
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
        }
        func apply() {
            next.tap()
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            confirm.tap()
            sleep(2)
        }
        choose("standard")
        sleep(1)
        attach(slowth, "1-first-wait")
        XCTAssertFalse(next.isEnabled, "The first softer change waits")
        XCTAssertTrue(next.label.contains("2") || next.label.contains("3"), "Waits about 3 s, label: \(next.label)")
        sleep(3)
        XCTAssertTrue(next.isEnabled, "3 s is enough")
        apply()
        XCTAssertEqual(row.value as? String, "Standard")
        choose("strict")
        apply()
        choose("standard")
        sleep(1)
        attach(slowth, "2-no-wait")
        XCTAssertTrue(next.isEnabled, "Within 30 s the next softer change doesn't wait")
        apply()
        XCTAssertEqual(row.value as? String, "Standard")
        choose("strict")
        apply()
        XCTAssertEqual(row.value as? String, "Strict")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
