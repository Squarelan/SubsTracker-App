import XCTest

final class PadAnalyticsJourney: XCTestCase {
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

    func testPadDashboardSplitAndLogsSplit() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()

        XCTAssertTrue(app.buttons["sidebar_tab_dashboard"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.tabBars.firstMatch.exists, "iPad wide split view must not render a TabBar")

        // 1. Wide Dashboard (2-col sidebar + full canvas detail) with side-by-side charts
        tapSidebarTab("sidebar_tab_dashboard", in: app)
        let due7Btn = app.buttons["dashboard_due7_button"]
        XCTAssertTrue(due7Btn.waitForExistence(timeout: 10))
        sleep(1)
        let sideBySide = app.descendants(matching: .any)["dashboard_side_by_side_charts"]
        if !sideBySide.exists { app.swipeUp() }
        XCTAssertTrue(sideBySide.waitForExistence(timeout: 6), "Expected side-by-side charts on wide iPad Dashboard")
        snap("p8-b3-01-dashboard-wide")

        // Scroll back up if needed and drill into Due7 -> detail -> back
        if !due7Btn.isHittable { app.swipeDown() }
        XCTAssertTrue(due7Btn.waitForExistence(timeout: 6))
        due7Btn.tap()
        let firstDue7 = app.buttons["due7_row_sub-shared-1"]
        XCTAssertTrue(firstDue7.waitForExistence(timeout: 8))
        firstDue7.tap()
        XCTAssertTrue(app.staticTexts["detail_sub_name"].waitForExistence(timeout: 8))
        snap("p8-b3-02-dashboard-drilldown")
        // The first button on a split view toggles the sidebar on iPadOS 27.
        // The native back button exposes the previous title or a localized Back label.
        let back = app.navigationBars.buttons.matching(NSPredicate(
            format: "label CONTAINS %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@ OR identifier == %@",
            "7 天内到期", "Back", "返回", "Back"
        )).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8), app.navigationBars.debugDescription)
        back.tap()
        XCTAssertTrue(app.navigationBars["7 天内到期"].waitForExistence(timeout: 8))
        XCTAssertTrue(firstDue7.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["detail_sub_name"].exists)

        // 2. Logs 2-column split: select notify log -> inspect redacted detail -> copy
        tapSidebarTab("sidebar_tab_logs", in: app)
        let okRow = app.buttons["notify_log_row_A-log-ok-1"]
        XCTAssertTrue(okRow.waitForExistence(timeout: 10))
        okRow.tap()

        let copyBtn = app.buttons["logs_copy_redacted_A-log-ok-1"]
        XCTAssertTrue(copyBtn.waitForExistence(timeout: 8))
        copyBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["logs_copy_toast"].waitForExistence(timeout: 6))
        snap("p8-b3-03-logs-notify-split")

        // 3. Pagination preserves selected log in right pane
        let loadMore = app.buttons["logs_load_more_button"]
        if loadMore.waitForExistence(timeout: 6) {
            loadMore.tap()
            XCTAssertTrue(app.buttons["notify_log_row_A-log-p2-1"].waitForExistence(timeout: 8))
            XCTAssertTrue(copyBtn.exists, "Pagination must preserve selected notify log in right detail pane")
        }

        // 4. Filter invalidates selected ok log -> right pane clears cleanly to empty state
        let filterBtn = app.buttons["logs_filter_button"]
        XCTAssertTrue(filterBtn.waitForExistence(timeout: 6))
        filterBtn.tap()
        let failedSeg = app.buttons["失败"]
        if failedSeg.waitForExistence(timeout: 6) {
            failedSeg.tap()
        }
        app.buttons["logs_filter_apply_button"].tap()
        sleep(1)
        XCTAssertTrue(app.buttons["notify_log_row_A-log-fail-1"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'SUPER_SECRET_123'")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["logs_detail_empty_state"].waitForExistence(timeout: 6), "Filtering out selected log must clear stale detail pane")
        snap("p8-b3-04-logs-filtered")

        // 5. Switch to scheduler logs -> select sch-1 -> verify detail pane updates
        let seg = app.segmentedControls["logs_segment_picker"]
        XCTAssertTrue(seg.waitForExistence(timeout: 6))
        seg.buttons["调度日志"].tap()
        let schRow = app.buttons["scheduler_log_row_sch-1"]
        XCTAssertTrue(schRow.waitForExistence(timeout: 8))
        schRow.tap()
        XCTAssertTrue(app.descendants(matching: .any)["scheduler_log_detail_sch-1"].waitForExistence(timeout: 6))
        snap("p8-b3-05-logs-scheduler-split")
    }
}
