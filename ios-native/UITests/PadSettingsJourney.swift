import XCTest

final class PadSettingsJourney: XCTestCase {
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

    private func swipeRightDetailPaneUp(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.78))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.22))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func swipeMiddleColumn(_ app: XCUIApplication, up: Bool) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: up ? 0.78 : 0.25))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: up ? 0.22 : 0.78))
        start.press(forDuration: 0.05, thenDragTo: end)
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

    func testPadSettingsDoubleColumnChannelsBackupAndNav() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()

        tapSidebarTab("sidebar_tab_settings", in: app)
        let localNotifyRow = app.buttons["settings_split_row_localNotify"]
        XCTAssertTrue(localNotifyRow.waitForExistence(timeout: 12))

        // 1. Local reminder & Widget settings
        localNotifyRow.tap()
        XCTAssertTrue(app.switches["local_notify_enable_toggle"].waitForExistence(timeout: 8))
        snap("p8-b3-06-settings-local-reminder")

        // 2. Appearance & Navigation live sync
        let navRow = app.buttons["settings_split_row_navigation"]
        XCTAssertTrue(navRow.waitForExistence(timeout: 6))
        navRow.tap()
        let emerald = app.buttons["nav_palette_emerald"]
        XCTAssertTrue(emerald.waitForExistence(timeout: 8))
        emerald.tap()
        let applyNav = app.buttons["nav_apply_button"]
        for _ in 0..<4 {
            if applyNav.exists && applyNav.isHittable { break }
            swipeRightDetailPaneUp(app)
        }
        XCTAssertTrue(applyNav.waitForExistence(timeout: 6))
        applyNav.tap()
        sleep(1)

        // 3. Integration placeholder copy
        let integrationRow = app.buttons["settings_split_row_integration"]
        XCTAssertTrue(integrationRow.waitForExistence(timeout: 6))
        integrationRow.tap()
        let copyPlaceholder = app.buttons["integration_copy_placeholder_button"]
        XCTAssertTrue(copyPlaceholder.waitForExistence(timeout: 8))
        copyPlaceholder.tap()

        // 4. Backup export
        let backupRow = app.buttons["settings_split_row_backup"]
        XCTAssertTrue(backupRow.waitForExistence(timeout: 6))
        backupRow.tap()
        let exportBtn = app.buttons["backup_export_button"]
        XCTAssertTrue(exportBtn.waitForExistence(timeout: 8))
        exportBtn.tap()
        sleep(1)

        // 5. About & iOS-only update check (must NOT show .apk)
        let aboutRow = app.buttons["settings_split_row_about"]
        for _ in 0..<3 {
            if aboutRow.exists && aboutRow.isHittable { break }
            swipeMiddleColumn(app, up: true)
        }
        XCTAssertTrue(aboutRow.waitForExistence(timeout: 6))
        aboutRow.tap()
        let checkUpdateBtn = app.buttons["about_check_update_button"]
        XCTAssertTrue(checkUpdateBtn.waitForExistence(timeout: 8))
        checkUpdateBtn.tap()
        XCTAssertTrue(app.staticTexts["about_update_available_label"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '.apk'")).firstMatch.exists)
        snap("p8-b3-07-settings-about")

        // 6. Channels 2-column split + dirty switch guard
        let channelsRow = app.buttons["settings_split_row_channels"]
        for _ in 0..<3 {
            if channelsRow.exists && channelsRow.isHittable { break }
            swipeMiddleColumn(app, up: false)
        }
        XCTAssertTrue(channelsRow.waitForExistence(timeout: 6))
        channelsRow.tap()

        let barkRow = app.buttons["channel_row_bark"]
        XCTAssertTrue(barkRow.waitForExistence(timeout: 8))
        barkRow.tap()
        let barkServerField = app.textFields["channel_field_BARK_SERVER"]
        XCTAssertTrue(barkServerField.waitForExistence(timeout: 8))
        barkServerField.tap()
        barkServerField.typeText("/custom")

        let webhookRow = app.buttons["channel_row_webhook"]
        for _ in 0..<3 {
            if webhookRow.exists && webhookRow.isHittable { break }
            swipeMiddleColumn(app, up: true)
        }
        XCTAssertTrue(webhookRow.waitForExistence(timeout: 6))
        webhookRow.tap()

        let discardAlert = app.alerts["放弃未保存的渠道修改？"]
        XCTAssertTrue(discardAlert.waitForExistence(timeout: 6), "Dirty channel draft must guard switching channels")
        snap("p8-b3-08-channels-dirty-guard")
        discardAlert.buttons["放弃修改"].tap()

        XCTAssertTrue(app.buttons["channel_save_button"].waitForExistence(timeout: 8))
        let backBtn = app.buttons["channels_back_to_settings_button"]
        XCTAssertTrue(backBtn.waitForExistence(timeout: 6))
        backBtn.tap()
        XCTAssertTrue(channelsRow.waitForExistence(timeout: 8))
    }
}
