import XCTest

final class SubscriptionWriteJourney: XCTestCase {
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

    private func focusAndType(_ field: XCUIElement, _ text: String, in app: XCUIApplication) {
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        sleep(1)
        if !app.keyboards.firstMatch.exists {
            field.tap()
            sleep(1)
        }
        field.typeText(text)
    }

    private func scrollToElement(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 5) {
        let scroll = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable { return }
            if scroll.exists { scroll.swipeUp() }
        }
    }

    private func tapToolbarAndWaitDismiss(_ button: XCUIElement, in app: XCUIApplication, timeout: TimeInterval = 12) {
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        button.tap()
        let gone = NSPredicate(format: "exists == false")
        let exp1 = XCTNSPredicateExpectation(predicate: gone, object: button)
        if XCTWaiter.wait(for: [exp1], timeout: 4) == .completed {
            return
        }
        // Retry once via coordinate tap if iOS 26 Liquid Glass toolbar swallowed the first tap during sheet settle
        if button.exists {
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let exp2 = XCTNSPredicateExpectation(predicate: gone, object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [exp2], timeout: timeout), .completed, "Sheet primary button \(button.identifier) did not dismiss")
    }

    func testCreateSaveLocateEditAndCancelGuard() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["sub_add_button"].waitForExistence(timeout: 8))

        // 1. Open create sheet -> enter name & math expression -> save
        app.buttons["sub_add_button"].tap()
        sleep(2)
        let nameField = app.textFields["editor_name_field"]
        focusAndType(nameField, "P3-云笔记", in: app)
        app.buttons["subscription_icon_button"].tap()
        let icon = app.buttons["icon_choice_play"]
        XCTAssertTrue(icon.waitForExistence(timeout: 8))
        icon.tap()
        snap("icon-picker")
        app.buttons["icon_confirm"].tap()
        XCTAssertTrue(icon.waitForNonExistence(timeout: 8))

        let amountField = app.textFields["editor_amount_field"]
        scrollToElement(amountField, in: app, maxSwipes: 3)
        focusAndType(amountField, "12+8", in: app)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '20.00'")).firstMatch.waitForExistence(timeout: 6))
        // Exercise the actual nested presenters with the amount field focused.
        let calculator = app.buttons["editor_math_keypad_button"]
        XCTAssertTrue(calculator.waitForExistence(timeout: 8))
        calculator.tap()
        let done = app.buttons["math_keypad_done_button"]
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        let display = app.staticTexts["math_keypad_display"]
        XCTAssertTrue(display.waitForExistence(timeout: 6))
        XCTAssertEqual(display.label, "12+8")
        snap("p3-01a-calculator")
        for key in ["+", "5", "="] {
            let button = app.buttons["keypad_key_" + key]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
        }
        XCTAssertEqual(display.label, "25.00")
        app.buttons["math_keypad_cancel_button"].tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 6))
        XCTAssertEqual(amountField.value as? String, "12+8", "Cancel must not mutate the draft")
        calculator.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        app.buttons["keypad_key_="].tap()
        XCTAssertEqual(display.label, "20.00")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 6))
        XCTAssertEqual(amountField.value as? String, "20.00")

        let expiry = app.buttons["editor_expiry_date_button"]
        // The date row is below the fold. Scroll the foreground form, not the
        // subscription list behind it, until the lazy row becomes accessible.
        for _ in 0..<5 {
            if expiry.exists && expiry.isHittable { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.52))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.25))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        XCTAssertTrue(expiry.waitForExistence(timeout: 8), app.debugDescription)
        expiry.tap()
        let cancelDate = app.buttons["calendar_cancel_button"]
        XCTAssertTrue(cancelDate.waitForExistence(timeout: 8))
        snap("p3-01b-calendar")
        cancelDate.tap()
        XCTAssertTrue(cancelDate.waitForNonExistence(timeout: 6))
        XCTAssertTrue(app.buttons["editor_save_button"].waitForExistence(timeout: 6))
        snap("p3-01-create-form")

        tapToolbarAndWaitDismiss(app.buttons["editor_save_button"], in: app)
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 10))

        // 2. Locate newly created item in list
        let newRow = app.buttons["sub_row_sub-created-1"]
        scrollToElement(newRow, in: app, maxSwipes: 6)
        XCTAssertTrue(newRow.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["P3-云笔记"].waitForExistence(timeout: 6))
        snap("p3-02-created-in-list")

        // 3. Open detail -> EditLoader -> modify name -> Cancel triggers dirty guard
        newRow.tap()
        XCTAssertTrue(app.buttons["detail_edit_button"].waitForExistence(timeout: 8))
        app.buttons["detail_edit_button"].tap()
        sleep(2)

        focusAndType(nameField, "-改", in: app)
        app.buttons["editor_cancel_button"].tap()

        let discardAlert = app.alerts["放弃未保存的更改？"]
        XCTAssertTrue(discardAlert.waitForExistence(timeout: 8))
        let keepEditing = discardAlert.buttons["继续编辑"]
        XCTAssertTrue(keepEditing.waitForExistence(timeout: 4))
        snap("p3-03-dirty-cancel-guard")
        keepEditing.tap()

        // 4. Save edit -> verify detail updates
        tapToolbarAndWaitDismiss(app.buttons["editor_save_button"], in: app)
        let detailName = app.staticTexts["detail_sub_name"]
        XCTAssertTrue(detailName.waitForExistence(timeout: 8))
        XCTAssertTrue(detailName.label.contains("P3-云笔记-改"))
        snap("p3-04-edited-detail")
    }

    func testCloneRenewPaymentEditAndDelete() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        let row = app.buttons["sub_row_sub-shared-1"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()

        // 1. Renew subscription -> scroll to payment history -> verify new payment record appears
        let renewBtn = app.buttons["detail_renew_button"]
        XCTAssertTrue(renewBtn.waitForExistence(timeout: 8))
        renewBtn.tap()
        sleep(2)
        XCTAssertTrue(app.buttons["renew_confirm_button"].waitForExistence(timeout: 6))
        snap("p3-05-renew-sheet")
        tapToolbarAndWaitDismiss(app.buttons["renew_confirm_button"], in: app)
        sleep(1)

        let renewedPay = app.buttons["payment_row_pay-renew-1"]
        scrollToElement(renewedPay, in: app, maxSwipes: 5)
        XCTAssertTrue(renewedPay.waitForExistence(timeout: 8))
        snap("p3-06-after-renew")

        // 2. Edit existing payment record p1
        let payRow = app.buttons["payment_row_p1"]
        scrollToElement(payRow, in: app, maxSwipes: 4)
        if payRow.waitForExistence(timeout: 6) {
            payRow.tap()
            sleep(2)
            let noteField = app.textFields["payment_note_field"]
            focusAndType(noteField, " 已核对", in: app)
            snap("p3-07-payment-editor")
            tapToolbarAndWaitDismiss(app.buttons["payment_save_button"], in: app)
            sleep(1)
        }

        // 3. Clone subscription from detail More menu -> save -> delete clone with name confirm
        app.buttons["detail_more_button"].tap()
        sleep(1)
        let cloneBtn = app.buttons["克隆订阅"].firstMatch
        XCTAssertTrue(cloneBtn.waitForExistence(timeout: 6))
        cloneBtn.tap()
        sleep(2)

        let nameField = app.textFields["editor_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 8))
        XCTAssertTrue((nameField.value as? String)?.contains("副本") == true)
        snap("p3-08-clone-form")
        tapToolbarAndWaitDismiss(app.buttons["editor_save_button"], in: app)

        let detailName = app.staticTexts["detail_sub_name"]
        XCTAssertTrue(detailName.waitForExistence(timeout: 8))
        XCTAssertTrue(detailName.label.contains("副本"))

        sleep(1)
        app.buttons["detail_more_button"].tap()
        sleep(1)
        let deleteBtn = app.buttons["删除订阅"].firstMatch
        XCTAssertTrue(deleteBtn.waitForExistence(timeout: 6))
        deleteBtn.tap()
        let deleteAlert = app.alerts["确定删除此订阅？"]
        XCTAssertTrue(deleteAlert.waitForExistence(timeout: 8))
        let cancelDel = deleteAlert.buttons["取消"]
        XCTAssertTrue(cancelDel.waitForExistence(timeout: 4))
        snap("p3-09-delete-confirm")
        cancelDel.tap()
        XCTAssertTrue(deleteAlert.waitForNonExistence(timeout: 6))
        XCTAssertTrue(detailName.exists, "Canceling delete must keep subscription detail intact")

        // Re-open delete and confirm once
        app.buttons["detail_more_button"].tap()
        sleep(1)
        let deleteBtn2 = app.buttons["删除订阅"].firstMatch
        XCTAssertTrue(deleteBtn2.waitForExistence(timeout: 6))
        deleteBtn2.tap()
        XCTAssertTrue(deleteAlert.waitForExistence(timeout: 8))
        let confirmDel = deleteAlert.buttons["确定删除"]
        XCTAssertTrue(confirmDel.waitForExistence(timeout: 4))
        confirmDel.tap()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 8))
    }

    func testOnceAutoDeleteConfirmAndIconConflict() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture", "--ui-test-modes-scenario"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))

        // 1. Disabled expired once(delete) -> reactivate requires explicit confirmation (top tab, no scroll)
        let inactiveTab = app.buttons["quick_tab_inactive"]
        XCTAssertTrue(inactiveTab.waitForExistence(timeout: 8))
        inactiveTab.tap()

        let expiredOnceRow = app.buttons["sub_row_sub-once-expired-1"]
        XCTAssertTrue(expiredOnceRow.waitForExistence(timeout: 8))
        expiredOnceRow.tap()

        let moreBtn = app.buttons["detail_more_button"]
        XCTAssertTrue(moreBtn.waitForExistence(timeout: 8))
        moreBtn.tap()
        let enableBtn = app.buttons["启用订阅"].firstMatch
        XCTAssertTrue(enableBtn.waitForExistence(timeout: 6))
        enableBtn.tap()

        let reactAlert = app.alerts["启用已过期的一次性订阅？"]
        XCTAssertTrue(reactAlert.waitForExistence(timeout: 8), "Expected expired once reactivation confirmation alert")
        XCTAssertTrue(reactAlert.staticTexts.containing(NSPredicate(format: "label CONTAINS '移入回收站'")).firstMatch.exists)
        snap("r2-03-once-expired-reactivate-confirm")

        let confirmActivate = reactAlert.buttons["detail_confirm_expired_once_activate_button"].exists
            ? reactAlert.buttons["detail_confirm_expired_once_activate_button"]
            : reactAlert.buttons["确认启用"]
        XCTAssertTrue(confirmActivate.waitForExistence(timeout: 4))
        confirmActivate.tap()

        let feedback = app.staticTexts["detail_feedback_banner"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 8))
        XCTAssertTrue(feedback.label.contains("已启用"), "Actual feedback: \(feedback.label)")
        snap("r2-04-once-reactivated")

        // Return to list and switch back to active tab
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 8))
        let allActiveTab = app.buttons["quick_tab_allActive"]
        XCTAssertTrue(allActiveTab.waitForExistence(timeout: 8))
        allActiveTab.tap()

        // 2. Icon 409 conflict real UI flow (server at rev 2, client at rev 1)
        let sharedRow = app.buttons["sub_row_sub-shared-1"]
        XCTAssertTrue(sharedRow.waitForExistence(timeout: 8))
        sharedRow.tap()

        let detailIconBtn = app.buttons["detail_icon_button"]
        XCTAssertTrue(detailIconBtn.waitForExistence(timeout: 8))
        detailIconBtn.tap()

        let playChoice = app.buttons["icon_choice_play"]
        XCTAssertTrue(playChoice.waitForExistence(timeout: 8))
        playChoice.tap()
        app.buttons["icon_confirm"].tap()

        let conflictAlert = app.alerts["图标已被其他设备更新"]
        XCTAssertTrue(conflictAlert.waitForExistence(timeout: 10), "Expected real HTTP 409 icon conflict alert")
        XCTAssertTrue(conflictAlert.buttons["采用服务器版本"].exists)
        XCTAssertTrue(conflictAlert.buttons["保留本机覆盖"].exists)
        snap("r2-05-icon-conflict-409")

        conflictAlert.buttons["保留本机覆盖"].tap()
        XCTAssertTrue(playChoice.waitForNonExistence(timeout: 10))
        let syncedBanner = app.staticTexts["detail_feedback_banner"]
        XCTAssertTrue(syncedBanner.waitForExistence(timeout: 8))
        XCTAssertTrue(syncedBanner.label.contains("图标已同步"), "Actual feedback: \(syncedBanner.label)")
        snap("r2-06-icon-conflict-resolved")

        // Back to list for creating once subscription
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 8))

        // 3. Create once subscription -> auto-delete confirm (cancel once, then confirm)
        XCTAssertTrue(app.buttons["sub_add_button"].waitForExistence(timeout: 8))
        app.buttons["sub_add_button"].tap()
        sleep(1)
        let nameField = app.textFields["editor_name_field"]
        focusAndType(nameField, "UI-一次性流量券", in: app)
        if app.keyboards.firstMatch.exists {
            app.navigationBars.firstMatch.tap()
        }

        let modePicker = app.segmentedControls["editor_mode_picker"]
        scrollToElement(modePicker, in: app, maxSwipes: 4)
        XCTAssertTrue(modePicker.waitForExistence(timeout: 8))
        modePicker.buttons["一次性"].tap()
        sleep(1)

        let saveBtn = app.buttons["editor_save_button"]
        XCTAssertTrue(saveBtn.waitForExistence(timeout: 8))
        saveBtn.tap()

        let onceAlert = app.alerts["到期后移入回收站？"]
        XCTAssertTrue(onceAlert.waitForExistence(timeout: 8), "Expected once auto-delete confirmation alert")
        snap("r2-01-once-delete-confirm")

        // Cancel must keep user inside editor without submitting
        onceAlert.buttons["取消"].tap()
        XCTAssertTrue(onceAlert.waitForNonExistence(timeout: 6))
        XCTAssertTrue(saveBtn.exists, "Canceling once auto-delete alert must stay in editor")

        // Save again and confirm auto-delete
        saveBtn.tap()
        XCTAssertTrue(onceAlert.waitForExistence(timeout: 8))
        let confirmDeleteBtn = onceAlert.buttons["editor_confirm_once_delete_button"].exists
            ? onceAlert.buttons["editor_confirm_once_delete_button"]
            : onceAlert.buttons["确认自动删除"]
        XCTAssertTrue(confirmDeleteBtn.waitForExistence(timeout: 4))
        confirmDeleteBtn.tap()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))
        let onceCreatedLabel = app.staticTexts["UI-一次性流量券"]
        scrollToElement(onceCreatedLabel, in: app, maxSwipes: 6)
        XCTAssertTrue(onceCreatedLabel.waitForExistence(timeout: 8))
        snap("r2-02-once-created")
    }
}
