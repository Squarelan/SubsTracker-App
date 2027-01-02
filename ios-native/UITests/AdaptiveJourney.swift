import XCTest

final class AdaptiveJourney: XCTestCase {
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func attachDiagnostics(_ name: String, app: XCUIApplication) {
        snap(name)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "\(name)-tree.txt"
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func tapSidebarTab(_ id: String, in app: XCUIApplication) {
        let btn = app.buttons[id]
        if btn.waitForExistence(timeout: 5) {
            btn.tap()
            return
        }
        for label in ["显示边栏", "ToggleSidebar", "Show Sidebar"] {
            let toggle = app.buttons[label].firstMatch
            if toggle.exists {
                toggle.tap()
                if btn.waitForExistence(timeout: 4) {
                    btn.tap()
                    return
                }
            }
        }
        XCTFail("Could not locate sidebar tab button: \(id)")
    }

    private func revealSubscriptionListIfNeeded(in app: XCUIApplication) {
        let firstRow = app.buttons["sub_row_sub-shared-1"]
        if firstRow.waitForExistence(timeout: 5) { return }
        for label in ["显示边栏", "ToggleSidebar", "Show Sidebar", "订阅"] {
            let btn = app.buttons[label].firstMatch
            if btn.exists {
                btn.tap()
                if firstRow.waitForExistence(timeout: 4) { return }
            }
        }
    }

    func testPadSplitViewAndRotationKeepSelection() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()

        revealSubscriptionListIfNeeded(in: app)
        let firstRow = app.buttons["sub_row_sub-shared-1"]
        XCTAssertTrue(firstRow.waitForExistence(timeout: 12))
        for key in ["allActive", "dueSoon", "overdue", "inactive"] {
            let filter = app.buttons["quick_tab_\(key)"]
            XCTAssertTrue(filter.waitForExistence(timeout: 5))
            XCTAssertTrue(filter.isHittable, "Filter must be visible without horizontal scrolling: \(key)")
            XCTAssertLessThanOrEqual(filter.frame.maxX, firstRow.frame.maxX + 1)
        }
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

        revealSubscriptionListIfNeeded(in: app)
        firstRow.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-shared-1"].waitForExistence(timeout: 6))
        XCTAssertEqual(detailName.label, "A-iCloud+ 家庭")

        let inactiveTab = app.buttons["quick_tab_inactive"]
        XCTAssertTrue(inactiveTab.waitForExistence(timeout: 6))
        XCTAssertTrue(inactiveTab.isHittable)
        inactiveTab.tap()
        XCTAssertTrue(app.buttons["sub_row_sub-inactive-1"].waitForExistence(timeout: 6))
        snap("p2-ipad-05-narrow-sidebar-inactive")

        app.terminate()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-unauth"]
        app.launch()
        let alias = app.textFields["login_alias_field"]
        XCTAssertTrue(alias.waitForExistence(timeout: 12))
        let descriptionText = app.staticTexts["login_brand_description"]
        XCTAssertTrue(descriptionText.waitForExistence(timeout: 5))
        alias.tap()
        alias.typeText("QA")
        XCTAssertTrue(descriptionText.waitForNonExistence(timeout: 5))
        let title = app.staticTexts["login_brand_title"]
        let submit = app.buttons["login_submit_button"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["SubsTracker"].exists)
        XCTAssertTrue(submit.isHittable)
        XCTAssertLessThan(title.frame.maxY, alias.frame.minY)
        if app.keyboards.firstMatch.exists {
            XCTAssertLessThanOrEqual(submit.frame.maxY, app.keyboards.firstMatch.frame.minY + 1)
        }
        snap("p2-ipad-06-login-focused")
    }

    /// P8 Batch 1: Continuous width resize (1194 -> 768 -> 390 -> 1194) on the SAME selected item,
    /// verifying single-stack TabBar vs two/three-column SplitView (NO dual TabBar/toolbar),
    /// plus Settings double-column and Channels 2-column transition (NO 4th column).
    func testPadResizeCompactTwoColumnThreeColumnAndSettingsSplit() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-window-width-controls", "--ui-test-window-width=1194"]
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()

