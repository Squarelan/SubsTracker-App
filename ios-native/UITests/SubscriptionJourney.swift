import XCTest

final class SubscriptionJourney: XCTestCase {
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func openDeepLink(_ app: XCUIApplication, _ urlString: String) throws {
        guard let url = URL(string: urlString) else {
            XCTFail("Invalid deep link URL: \(urlString)")
            return
        }
        app.open(url)
    }

    private func dismissSearchBar(_ app: XCUIApplication, searchField: XCUIElement) {
        let clearBtn = searchField.buttons.firstMatch
        if clearBtn.exists { clearBtn.tap() }
        for label in ["关闭", "Close", "取消", "Cancel"] {
            let btn = app.buttons[label].firstMatch
            if btn.exists {
                btn.tap()
                break
            }
        }
    }

    func testPhoneBrowseSearchFilterDetailAndServerIsolation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-slow-switch"]
        app.launch()

        // 1. Native large title home
        let navBar = app.navigationBars["订阅"]
        XCTAssertTrue(navBar.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        let expandedHeight = navBar.frame.height
        let active = app.buttons["quick_tab_allActive"]
        let inactive = app.buttons["quick_tab_inactive"]
        XCTAssertTrue(active.waitForExistence(timeout: 5))
        XCTAssertTrue(inactive.waitForExistence(timeout: 5))
        let row = app.buttons["sub_row_sub-shared-1"].frame
        XCTAssertLessThanOrEqual(active.frame.minX, row.minX + 4)
        XCTAssertGreaterThanOrEqual(inactive.frame.maxX, row.maxX - 4)
        snap("p2-iphone-01-list-light")

        // 2. Mandatory long-list scroll -> verify large title collapses AND bottom row sub-16 appears
        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 6))
        var collapsedCaptured = false
        let bottomRow = app.buttons["sub_row_sub-16"]
        for _ in 0..<8 {
            list.swipeUp()
            if !collapsedCaptured && navBar.frame.height < max(expandedHeight - 10, 75) {
                snap("p2-iphone-02-scrolled-collapsed")
                collapsedCaptured = true
            }
            if bottomRow.exists && bottomRow.isHittable {
                break
            }
        }
        XCTAssertTrue(collapsedCaptured || navBar.frame.height < expandedHeight, "Expected large title to collapse while scrolling")
        XCTAssertTrue(bottomRow.waitForExistence(timeout: 6), "Expected scrolling to reveal final active row sub-16")
        snap("p2-iphone-02c-bottom-row")

        // Scroll cleanly back to the very top so .searchable bar is revealed
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap()
        sleep(1)
        let searchField = app.searchFields.firstMatch
        for _ in 0..<8 {
            if searchField.exists && searchField.isHittable { break }
            list.swipeDown()
        }

        // 3. Mandatory native .searchable: filter "GitHub", open detail, swipe back keeping query & filtered result
        XCTAssertTrue(searchField.waitForExistence(timeout: 8))
        searchField.tap()
        searchField.typeText("GitHub")
        XCTAssertTrue(app.buttons["sub_row_sub-2"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["sub_row_sub-shared-1"].exists)
        snap("p2-iphone-02b-search-filtered")

        let returnKey = app.keyboards.buttons["search"]
        if returnKey.exists { returnKey.tap() }
        app.buttons["sub_row_sub-2"].tap()
        XCTAssertTrue(app.navigationBars["A-GitHub Pro"].waitForExistence(timeout: 6))

        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        XCTAssertTrue(navBar.waitForExistence(timeout: 6))
        XCTAssertEqual(searchField.value as? String, "GitHub")
        XCTAssertTrue(app.buttons["sub_row_sub-2"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["sub_row_sub-shared-1"].exists)

        dismissSearchBar(app, searchField: searchField)
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["sub_filter_button"].waitForExistence(timeout: 8))

        // 4. Full FilterSheet flow: (a) change category/sort + cancel -> unchanged
        app.buttons["sub_filter_button"].tap()
        XCTAssertTrue(app.navigationBars["筛选与排序"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["multi_currency_sort_notice"].exists)
        app.buttons["名称 A–Z"].tap()
        app.buttons["AI 工具"].tap()
        snap("p2-iphone-03-filter-sheet")
        app.buttons["filter_cancel_button"].tap()
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 6), "Cancel must discard draft filter")

        // (b) apply category + sort -> filtered result updated
        app.buttons["sub_filter_button"].tap()
        XCTAssertTrue(app.navigationBars["筛选与排序"].waitForExistence(timeout: 6))
        app.buttons["名称 A–Z"].tap()
        app.buttons["AI 工具"].tap()
        app.buttons["filter_apply_button"].tap()
        XCTAssertTrue(app.buttons["sub_row_sub-2"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["sub_row_sub-shared-1"].exists, "Applying AI 工具 must filter out non-AI item")
        snap("p2-iphone-03b-filter-applied")

        // (c) reset + cancel -> filter MUST stay applied
        app.buttons["sub_filter_button"].tap()
        XCTAssertTrue(app.navigationBars["筛选与排序"].waitForExistence(timeout: 6))
        app.buttons["filter_reset_button"].tap()
        app.buttons["filter_cancel_button"].tap()
        XCTAssertFalse(app.buttons["sub_row_sub-shared-1"].exists, "Cancel after reset must keep applied filter")

        // (d) reset + apply -> full active list restored
        app.buttons["sub_filter_button"].tap()
        XCTAssertTrue(app.navigationBars["筛选与排序"].waitForExistence(timeout: 6))
        app.buttons["filter_reset_button"].tap()
        app.buttons["filter_apply_button"].tap()
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 6))

        // 5. Open native detail view (edit + more menu toolbar) & swipe back
        app.buttons["sub_row_sub-shared-1"].tap()
        XCTAssertTrue(app.navigationBars["A-iCloud+ 家庭"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["detail_edit_button"].exists)
        XCTAssertTrue(app.buttons["detail_more_button"].exists)
        let renew = app.buttons["detail_renew_button"]
        let rules = app.buttons["detail_quick_rules_button"]
        let clone = app.buttons["detail_quick_clone_button"]
        XCTAssertTrue(renew.waitForExistence(timeout: 6))
        XCTAssertTrue(rules.isHittable && clone.isHittable)
        XCTAssertLessThan(renew.frame.midX, rules.frame.midX)
        XCTAssertLessThan(rules.frame.midX, clone.frame.midX)
        snap("p2-iphone-04-detail")
        rules.tap()
        let cancelRules = app.buttons["rule_editor_cancel_button"]
        XCTAssertTrue(cancelRules.waitForExistence(timeout: 6))
        cancelRules.tap()
        XCTAssertTrue(cancelRules.waitForNonExistence(timeout: 6))
        clone.tap()
        let cloneName = app.textFields["editor_name_field"]
        XCTAssertTrue(cloneName.waitForExistence(timeout: 6))
        XCTAssertTrue((cloneName.value as? String)?.contains("副本") == true)
        app.buttons["editor_cancel_button"].tap()
        XCTAssertTrue(cloneName.waitForNonExistence(timeout: 6))

        let leftEdge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        leftEdge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        XCTAssertTrue(navBar.waitForExistence(timeout: 6))

        // 6. Verify More menu does NOT duplicate visible Dashboard/Logs tabs
        app.buttons["sub_more_button"].tap()
        let switchMenu = app.buttons.matching(NSPredicate(format: "label CONTAINS '切换实例'")).firstMatch
        XCTAssertTrue(switchMenu.waitForExistence(timeout: 5))
        XCTAssertFalse(app.collectionViews.buttons["仪表盘"].exists, "Visible tab Dashboard must not be duplicated in More menu")
        XCTAssertFalse(app.collectionViews.buttons["日志"].exists, "Visible tab Logs must not be duplicated in More menu")
        switchMenu.tap()

        XCTAssertTrue(app.navigationBars["切换实例"].waitForExistence(timeout: 6))
        // Pre-populated list must immediately show A & B (no empty flash)
        XCTAssertTrue(app.buttons["server_row_srv-a"].exists)
        XCTAssertTrue(app.buttons["server_row_srv-b"].exists)
        snap("p2-iphone-05-server-picker")
        let editServer = app.buttons["server_edit_srv-b"]
        XCTAssertTrue(editServer.waitForExistence(timeout: 6))
        editServer.tap()
        let alias = app.textFields["server_alias"]
        XCTAssertTrue(alias.waitForExistence(timeout: 6))
        alias.tap()
        alias.typeText(" QA")
        snap("server-edit")
        app.buttons["server_edit_save"].tap()
        XCTAssertTrue(alias.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["server_row_srv-b"].waitForExistence(timeout: 8))
        app.buttons["server_row_srv-b"].tap()

        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["B-隔离主机节点"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["A-iCloud+ 家庭"].exists)
        snap("p2-iphone-06-server-b-isolated")
    }

    func testCrossServerDeepLinkWithSameID() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-slow-switch"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))

        // Unknown server deep link -> alert only shows "关闭"
        try openDeepLink(app, "substracker-preview://sub/sub-shared-1?serverId=srv-unknown")
        XCTAssertTrue(app.alerts["无法打开链接"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.alerts["无法打开链接"].buttons["切换并打开"].exists)
        app.alerts["无法打开链接"].buttons["关闭"].tap()

        // Valid cross-server deep link to server B sharing sub-shared-1
        try openDeepLink(app, "substracker-preview://sub/sub-shared-1?serverId=srv-b")
        let alert = app.alerts["切换实例并打开链接？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        alert.buttons["切换并打开"].tap()

        let detailName = app.staticTexts["detail_sub_name"]
        XCTAssertTrue(detailName.waitForExistence(timeout: 10))
        XCTAssertEqual(detailName.label, "B-隔离主机节点")
        snap("p2-iphone-09-deeplink-b-detail")
    }

    func testCrossServerDeepLinkUnauthCancelAndLoginThenRoute() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-b-unauth"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))

        // 1. Trigger deep link to unauthenticated B -> confirm -> lands on LoginView -> cancel returns to A without routing
        try openDeepLink(app, "substracker-preview://sub/sub-shared-1?serverId=srv-b")
        let alert = app.alerts["切换实例并打开链接？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        alert.buttons["切换并打开"].tap()

        XCTAssertTrue(app.buttons["login_cancel_button"].waitForExistence(timeout: 8))
        snap("p2-iphone-10-deeplink-b-login")
        app.buttons["login_cancel_button"].tap()
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["A-iCloud+ 家庭"].waitForExistence(timeout: 6))

        // 2. Re-trigger -> login to B -> automatically lands on B's sub-shared-1 detail
        try openDeepLink(app, "substracker-preview://sub/sub-shared-1?serverId=srv-b")
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        alert.buttons["切换并打开"].tap()

        let passField = app.secureTextFields["login_password_field"]
        XCTAssertTrue(passField.waitForExistence(timeout: 8))
        passField.tap()
        passField.typeText("pass123")
        app.buttons["login_submit_button"].tap()

        let detailName = app.staticTexts["detail_sub_name"]
        XCTAssertTrue(detailName.waitForExistence(timeout: 12))
        XCTAssertEqual(detailName.label, "B-隔离主机节点")
    }

    func testPhoneDarkModeAppearance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-dark"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        snap("p2-iphone-07-dark-list")

        app.buttons["sub_row_sub-shared-1"].tap()
        XCTAssertTrue(app.navigationBars["A-iCloud+ 家庭"].waitForExistence(timeout: 6))
        sleep(1)
        snap("p2-iphone-08-dark-detail")
    }
}
