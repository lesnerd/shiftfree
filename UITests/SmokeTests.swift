import XCTest
final class SmokeTests: XCTestCase {
    func testCreateJobShiftAndReport() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ShiftFreeUITesting"]
        app.launch()
        app.tabBars.buttons["Jobs"].tap()
        app.buttons["Add job"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Test hospital\n")
        let saveJob = app.buttons["Save"]
        XCTAssertTrue(saveJob.isEnabled, app.debugDescription)
        saveJob.tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 10), app.debugDescription)
        app.tabBars.buttons["Leave"].tap()
        app.buttons["Add leave"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Vacation"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Schedule"].tap()
        app.buttons["Add shift"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Test hospital"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Reports"].tap()
        XCTAssertTrue(app.staticTexts["Estimated pay"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "English report"; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testArabicLaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(ar)", "-AppleLocale", "ar_SA", "-ShiftFreeUITesting"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["الوظائف"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "Arabic schedule"; attachment.lifetime = .keepAlways; add(attachment)
    }
}
