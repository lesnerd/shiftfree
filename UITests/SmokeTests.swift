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
        // SwiftUI can expose the whole form row as a switch with a separate
        // interactive switch inside it. Tapping the row's center misses it.
        let control = row.switches.firstMatch
        (control.exists ? control : row).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: row)
        wait(for: [changed], timeout: 10)
    }

    func testLiveShift() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-ShiftFreeUITesting", "-LiveShiftFixture"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Remaining"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["Estimated gross"].exists)
        app.buttons["Settings"].tap()
        let earnings = app.switches["showHomeEarnings"]
        XCTAssertTrue(earnings.waitForExistence(timeout: 5))
        XCTAssertEqual(earnings.value as? String, "0")
        tapEarningsSwitch(earnings, expecting: "1")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Estimated gross"].waitForExistence(timeout: 5))
        app.buttons["Settings"].tap()
        XCTAssertTrue(earnings.waitForExistence(timeout: 5))
        XCTAssertEqual(earnings.value as? String, "1")
        tapEarningsSwitch(earnings, expecting: "0")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Remaining"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Estimated gross"].exists)
        for label in ["Start", "Now", "End", "Remaining"] {
            XCTAssertTrue(app.staticTexts[label].exists, "Missing live shift label " + label)
        }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Live shift"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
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
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: app.buttons["Start break"])
        wait(for: [ready], timeout: 5)
        app.buttons["Start break"].tap()
        XCTAssertTrue(app.buttons["End break"].waitForExistence(timeout: 5))
        app.buttons["End break"].tap()
        app.buttons["Clock out"].tap()
        app.buttons["Use actual hours"].tap()
        XCTAssertTrue(app.buttons["Clock in"].waitForExistence(timeout: 5))
    }

    func testArabicLaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ar)", "-AppleLocale", "ar_SA", "-ShiftFreeUITesting"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["الوظائف"].waitForExistence(timeout: 15))
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "Arabic schedule"; attachment.lifetime = .keepAlways; add(attachment)
    }
}
