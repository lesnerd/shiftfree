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
        // A six-row month can put the agenda below the visible list on iOS 26.
        // Week shows the saved shift without relying on offscreen accessibility nodes.
        let week = app.buttons["Week"]
        XCTAssertTrue(week.wait(for: \.isHittable, toEqual: true, timeout: 15))
        week.tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 15), app.debugDescription)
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

    private func freshApp() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ShiftFreeUITesting"]
        app.launch()
        XCTAssertTrue(app.buttons["Set up my rotation"].waitForExistence(timeout: 15))
        return app
    }

    private func capture(_ app: XCUIApplication, _ title: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = title
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // On iOS 26.5 the calendar could enter a recursive List layout loop
    // when first presented or when the available height changed on rotation.
    func testScheduleLayoutAcrossTabChangesAndRotation() {
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }
        let app = freshApp()
        let schedule = app.tabBars.buttons["Schedule"]
        let week = app.buttons["Week"]
        schedule.tap()
        XCTAssertTrue(week.wait(for: \.isHittable, toEqual: true, timeout: 10))
        device.orientation = .landscapeLeft
        XCTAssertTrue(week.wait(for: \.isHittable, toEqual: true, timeout: 10))
        device.orientation = .portrait
        XCTAssertTrue(week.wait(for: \.isHittable, toEqual: true, timeout: 10))
        app.tabBars.buttons["Home"].tap()
        schedule.tap()
        week.tap()
        XCTAssertTrue(app.buttons["Next week"].waitForExistence(timeout: 5))
        app.buttons["Year"].tap()
        XCTAssertTrue(app.buttons["Next year"].waitForExistence(timeout: 5))
        app.buttons["Month"].tap()
        XCTAssertTrue(app.buttons["Next month"].waitForExistence(timeout: 5))
    }

    func testRotationSetup() {
        let app = freshApp()
        capture(app, "Welcome")
        app.buttons["Set up my rotation"].tap()
        let picker = app.buttons["choosePattern"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 10), app.debugDescription)
        picker.tap()
        app.buttons["2 days, 2 nights, 4 off"].tap()
        capture(app, "Mixed rotation")
        app.buttons["Preview rotation"].tap()
        XCTAssertTrue(app.buttons["Add shifts"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["Share rotation"].exists)
        capture(app, "Review")
        app.buttons["Add shifts"].tap()
        let undo = app.buttons["Undo added shifts"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10), app.debugDescription)
        capture(app, "Schedule")
        app.buttons["Show dots"].tap()
        XCTAssertTrue(app.buttons["Show shift labels"].waitForExistence(timeout: 5))
        app.buttons["Show shift labels"].tap()
        undo.tap()
        let confirm = app.sheets.buttons["Undo added shifts"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5))
    }

    func testFirstRunChoices() {
        let app = freshApp()
        app.buttons["Import my schedule"].tap()
        XCTAssertTrue(app.buttons["Read roster photo"].waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        app.buttons["Estimate my paycheck"].tap()
        XCTAssertTrue(app.navigationBars["Estimate paycheck"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Preview rotation"].isEnabled)
        let rate = app.textFields["Optional"]
        rate.tap()
        rate.typeText("25")
        app.buttons["Preview rotation"].tap()
        XCTAssertTrue(app.staticTexts["Estimated gross"].waitForExistence(timeout: 15), app.debugDescription)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 10), app.debugDescription)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        app.buttons["Track my hours"].tap()
        app.buttons["Clock in"].tap()
        XCTAssertTrue(app.buttons["Clock out"].waitForExistence(timeout: 15))
    }

    func testSharedRotationAndBulkEdit() throws {
        let app = freshApp()
        app.open(try XCTUnwrap(URL(string: "shiftfree://rotation/1/DDNNOOOO/420-1140-0/1140-420-30")))
        XCTAssertTrue(app.staticTexts["Shared rotation"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["cycle-2"].firstMatch.tap()
        app.buttons["Start here"].tap()
        app.buttons["Preview rotation"].tap()
        XCTAssertTrue(app.buttons["Add shifts"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["11.50 h"].firstMatch.exists, app.debugDescription)
        app.buttons["Add shifts"].tap()
        XCTAssertTrue(app.buttons["Undo added shifts"].waitForExistence(timeout: 10))
        app.buttons["Schedule options"].tap()
        app.buttons["Edit multiple days"].tap()
        XCTAssertTrue(app.navigationBars["Edit multiple days"].waitForExistence(timeout: 10))
        capture(app, "Multiple days")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        app.buttons["Cancel"].tap()
        app.buttons["Schedule options"].tap()
        app.buttons["Rotation"].tap()
        app.buttons["Preview rotation"].tap()
        XCTAssertTrue(app.staticTexts["Skipped for shifts or leave"].waitForExistence(timeout: 10))
    }

    func testImportFirstRoster() {
        let app = freshApp()
        app.buttons["Import my schedule"].tap()
        let editor = app.textViews["Roster text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText("2030-05-18 22:00-06:00")
        let review = app.buttons["Review rows"]
        if !review.isHittable { app.swipeUp() }
        review.tap()
        let include = app.switches["Include shift"].firstMatch
        XCTAssertTrue(include.waitForExistence(timeout: 10))
        if !include.isHittable { app.swipeUp() }
        tapFormSwitch(include, expecting: "1")
        app.buttons["Add selected"].tap()
        XCTAssertTrue(app.buttons["Schedule options"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["May 2030"].exists, app.debugDescription)
    }

    func testCustomCycle() {
        let app = freshApp()
        app.buttons["Set up my rotation"].tap()
        app.buttons["choosePattern"].tap()
        app.buttons["Custom cycle"].tap()
        app.buttons["cycle-1"].firstMatch.tap()
        app.buttons["Day off"].tap()
        app.buttons["Add cycle day"].tap()
        app.buttons["Day off"].tap()
        XCTAssertTrue(app.buttons["cycle-4"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Preview rotation"].tap()
        XCTAssertTrue(app.buttons["Add shifts"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["8.00 h"].firstMatch.exists)
        app.buttons["Share rotation"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 5) || app.buttons["Copy"].firstMatch.exists, app.debugDescription)
    }
}
