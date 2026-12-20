import XCTest
final class SmokeTests: XCTestCase {
    private func arrivalApp() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-ShiftFreeUITesting", "-ArrivalFixture"]
        app.launch()
        XCTAssertTrue(app.alerts["Clock in for this shift?"].waitForExistence(timeout: 15))
        return app
    }

    func testDepartureConfirmsClockOut() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-ShiftFreeUITesting", "-ArrivalFixture", "-DepartureFixture"]
        app.launch()
        XCTAssertTrue(app.alerts["Clock out now?"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.alerts.buttons["Snooze 10 min"].exists)
        app.alerts.buttons["Clock out"].tap()
        XCTAssertTrue(app.buttons["Clock in"].waitForExistence(timeout: 15))
    }

    func testRecoverMissedStart() {
        let app = arrivalApp()
        XCTAssertTrue(app.alerts.buttons["Use scheduled start"].exists)
        app.alerts.buttons["Cancel"].tap()
        app.buttons["Forgot to clock in?"].tap()
        XCTAssertTrue(app.navigationBars["Correct clock-in"].waitForExistence(timeout: 10))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Clock out"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Correct late clock-in"].exists)
    }

    func testArrivalRequiresConfirmation() {
        let app = arrivalApp()
        app.alerts.buttons["Clock in"].tap()
        XCTAssertTrue(app.buttons["Clock out"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["City Hospital"].exists)
        XCTAssertTrue(app.buttons["Correct late clock-in"].exists)
    }

    func testCancelArrivalAndRemoveWorkplace() {
        let app = arrivalApp()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Clock in"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Jobs"].tap()
        app.staticTexts["City Hospital"].tap()
        let remove = app.buttons["Remove location"]
        if !remove.isHittable { app.swipeUp() }
        remove.tap()
        // Removing a tall site section can leave the form scrolled into pay rules.
        app.swipeDown()
        XCTAssertTrue(app.buttons["Add location"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Remove location"].exists)
        app.buttons["Save"].tap()
        app.staticTexts["City Hospital"].tap()
        XCTAssertTrue(app.buttons["Add location"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.textFields["Location name"].exists)
    }

    func testMarkWorkplaceWithoutEnablingReminders() {
        let app = arrivalApp()
        app.alerts.buttons["Cancel"].tap()
        app.tabBars.buttons["Jobs"].tap()
        app.staticTexts["Other job"].tap()
        app.buttons["Add location"].tap()
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertFalse(done.isEnabled)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(done.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        done.tap()
        app.buttons["Save"].tap()
        app.staticTexts["Other job"].tap()
        let reminders = app.switches["Remind me when I arrive"].firstMatch
        XCTAssertTrue(reminders.waitForExistence(timeout: 10))
        XCTAssertEqual(reminders.value as? String, "0")
        let travel = app.switches["Travel time alert"].firstMatch
        if !travel.isHittable { app.swipeUp() }
        tapFormSwitch(travel, expecting: "1")
        if !app.buttons["Estimate from current location"].exists { app.swipeUp() }
        XCTAssertTrue(app.buttons["Estimate from current location"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["Save"].tap()
        app.staticTexts["Other job"].tap()
        XCTAssertTrue(travel.waitForExistence(timeout: 10))
        XCTAssertEqual(travel.value as? String, "1")
        XCTAssertEqual(reminders.value as? String, "0")
    }

    func testCreateJobShiftAndReport() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ShiftFreeUITesting"]
        app.launch()
        app.tabBars.buttons["Jobs"].tap()
        app.buttons["Add job"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 15))
        name.tap()
        name.typeText("Test hospital\n")
        let saveJob = app.buttons["Save"]
        XCTAssertTrue(saveJob.isEnabled, app.debugDescription)
        saveJob.tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 15), app.debugDescription)
        app.tabBars.buttons["Leave"].tap()
        app.buttons["Add leave"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Vacation"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Schedule"].tap()
        app.buttons["Add shift"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Reports"].tap()
        XCTAssertTrue(app.staticTexts["Estimated pay"].waitForExistence(timeout: 15))
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "English report"; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testAddPayslipFromReports() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ShiftFreeUITesting"]
        app.launch()
        app.tabBars.buttons["Jobs"].tap()
        app.buttons["Add job"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 15))
        name.tap()
        name.typeText("Test hospital\n")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Reports"].tap()
        let payslips = app.buttons["Payslips"]
        XCTAssertTrue(payslips.waitForExistence(timeout: 15), app.debugDescription)
        payslips.tap()
        app.buttons["Add payslip"].tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 15))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 15), app.debugDescription)
    }
    private func tapFormSwitch(_ control: XCUIElement, expecting value: String) {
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

    func testHomeEarningsPrivacy() {
        let app = liveShiftApp()
        XCTAssertTrue(app.staticTexts["Estimated gross"].waitForExistence(timeout: 15))
        app.buttons["Settings"].tap()
        let earnings = app.switches["showHomeEarnings"]
        XCTAssertTrue(earnings.waitForExistence(timeout: 15))
        XCTAssertEqual(earnings.value as? String, "1")
        tapFormSwitch(earnings, expecting: "0")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Remaining"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Estimated gross"].exists)
        app.buttons["Settings"].tap()
        XCTAssertTrue(earnings.waitForExistence(timeout: 15))
        XCTAssertEqual(earnings.value as? String, "0")
        tapFormSwitch(earnings, expecting: "1")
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
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended)
        let island = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        island.name = "Island"
        island.lifetime = .keepAlways
        add(island)
        if UIDevice.current.userInterfaceIdiom == .phone {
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
        XCTAssertTrue(app.tabBars.buttons["الوظائف"].waitForExistence(timeout: 15))
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "Arabic schedule"; attachment.lifetime = .keepAlways; add(attachment)
    }
}