        // 1. Wide 1194 pt (threeColumn): select sub-2
        let modeLabel = app.staticTexts["debug_layout_mode_label"]
        XCTAssertTrue(modeLabel.waitForExistence(timeout: 12))
        XCTAssertTrue(modeLabel.label.contains("threeColumn"), "Expected threeColumn at 1194pt, got \(modeLabel.label)")
        XCTAssertFalse(app.tabBars.firstMatch.exists, "Wide threeColumn shell must NOT stack a TabBar")

        let row2 = app.buttons["sub_row_sub-2"]
        XCTAssertTrue(row2.waitForExistence(timeout: 10))
        row2.tap()
        let detailName = app.staticTexts["detail_sub_name"]
        XCTAssertTrue(detailName.waitForExistence(timeout: 8))
        XCTAssertEqual(detailName.label, "A-GitHub Pro")
        snap("p8-b1-01-wide-1194-selected")

        // 2. Shrink to 768 pt (twoColumn): same selected item stays visible, no TabBar
        app.buttons["debug_width_768"].tap()
        sleep(1)
        XCTAssertTrue(modeLabel.label.contains("twoColumn"), "Expected twoColumn at 768pt, got \(modeLabel.label)")
        XCTAssertFalse(app.tabBars.firstMatch.exists, "twoColumn shell must NOT stack a TabBar")
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-2"].waitForExistence(timeout: 8))
        XCTAssertEqual(detailName.label, "A-GitHub Pro")
        snap("p8-b1-02-two-col-768-selected")

        // 3. Shrink to 390 pt (singleStack): TabBar returns, EXACTLY 1 detail layer of sub-2
        app.buttons["debug_width_390"].tap()
        sleep(1)
        XCTAssertTrue(modeLabel.label.contains("singleStack"), "Expected singleStack at 390pt, got \(modeLabel.label)")
        if !app.tabBars.firstMatch.waitForExistence(timeout: 6) {
            attachDiagnostics("p8-b1-03-compact-390-missing-tabbar", app: app)
            XCTFail("singleStack must restore TabBar at 390pt (window=\(app.windows.firstMatch.frame))")
        }
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-2"].waitForExistence(timeout: 8))
        XCTAssertEqual(detailName.label, "A-GitHub Pro")
        snap("p8-b1-03-compact-390-selected")

        // 4. Expand directly back to 1194 pt -> same sub-2 stays selected
        app.buttons["debug_width_1194"].tap()
        sleep(1)
        XCTAssertTrue(modeLabel.label.contains("threeColumn"))
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-2"].waitForExistence(timeout: 8))
        XCTAssertEqual(detailName.label, "A-GitHub Pro")

        // 5. Switch to Settings via primary sidebar -> double-column Settings -> Channels 2-column (NO 4th column)
        tapSidebarTab("sidebar_tab_settings", in: app)
        let channelsRow = app.buttons["settings_split_row_channels"]
        XCTAssertTrue(channelsRow.waitForExistence(timeout: 8))
        snap("p8-b1-04-settings-double-column")

        channelsRow.tap()
        let barkRow = app.buttons["channel_row_bark"]
        XCTAssertTrue(barkRow.waitForExistence(timeout: 8))
        barkRow.tap()
        XCTAssertTrue(app.buttons["channel_save_button"].waitForExistence(timeout: 8))
        snap("p8-b1-05-channels-double-column")

        // Return to Settings list cleanly
        let backBtn = app.buttons["channels_back_to_settings_button"]
        XCTAssertTrue(backBtn.waitForExistence(timeout: 6))
        backBtn.tap()
        XCTAssertTrue(channelsRow.waitForExistence(timeout: 8))

        // 6. Reverse resize check: back to subscriptions -> shrink to 390pt -> pop detail -> expand to 1194pt
        // Exited detail MUST NOT auto-resurrect.
        tapSidebarTab("sidebar_tab_subscriptions", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-2"].waitForExistence(timeout: 8))
        app.buttons["debug_width_390"].tap()
        sleep(1)
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 6))
        let navBack = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(navBack.waitForExistence(timeout: 6))
        navBack.tap()
        XCTAssertTrue(app.buttons["sub_row_sub-2"].waitForExistence(timeout: 8))
        app.buttons["debug_width_1194"].tap()
        sleep(1)
        XCTAssertFalse(app.descendants(matching: .any)["detail_pane_sub-2"].exists, "Exited compact detail must NOT resurrect after expanding to 1194pt")
        snap("p8-b1-06-pop-no-resurrect")
    }
}
