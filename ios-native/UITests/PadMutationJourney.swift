import XCTest

final class PadMutationJourney: XCTestCase {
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

    private func swipeRightDetailPaneDown(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.25))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.78))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func swipeMiddleColumn(_ app: XCUIApplication, up: Bool) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: up ? 0.78 : 0.25))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: up ? 0.22 : 0.78))
        start.press(forDuration: 0.05, thenDragTo: end)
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

    func testPadCreateEditRotateRenewPaymentAndRules() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()

        revealSubscriptionListIfNeeded(in: app)
        XCTAssertTrue(app.buttons["sub_row_sub-shared-1"].waitForExistence(timeout: 12))

        // 1. Create subscription on iPad + rotate mid-edit preserving draft & expression
        let addBtn = app.buttons["sub_add_button"]
        XCTAssertTrue(addBtn.waitForExistence(timeout: 8))
        addBtn.tap()

        let nameField = app.textFields["editor_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 8))
        nameField.tap()
        nameField.typeText("iPad 新建测试")

        let amountField = app.textFields["editor_amount_field"]
        if amountField.waitForExistence(timeout: 6) {
            amountField.tap()
            amountField.typeText("12+8")
        }

        // Rotate mid-edit -> verify draft preserved (amount stays visible above keyboard;
        // scroll lazy Form back to top so nameField returns into view).
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
        XCTAssertTrue(amountField.waitForExistence(timeout: 6))
        XCTAssertEqual(amountField.value as? String, "12+8", "Draft amount expression must survive mid-edit rotation")
        let formContainer = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app
        for _ in 0..<4 {
            if nameField.exists { break }
            formContainer.swipeDown()
        }
        XCTAssertTrue(nameField.waitForExistence(timeout: 6), "Name field must reappear after scrolling Form to top")
        XCTAssertEqual(nameField.value as? String, "iPad 新建测试", "Draft name must survive mid-edit rotation")
        snap("p8-b2-01a-editor-portrait-draft")

        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        let saveBtn = app.buttons["editor_save_button"]
        XCTAssertTrue(saveBtn.waitForExistence(timeout: 6))
        saveBtn.tap()

        // Allow the list's post-save refresh and scrollTo to complete before dragging.
        XCTAssertTrue(saveBtn.waitForNonExistence(timeout: 10), "The editor did not dismiss after saving")
        let createdRow = app.buttons["sub_row_sub-created-1"]
        if !createdRow.waitForExistence(timeout: 8) {
            revealSubscriptionListIfNeeded(in: app)
            for _ in 0..<4 {
                if createdRow.waitForExistence(timeout: 2) { break }
                swipeMiddleColumn(app, up: true)
            }
        }
        XCTAssertTrue(createdRow.waitForExistence(timeout: 10))
        createdRow.tap()
        XCTAssertTrue(app.staticTexts["detail_sub_name"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["detail_sub_name"].label, "iPad 新建测试")
        snap("p8-b2-01-created")

        // 2. Renew sub-shared-1 with explicit target verification
        revealSubscriptionListIfNeeded(in: app)
        let sharedRow = app.buttons["sub_row_sub-shared-1"]
        XCTAssertTrue(sharedRow.waitForExistence(timeout: 8))
        sharedRow.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail_pane_sub-shared-1"].waitForExistence(timeout: 8))

        let renewBtn = app.buttons["detail_renew_button"]
        XCTAssertTrue(renewBtn.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["detail_quick_rules_button"].isHittable)
        XCTAssertTrue(app.buttons["detail_quick_clone_button"].isHittable)
        renewBtn.tap()

        let targetName = app.staticTexts["renew_target_name"]
        XCTAssertTrue(targetName.waitForExistence(timeout: 8))
        XCTAssertEqual(targetName.label, "A-iCloud+ 家庭")

        let noteField = app.textFields["renew_note_field"]
        if noteField.waitForExistence(timeout: 6) {
            noteField.tap()
            noteField.typeText("iPad 续订验证")
        }
        let confirmRenew = app.buttons["renew_confirm_button"]
        XCTAssertTrue(confirmRenew.waitForExistence(timeout: 6))
        confirmRenew.tap()
        if targetName.waitForExistence(timeout: 2) && confirmRenew.exists && confirmRenew.isHittable {
            confirmRenew.tap()
        }
        sleep(2)
        snap("p8-b2-02-renewed")

        // 3. Edit newly created payment record
        let payRow = app.buttons["payment_row_pay-renew-1"]
        for _ in 0..<4 {
            if payRow.exists && payRow.isHittable { break }
            swipeRightDetailPaneUp(app)
        }
        XCTAssertTrue(payRow.waitForExistence(timeout: 10))
        payRow.tap()

        let payTarget = app.staticTexts["payment_target_name"]
        XCTAssertTrue(payTarget.waitForExistence(timeout: 8))
        XCTAssertEqual(payTarget.label, "A-iCloud+ 家庭")

        let payNote = app.textFields["payment_note_field"]
        XCTAssertTrue(payNote.waitForExistence(timeout: 6))
        payNote.tap()
        payNote.typeText(" 已复核")
        app.buttons["payment_save_button"].tap()
        sleep(2)
        snap("p8-b2-03-payment-edited")

        // 4. Manage reminder rules in detail pane
        let manageRulesBtn = app.buttons["detail_manage_rules_button"]
        for _ in 0..<4 {
            if manageRulesBtn.exists && manageRulesBtn.isHittable { break }
            swipeRightDetailPaneDown(app)
        }
        XCTAssertTrue(manageRulesBtn.waitForExistence(timeout: 8))
        manageRulesBtn.tap()

        let addRuleBtn = app.buttons["rule_editor_add_button"]
        XCTAssertTrue(addRuleBtn.waitForExistence(timeout: 8))
        addRuleBtn.tap()

        let ruleDoneBtn = app.buttons["rule_item_done_button"]
        XCTAssertTrue(ruleDoneBtn.waitForExistence(timeout: 8))
        ruleDoneBtn.tap()

        let ruleSaveBtn = app.buttons["rule_editor_save_button"]
        XCTAssertTrue(ruleSaveBtn.waitForExistence(timeout: 8))
        ruleSaveBtn.tap()
        sleep(2)
        snap("p8-b2-04-rules-saved")
    }
}
