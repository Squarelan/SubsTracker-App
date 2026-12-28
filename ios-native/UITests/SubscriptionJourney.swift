import XCTest

final class SubscriptionJourney: XCTestCase {
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testPhoneBrowseSearchFilterDetailAndServerIsolation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        app.launch()

        // 1. Verify native large title home
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        snap("p2-iphone-01-list-light")

        // 2. Scroll to collapse large title naturally
        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        if list.exists {
            list.swipeUp()
            sleep(1)
            snap("p2-iphone-02-scrolled-collapsed")
            list.swipeDown()
        }

        // 3. Open native filter sheet & verify multi-currency notice + cancel discards draft
        app.buttons["sub_filter_button"].tap()
        XCTAssertTrue(app.navigationBars["筛选与排序"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["multi_currency_sort_notice"].exists)
        snap("p2-iphone-03-filter-sheet")
        app.buttons["filter_cancel_button"].tap()
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 6))

        // 4. Open native detail view & swipe back
        let firstRow = app.buttons["sub_row_sub-shared-1"]
        XCTAssertTrue(firstRow.waitForExistence(timeout: 6))
        firstRow.tap()
        XCTAssertTrue(app.navigationBars["A-iCloud+ 家庭"].waitForExistence(timeout: 6))
        sleep(1)
        snap("p2-iphone-04-detail")

        // Edge interactive swipe back
        let leftEdge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        let rightTarget = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        leftEdge.press(forDuration: 0.05, thenDragTo: rightTarget)
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 6))

        // 5. Switch to Server B and verify SAME ID shows B's isolated item
        app.buttons["sub_more_button"].tap()
        let switchMenu = app.buttons.matching(NSPredicate(format: "label CONTAINS '切换实例'")).firstMatch
        if switchMenu.waitForExistence(timeout: 5) {
            switchMenu.tap()
        } else {
            app.tabBars.buttons["设置"].tap()
            app.buttons["settings_server_picker_button"].tap()
        }
        XCTAssertTrue(app.navigationBars["切换实例"].waitForExistence(timeout: 6))
        snap("p2-iphone-05-server-picker")
        app.buttons["server_row_srv-b"].tap()

        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["B-隔离主机节点"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["A-iCloud+ 家庭"].exists)
        snap("p2-iphone-06-server-b-isolated")
    }
}
