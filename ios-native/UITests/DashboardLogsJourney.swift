import XCTest

final class DashboardLogsJourney: XCTestCase {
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

    func testDashboardChartsDrilldownAndLogsFilterRedaction() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-fixture"]
        app.launch()

        XCTAssertTrue(app.navigationBars["订阅"].waitForExistence(timeout: 12))

        // 1. Dashboard overview with Swift Charts
        app.tabBars.buttons["仪表盘"].tap()
        XCTAssertTrue(app.navigationBars["仪表盘"].waitForExistence(timeout: 10))
        let due7Btn = app.buttons["dashboard_due7_button"]
        XCTAssertTrue(due7Btn.waitForExistence(timeout: 10))
        sleep(1)
        snap("p5-01-dashboard-overview")

        // 2. Due7 drill-down -> detail -> back to dashboard
        due7Btn.tap()
        XCTAssertTrue(app.navigationBars["7 天内到期"].waitForExistence(timeout: 8))
        let firstDue7 = app.buttons["due7_row_sub-shared-1"]
        XCTAssertTrue(firstDue7.waitForExistence(timeout: 8))
        snap("p5-02-dashboard-due7")

        firstDue7.tap()
        XCTAssertTrue(app.staticTexts["detail_sub_name"].waitForExistence(timeout: 8))
        snap("p5-03-dashboard-detail-drilldown")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["7 天内到期"].waitForExistence(timeout: 8))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 3. Logs center: expand first notification log -> verify secret redacted -> copy summary
        app.tabBars.buttons["日志"].tap()
        XCTAssertTrue(app.navigationBars["日志"].waitForExistence(timeout: 10))
        let firstLog = app.buttons["notify_log_row_A-log-fail-1"]
        XCTAssertTrue(firstLog.waitForExistence(timeout: 10))
        firstLog.tap()
        sleep(1)

        // Ensure raw secret never leaks in UI text
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'SUPER_SECRET_123'")).firstMatch.exists)
        let copyBtn = app.buttons["logs_copy_redacted_A-log-fail-1"]
        XCTAssertTrue(copyBtn.waitForExistence(timeout: 6))
        copyBtn.tap()
        sleep(1)
        snap("p5-04-logs-notify-expanded")

        // 4. Cursor pagination + filter sheet
        let loadMore = app.buttons["logs_load_more_button"]
        if loadMore.waitForExistence(timeout: 6) {
            loadMore.tap()
            XCTAssertTrue(app.buttons["notify_log_row_A-log-p2-1"].waitForExistence(timeout: 8))
        }

        app.buttons["logs_filter_button"].tap()
        sleep(1)
        let failedSeg = app.buttons["失败"]
        if failedSeg.waitForExistence(timeout: 6) {
            failedSeg.tap()
        }
        app.buttons["logs_filter_apply_button"].tap()
        sleep(1)
        snap("p5-05-logs-filtered")

        // 5. Scheduler logs segment
        let seg = app.segmentedControls["logs_segment_picker"]
        XCTAssertTrue(seg.waitForExistence(timeout: 6))
        seg.buttons["调度日志"].tap()
        sleep(2)
        snap("p5-06-logs-scheduler")
    }
}
