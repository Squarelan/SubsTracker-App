import XCTest

final class LaunchHarness: XCTestCase {
    func testColdLaunchShowsNativeShell() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["SubsTracker"].waitForExistence(timeout: 10))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "p0-cold-launch"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
