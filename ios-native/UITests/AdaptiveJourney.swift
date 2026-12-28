import XCTest

final class AdaptiveJourney: XCTestCase {
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testPadSplitViewAndRotationKeepSelection() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()

        let firstRow = app.buttons["sub_row_sub-shared-1"]
        if !firstRow.waitForExistence(timeout: 8) {
            for label in ["显示边栏", "ToggleSidebar", "Show Sidebar", "订阅"] {
                let btn = app.buttons[label].firstMatch
                if btn.exists {
                    btn.tap()
                    break
                }
            }
        }
        XCTAssertTrue(firstRow.waitForExistence(timeout: 12))
        firstRow.tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["A-iCloud+ 家庭"].exists)
        snap("p2-ipad-01-split-landscape")

        // Select second item — detail pane updates without losing list
        let second = app.buttons["sub_row_sub-2"]
        if second.waitForExistence(timeout: 5) {
            second.tap()
            sleep(1)
            XCTAssertTrue(app.staticTexts["A-GitHub Pro"].exists)
            snap("p2-ipad-02-split-second-selected")
        }

        // Rotate to portrait and back to landscape
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
        snap("p2-ipad-03-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        XCTAssertTrue(app.staticTexts["A-GitHub Pro"].exists)
        snap("p2-ipad-04-landscape-restored")
    }
}
