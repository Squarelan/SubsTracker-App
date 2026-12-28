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

        let detailName = app.staticTexts["detail_sub_name"]
        XCTAssertTrue(detailName.waitForExistence(timeout: 8))
        XCTAssertEqual(detailName.label, "A-iCloud+ 家庭")
        snap("p2-ipad-01-split-landscape")

        // Mandatory second item selection — assert RIGHT detail pane updates specifically
        let second = app.buttons["sub_row_sub-2"]
        XCTAssertTrue(second.waitForExistence(timeout: 8))
        second.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-2"].waitForExistence(timeout: 6))
        XCTAssertEqual(detailName.label, "A-GitHub Pro")
        snap("p2-ipad-02-split-second-selected")

        // Rotate to portrait — assert right detail pane keeps sub-2
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-2"].waitForExistence(timeout: 6))
        XCTAssertEqual(detailName.label, "A-GitHub Pro")
        snap("p2-ipad-03-portrait")

        // Rotate back to landscape — assert sub-2 retained AND left list remains interactive
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-2"].waitForExistence(timeout: 6))
        XCTAssertEqual(detailName.label, "A-GitHub Pro")
        snap("p2-ipad-04-landscape-restored")

        firstRow.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-shared-1"].waitForExistence(timeout: 6))
        XCTAssertEqual(detailName.label, "A-iCloud+ 家庭")

        // Narrow sidebar discoverability: scroll quick-filter bar and tap 已停用
        let inactiveTab = app.buttons["quick_tab_inactive"]
        let scroll = app.scrollViews.firstMatch
        if !inactiveTab.isHittable && scroll.exists {
            scroll.swipeLeft()
        }
        XCTAssertTrue(inactiveTab.waitForExistence(timeout: 6))
        inactiveTab.tap()
        XCTAssertTrue(app.buttons["sub_row_sub-inactive-1"].waitForExistence(timeout: 6))
        snap("p2-ipad-05-narrow-sidebar-inactive")
    }
}
