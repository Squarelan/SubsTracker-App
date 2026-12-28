import XCTest

final class LaunchHarness: XCTestCase {
    func testColdLaunchShowsNativeShell() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        app.launch()
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "p2-cold-launch"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
