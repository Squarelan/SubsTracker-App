import XCTest

final class RemindersJourney: XCTestCase {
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

    private func tapToolbarAndWaitDismiss(_ button: XCUIElement, timeout: TimeInterval = 12) {
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        button.tap()
        let gone = NSPredicate(format: "exists == false")
        let exp1 = XCTNSPredicateExpectation(predicate: gone, object: button)
        if XCTWaiter.wait(for: [exp1], timeout: 4) == .completed {
            return
        }
        if button.exists {
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let exp2 = XCTNSPredicateExpectation(predicate: gone, object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [exp2], timeout: timeout), .completed, "Toolbar button \(button.identifier) did not dismiss")
    }

    func testOverdueAckRuleEditorTemplateAndLocalNotifyPreview() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))

        // 1. Open overdue subscription sub-3 (A-宽带年费) and acknowledge overdue rule
        let overdueRow = app.buttons["sub_row_sub-3"]
        XCTAssertTrue(overdueRow.waitForExistence(timeout: 8))
        overdueRow.tap()

        let ackBtn = app.buttons["rule_ack_r-overdue-1"]
        XCTAssertTrue(ackBtn.waitForExistence(timeout: 8))
        snap("p4-01-detail-overdue-rule")

        ackBtn.tap()
        let ackedText = app.staticTexts.containing(NSPredicate(format: "label CONTAINS '已确认'")).firstMatch
        XCTAssertTrue(ackedText.waitForExistence(timeout: 8))
        snap("p4-02-after-acknowledge")

        // 2. Open RuleEditor -> add rule -> save template -> save rules back to detail
        let manageBtn = app.buttons["detail_manage_rules_button"]
        XCTAssertTrue(manageBtn.waitForExistence(timeout: 6))
        manageBtn.tap()
        sleep(2)

        let addRuleBtn = app.buttons["rule_editor_add_button"]
        XCTAssertTrue(addRuleBtn.waitForExistence(timeout: 8))
        addRuleBtn.tap()
        sleep(1)

        let doneItemBtn = app.buttons["rule_item_done_button"]
        XCTAssertTrue(doneItemBtn.waitForExistence(timeout: 6))
        tapToolbarAndWaitDismiss(doneItemBtn)
        sleep(1)

        snap("p4-03-rule-editor")
        tapToolbarAndWaitDismiss(app.buttons["rule_editor_save_button"])
        sleep(1)
        snap("p4-04-rules-updated")

        // 3. Open Settings -> Local Notifications & Widget (T08) -> opt in -> verify preview
        app.tabBars.buttons["设置"].tap()
        let localNotifyLink = app.buttons["settings_local_notify_link"]
        XCTAssertTrue(localNotifyLink.waitForExistence(timeout: 8))
        localNotifyLink.tap()
        sleep(1)

        let authStatus = app.staticTexts["local_notify_auth_status"]
        XCTAssertTrue(authStatus.waitForExistence(timeout: 8))
        snap("p4-05-local-notify-off")

        let enableSwitch = app.switches["local_notify_enable_toggle"]
        XCTAssertTrue(enableSwitch.waitForExistence(timeout: 6))
        enableSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5)).tap()
        sleep(2)

        let totalLabel = app.staticTexts["local_notify_total_count"]
        XCTAssertTrue(totalLabel.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '已授权'")).firstMatch.waitForExistence(timeout: 6))
        snap("p4-06-local-notify-on-preview")
    }
}
