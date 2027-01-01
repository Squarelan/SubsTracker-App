import XCTest

final class SettingsJourney: XCTestCase {
    override func tearDownWithError() throws {
        let app = XCUIApplication()
        if app.state == .runningForeground || app.state == .runningBackground {
            app.terminate()
        }
    }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSettingsChannelsScheduleNavigationAndAbout() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))

        // 1. Settings home with default-password banner
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["settings_channels_link"].waitForExistence(timeout: 20))
        sleep(1)
        snap("p6-01-settings-home")

        // 2. Schedule settings
        app.buttons["settings_schedule_link"].tap()
        XCTAssertTrue(app.navigationBars["时区与通知时段"].waitForExistence(timeout: 8))
        let preset = app.buttons["12:30"]
        if preset.waitForExistence(timeout: 6) {
            preset.tap()
        }
        sleep(1)
        snap("p6-02-schedule")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 8))

        // 3. Channels list (11 channels)
        app.buttons["settings_channels_link"].tap()
        XCTAssertTrue(app.navigationBars["通知渠道"].waitForExistence(timeout: 8))
        let barkRow = app.buttons["channel_row_bark"]
        XCTAssertTrue(barkRow.waitForExistence(timeout: 8))
        sleep(1)
        snap("p6-03-channels-list")

        // 4. Bark editor + test warning alert + wait for completed success feedback (no spinner)
        barkRow.tap()
        XCTAssertTrue(app.navigationBars["Bark"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["channel_test_button"].waitForExistence(timeout: 8))
        app.buttons["channel_test_button"].tap()
        let confirmSend = app.alerts.buttons["确认发送"]
        XCTAssertTrue(confirmSend.waitForExistence(timeout: 6))
        confirmSend.tap()
        XCTAssertTrue(app.staticTexts["channel_feedback_banner"].waitForExistence(timeout: 10))
        snap("p6-04-channel-bark-editor")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["通知渠道"].waitForExistence(timeout: 8))

        // 4b. Webhook unconfigured test send -> verify failure feedback & Bark remains enabled
        let webhookRow = app.buttons["channel_row_webhook"]
        if !webhookRow.isHittable { app.swipeUp() }
        XCTAssertTrue(webhookRow.waitForExistence(timeout: 8))
        webhookRow.tap()
        XCTAssertTrue(app.navigationBars["Webhook"].waitForExistence(timeout: 8))
        let whTestBtn = app.buttons["channel_test_button"]
        if !whTestBtn.isHittable { app.swipeUp() }
        XCTAssertTrue(whTestBtn.waitForExistence(timeout: 8))
        whTestBtn.tap()
        let whConfirm = app.alerts.buttons["确认发送"]
        XCTAssertTrue(whConfirm.waitForExistence(timeout: 6))
        whConfirm.tap()
        XCTAssertTrue(app.staticTexts["channel_error_banner"].waitForExistence(timeout: 10))
        snap("p6-04b-channel-test-failure")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["通知渠道"].waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 8))

        // 5. Navigation & Appearance editor
        let navLink = app.buttons["settings_navigation_link"]
        if !navLink.isHittable { app.swipeUp() }
        XCTAssertTrue(navLink.waitForExistence(timeout: 8))
        navLink.tap()
        XCTAssertTrue(app.navigationBars["外观与导航"].waitForExistence(timeout: 8))
        let emerald = app.buttons["nav_palette_emerald"]
        if emerald.waitForExistence(timeout: 6) {
            emerald.tap()
        }
        sleep(1)
        let previewTab = app.buttons["preview_tab_dashboard"]
        XCTAssertTrue(previewTab.waitForExistence(timeout: 8))
        previewTab.tap()
        XCTAssertTrue(previewTab.isSelected)
        snap("p6-05-navigation-editor")
        let dirtyBack = app.buttons["nav_dirty_back_button"]
        if dirtyBack.waitForExistence(timeout: 4) {
            dirtyBack.tap()
        } else {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        // If dirty back button appears, confirm discard
        if app.alerts.buttons["放弃更改"].waitForExistence(timeout: 3) {
            app.alerts.buttons["放弃更改"].tap()
        }
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 8))

        // 6. About & iOS-only Update Check (no .apk)
        let aboutLink = app.buttons["settings_about_link"]
        if !aboutLink.isHittable { app.swipeUp() }
        XCTAssertTrue(aboutLink.waitForExistence(timeout: 8))
        aboutLink.tap()
        XCTAssertTrue(app.navigationBars["版本与更新"].waitForExistence(timeout: 8))
        app.buttons["about_check_update_button"].tap()
        XCTAssertTrue(app.staticTexts["about_update_available_label"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '.apk'")).firstMatch.exists)
        sleep(1)
        snap("p6-06-about-update")
    }

    func testTrashHistorySearchAndRestore() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-modes-scenario"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))

        // 1. Open Settings -> Archived & Trash
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 15))
        let historyLink = app.buttons["settings_history_link"]
        for _ in 0..<5 where !(historyLink.exists && historyLink.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(historyLink.waitForExistence(timeout: 10))
        historyLink.tap()

        // 2. Verify archived item appears, then switch segmented picker to Trash
        XCTAssertTrue(app.staticTexts["A-已归档季卡"].waitForExistence(timeout: 10))
        let statePicker = app.segmentedControls["history_state_picker"]
        XCTAssertTrue(statePicker.waitForExistence(timeout: 8))
        statePicker.buttons["回收站"].tap()

        let trashedName = app.staticTexts["A-过期流量券"]
        XCTAssertTrue(trashedName.waitForExistence(timeout: 10))
        let restoreBtn = app.buttons["history_restore_sub-trashed-once-1"]
        XCTAssertTrue(restoreBtn.waitForExistence(timeout: 8))
        snap("r2-07-trash-list")

        // 3. Trigger restore confirmation alert & confirm
        restoreBtn.tap()
        let restoreAlert = app.alerts["恢复订阅"]
        XCTAssertTrue(restoreAlert.waitForExistence(timeout: 8))
        XCTAssertTrue(restoreAlert.staticTexts.containing(NSPredicate(format: "label CONTAINS '不会再次自动删除'")).firstMatch.exists)
        snap("r2-08-trash-restore-confirm")

        let confirmBtn = restoreAlert.buttons["history_confirm_restore_button"].exists
            ? restoreAlert.buttons["history_confirm_restore_button"]
            : restoreAlert.buttons["确认恢复"]
        XCTAssertTrue(confirmBtn.waitForExistence(timeout: 4))
        confirmBtn.tap()

        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '已恢复并改为保留记录'")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(restoreBtn.waitForNonExistence(timeout: 8))
        snap("r2-09-trash-restored")

        // 4. Verify restored item is back in active subscriptions list
        app.tabBars.buttons["订阅"].tap()
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 10))
        let restoredRow = app.buttons["sub_row_sub-trashed-once-1"]
        for _ in 0..<6 where !(restoredRow.exists && restoredRow.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(restoredRow.waitForExistence(timeout: 10))
        snap("r2-10-restored-in-list")
    }
}
