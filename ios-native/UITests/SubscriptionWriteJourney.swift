import XCTest

final class SubscriptionWriteJourney: XCTestCase {
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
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
        let nameField = app.textFields["editor_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 8))
        nameField.tap()
        nameField.typeText("P3-云笔记")

        let amountField = app.textFields["editor_amount_field"]
        amountField.tap()
        amountField.typeText("12+8")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '20.00'")).firstMatch.waitForExistence(timeout: 5))
        snap("p3-01-create-form")

        app.buttons["editor_save_button"].tap()
        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 8))

        // 2. Locate newly created item in list
        let newRow = app.buttons["sub_row_sub-created-1"]
        XCTAssertTrue(newRow.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["P3-云笔记"].waitForExistence(timeout: 6))
        snap("p3-02-created-in-list")

        // 3. Open detail -> EditLoader -> modify name -> Cancel triggers dirty guard
        newRow.tap()
        XCTAssertTrue(app.buttons["detail_edit_button"].waitForExistence(timeout: 8))
        app.buttons["detail_edit_button"].tap()

        XCTAssertTrue(nameField.waitForExistence(timeout: 8))
        nameField.tap()
        nameField.typeText("-改")
        app.buttons["editor_cancel_button"].tap()

        let keepEditing = app.buttons["editor_keep_editing_button"]
        XCTAssertTrue(keepEditing.waitForExistence(timeout: 5))
        snap("p3-03-dirty-cancel-guard")
        keepEditing.tap()

        // 4. Save edit -> verify detail updates
        app.buttons["editor_save_button"].tap()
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

        // 1. Renew subscription -> new payment record appears
        let renewBtn = app.buttons["detail_renew_button"]
        XCTAssertTrue(renewBtn.waitForExistence(timeout: 8))
        renewBtn.tap()
        XCTAssertTrue(app.buttons["renew_confirm_button"].waitForExistence(timeout: 6))
        snap("p3-05-renew-sheet")
        app.buttons["renew_confirm_button"].tap()
        XCTAssertTrue(app.buttons["payment_row_pay-renew-1"].waitForExistence(timeout: 8))
        snap("p3-06-after-renew")

        // 2. Edit existing payment record p1
        let payRow = app.buttons["payment_row_p1"]
        if payRow.waitForExistence(timeout: 6) {
            payRow.tap()
            let noteField = app.textFields["payment_note_field"]
            XCTAssertTrue(noteField.waitForExistence(timeout: 6))
            noteField.tap()
            noteField.typeText(" 已核对")
            snap("p3-07-payment-editor")
            app.buttons["payment_save_button"].tap()
            XCTAssertTrue(app.buttons["detail_renew_button"].waitForExistence(timeout: 6))
        }

        // 3. Clone subscription from detail More menu -> save -> delete clone with name confirm
        app.buttons["detail_more_button"].tap()
        let cloneBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS '克隆订阅'")).firstMatch
        XCTAssertTrue(cloneBtn.waitForExistence(timeout: 6))
        cloneBtn.tap()

        let nameField = app.textFields["editor_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 8))
        XCTAssertTrue((nameField.value as? String)?.contains("副本") == true)
        snap("p3-08-clone-form")
        app.buttons["editor_save_button"].tap()

        let detailName = app.staticTexts["detail_sub_name"]
        XCTAssertTrue(detailName.waitForExistence(timeout: 8))
        XCTAssertTrue(detailName.label.contains("副本"))

        app.buttons["detail_more_button"].tap()
        let deleteBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS '删除订阅'")).firstMatch
        XCTAssertTrue(deleteBtn.waitForExistence(timeout: 6))
        deleteBtn.tap()
        let confirmDel = app.buttons["detail_delete_confirm_button"]
        XCTAssertTrue(confirmDel.waitForExistence(timeout: 5))
        snap("p3-09-delete-confirm")
        confirmDel.tap()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 8))
    }
}
