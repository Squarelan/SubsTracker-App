import XCTest

final class LaunchHarness: XCTestCase {
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testColdLaunchShowsNativeShell() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        app.launch()
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        snap("p2-cold-launch")
    }

    func testUnauthenticatedLoginWrongPasswordTimeoutRetryAndSuccess() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-unauth"]
        app.launch()

        let urlField = app.textFields["login_url_field"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 20))
        snap("p2-login-01-empty")

        urlField.tap()
        urlField.typeText("https://a.fixture.invalid")

        let userField = app.textFields["login_username_field"]
        userField.tap()
        // Clear default "admin" if present
        if let existing = userField.value as? String, !existing.isEmpty {
            let deletes = String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count)
            userField.typeText(deletes)
        }
        userField.typeText("timeout-user")

        let passField = app.secureTextFields["login_password_field"]
        passField.tap()
        passField.typeText("wrongpass")
        app.buttons["login_submit_button"].tap()

        // First attempt hits simulated timeout
        let errorBanner = app.descendants(matching: .any)["login_error_banner"]
        XCTAssertTrue(errorBanner.waitForExistence(timeout: 10))
        snap("p2-login-02-timeout-error")

        // Retry with wrong password -> 401 message
        app.buttons["login_submit_button"].tap()
        XCTAssertTrue(errorBanner.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '用户名或密码错误'")).firstMatch.waitForExistence(timeout: 6))
        snap("p2-login-03-wrong-password")

        // Fix password -> succeeds into authenticated subscriptions shell
        passField.tap()
        let delPass = String(repeating: XCUIKeyboardKey.delete.rawValue, count: 9)
        passField.typeText(delPass + "pass123")
        app.buttons["login_submit_button"].tap()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        snap("p2-login-04-logged-in")
    }

    func testStartupRestoreFailureFallbackToLogin() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-restore-failed"]
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["startup_view"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["会话恢复遇到问题"].waitForExistence(timeout: 8))
        snap("p2-startup-restore-error")

        app.buttons["返回登录"].tap()
        XCTAssertTrue(app.textFields["login_url_field"].waitForExistence(timeout: 8))
    }

    func testOfflineCachedSnapshotShowsBannerAndRows() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-offline-snapshot"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '离线'")).firstMatch.waitForExistence(timeout: 8))
        snap("p2-iphone-offline-snapshot")
    }

    func testColdLaunchRequiresAuthenticationAgainAfterTermination() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-cold-lock"]
        for attempt in 1...2 {
            app.launch()
            // Zero-click auto-auth fires once; scripted first attempt cancels -> shows retry button
            let msg = app.staticTexts["lock_message_text"]
            XCTAssertTrue(msg.waitForExistence(timeout: 12))
            XCTAssertTrue(msg.wait(for: \.label, toEqual: "身份验证已取消，请重试", timeout: 8))
            XCTAssertFalse(app.buttons["sub_row_sub-shared-1"].exists)
            let unlock = app.buttons["lock_unlock_button"]
            XCTAssertTrue(unlock.waitForExistence(timeout: 6))
            snap("cold-lock-\(attempt)")
            unlock.tap()
            XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 12))
            app.terminate()
        }
    }

    func testColdLaunchAutoUnlocksWithoutTapWhenBiometricSucceeds() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-cold-lock-auto-success"]
        app.launch()
        // Zero taps: automatic biometric success unlocks directly into subscriptions list
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 8))
        snap("cold-lock-auto-success")
    }

    func testLockScreenCoversPresentedSheetAfterBackgroundSixSeconds() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-lock"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_filter_button"].waitForExistence(timeout: 8))
        app.buttons["sub_filter_button"].tap()
        XCTAssertTrue(app.navigationBars["筛选与排序"].waitForExistence(timeout: 6))

        // Background > 5s with a modal sheet presented
        XCUIDevice.shared.press(.home)
        sleep(6)
        app.activate()

        // LockScreen MUST appear in top UIWindow ABOVE the presented FilterSheet,
        // auto-trigger auth once (scripted first result cancels), and show retry button with zero clicks.
        let lockScreen = app.descendants(matching: .any)["lock_screen"]
        XCTAssertTrue(lockScreen.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '取消'")).firstMatch.waitForExistence(timeout: 6))
        let unlockBtn = app.buttons["lock_unlock_button"]
        XCTAssertTrue(unlockBtn.waitForExistence(timeout: 5))
        snap("p2-lock-over-sheet")

        // Single manual retry succeeds -> FilterSheet resumes cleanly
        unlockBtn.tap()
        XCTAssertFalse(lockScreen.waitForExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["筛选与排序"].waitForExistence(timeout: 6))
    }
}
