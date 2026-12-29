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
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["settings_channels_link"].waitForExistence(timeout: 10))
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

        // 4. Bark editor + test warning alert
        barkRow.tap()
        XCTAssertTrue(app.navigationBars["Bark"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["channel_test_button"].waitForExistence(timeout: 8))
        app.buttons["channel_test_button"].tap()
        let confirmSend = app.alerts.buttons["确认发送"]
        XCTAssertTrue(confirmSend.waitForExistence(timeout: 6))
        confirmSend.tap()
        sleep(1)
        snap("p6-04-channel-bark-editor")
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
}
