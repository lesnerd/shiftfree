import XCTest

final class PlanningUITests: XCTestCase {
    func testShareCalendarPreview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-ShiftFreeUITesting", "-LiveShiftFixture"]
        app.launch()
        app.tabBars.buttons["Schedule"].tap()
        app.buttons["Schedule options"].tap()
        app.buttons["Share month as image"].tap()
        XCTAssertTrue(app.buttons["Share image"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Share image"].isEnabled)
        app.switches["Dark background"].firstMatch.tap()
        app.switches["Show job names"].firstMatch.tap()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Month preview"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Schedule options"].waitForExistence(timeout: 10))
    }
}
