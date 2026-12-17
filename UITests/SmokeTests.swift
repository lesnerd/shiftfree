import XCTest
final class SmokeTests: XCTestCase {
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
    private func tapEarningsSwitch(_ row: XCUIElement, expecting value: String) {
        // Some iOS versions expose the entire form row as a switch. Use the
        // thumb area in this English fixture, independent of the row width.
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 15))
        let inset = min(row.frame.width / 2, 44)
        row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -inset, dy: 0)).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: row)
        wait(for: [changed], timeout: 15)
    }

    func testLiveShift() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-ShiftFreeUITesting", "-LiveShiftFixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Remaining"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["Estimated gross"].exists)
        app.buttons["Settings"].tap()
        let earnings = app.switches["showHomeEarnings"]
        XCTAssertTrue(earnings.waitForExistence(timeout: 15))
        XCTAssertEqual(earnings.value as? String, "0")
        tapEarningsSwitch(earnings, expecting: "1")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Estimated gross"].waitForExistence(timeout: 15))
        app.buttons["Settings"].tap()
        XCTAssertTrue(earnings.waitForExistence(timeout: 15))
        XCTAssertEqual(earnings.value as? String, "1")
        tapEarningsSwitch(earnings, expecting: "0")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Remaining"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Estimated gross"].exists)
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
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: app.buttons["Start break"])
        wait(for: [ready], timeout: 15)
        app.buttons["Start break"].tap()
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
