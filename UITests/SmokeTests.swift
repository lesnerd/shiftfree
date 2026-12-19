import XCTest
final class SmokeTests: XCTestCase {
    func testCreateJobShiftAndReport() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ShiftFreeUITesting"]
        app.launch()
        app.buttons["Jobs"].tap()
        app.buttons["Add job"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 15))
        name.tap()
        name.typeText("Test hospital\n")
        let saveJob = app.buttons["Save"]
        XCTAssertTrue(saveJob.isEnabled, app.debugDescription)
        saveJob.tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["Leave"].tap()
        app.buttons["Add leave"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Vacation"].waitForExistence(timeout: 15))
        app.buttons["Schedule"].tap()
        app.buttons["Add shift"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 15))
        app.buttons["Reports"].tap()
        let pay = app.staticTexts["Estimated pay"]
        // The folded Duo only shows the first few report rows.
        XCTAssertTrue(app.staticTexts["Earnings dashboard"].firstMatch.waitForExistence(timeout: 15))
        if !pay.exists { app.swipeUp() }
        XCTAssertTrue(pay.waitForExistence(timeout: 15))
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "English report"; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testAddPayslipFromReports() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ShiftFreeUITesting"]
        app.launch()
        app.buttons["Jobs"].tap()
        app.buttons["Add job"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 15))
        name.tap()
        name.typeText("Test hospital\n")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 15))
        app.buttons["Reports"].tap()
        let payslips = app.buttons["Payslips"]
        XCTAssertTrue(payslips.waitForExistence(timeout: 15), app.debugDescription)
        payslips.tap()
        app.buttons["Add payslip"].tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 15))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 15), app.debugDescription)
    }
    private func tapEarningsSwitch(_ control: XCUIElement, expecting value: String) {
        XCTAssertTrue(control.wait(for: \.isHittable, toEqual: true, timeout: 30))
        // SwiftUI exposes the form row and its interactive switch separately.
        let innerSwitch = control.switches.firstMatch
        (innerSwitch.exists ? innerSwitch : control).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: control)
        wait(for: [changed], timeout: 30)
    }

    private func liveShiftApp() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-ShiftFreeUITesting", "-LiveShiftFixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Remaining"].waitForExistence(timeout: 30))
        return app
    }

    func testAdaptiveShiftAndReports() {
        let app = liveShiftApp()
        XCTAssertTrue(app.buttons["Start break"].wait(for: \.isHittable, toEqual: true, timeout: 10))
        app.buttons["Schedule"].tap()
        let week = app.buttons["Week"].firstMatch
        XCTAssertTrue(week.waitForExistence(timeout: 10))
        week.tap()
        XCTAssertTrue(app.staticTexts["City Hospital"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Reports"].tap()
        let dashboard = app.staticTexts["Earnings dashboard"].firstMatch
        XCTAssertTrue(dashboard.waitForExistence(timeout: 10))
        dashboard.tap()
        XCTAssertTrue(app.buttons["Net"].firstMatch.waitForExistence(timeout: 15))
        app.buttons["Schedule"].tap()
        XCTAssertTrue(week.wait(for: \.isSelected, toEqual: true, timeout: 10))
    }

    func testHomeEarningsPrivacy() {
        let app = liveShiftApp()
        XCTAssertTrue(app.staticTexts["Estimated gross"].waitForExistence(timeout: 15))
        app.buttons["Settings"].tap()
        let earnings = app.switches["showHomeEarnings"]
        XCTAssertTrue(earnings.waitForExistence(timeout: 15))
        XCTAssertEqual(earnings.value as? String, "1")
        tapEarningsSwitch(earnings, expecting: "0")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Remaining"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Estimated gross"].exists)
        app.buttons["Settings"].tap()
        XCTAssertTrue(earnings.waitForExistence(timeout: 15))
        XCTAssertEqual(earnings.value as? String, "0")
        tapEarningsSwitch(earnings, expecting: "1")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Estimated gross"].waitForExistence(timeout: 15))
    }

    func testLiveShift() {
        let app = liveShiftApp()
        for label in ["Start", "Now", "End", "Remaining"] {
            XCTAssertTrue(app.staticTexts[label].exists, "Missing live shift label " + label)
        }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Live shift"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCUIDevice.shared.press(.home)
        // On the Duo, Home can leave the current window active.
        let switchApps = !app.wait(for: .runningBackground, timeout: 3) && app.state == .runningForeground
        if switchApps {
            XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
        }
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended)
        let island = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        island.name = "Island"
        island.lifetime = .keepAlways
        add(island)
        if !switchApps && UIDevice.current.userInterfaceIdiom == .phone {
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.038)).press(forDuration: 1.1)
            let expanded = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            expanded.name = "Expanded"
            expanded.lifetime = .keepAlways
            add(expanded)
        }
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        let startBreak = app.buttons["Start break"]
        if !startBreak.isHittable { app.swipeUp() }
        XCTAssertTrue(startBreak.wait(for: \.isHittable, toEqual: true, timeout: 30))
        startBreak.tap()
        XCTAssertTrue(app.buttons["End break"].waitForExistence(timeout: 15))
        app.buttons["End break"].tap()
        app.buttons["Clock out"].tap()
        app.buttons["Use actual hours"].tap()
        XCTAssertTrue(app.buttons["Clock in"].waitForExistence(timeout: 15))
    }

    func testArabicLaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ar)", "-AppleLocale", "ar_SA", "-ShiftFreeUITesting"]
        app.launch()
        XCTAssertTrue(app.buttons["الوظائف"].waitForExistence(timeout: 15))
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "Arabic schedule"; attachment.lifetime = .keepAlways; add(attachment)
    }
}
