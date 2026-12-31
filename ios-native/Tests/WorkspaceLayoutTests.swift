import XCTest
@testable import SubsTrackerNative

final class WorkspaceLayoutTests: XCTestCase {
    func testExactOnePointColumnBoundaries() {
        // Default budget: sidebar 220, list 300, detail 420, sep 1 => 2-col 721, 3-col 942
        let m720 = WorkspaceLayout.resolve(windowWidth: 720, windowHeight: 1024)
        XCTAssertEqual(m720.columnMode, .singleStack)
        XCTAssertTrue(m720.usesTabBar)
        XCTAssertFalse(m720.usesSplitShell)

        let m721 = WorkspaceLayout.resolve(windowWidth: 721, windowHeight: 1024)
        XCTAssertEqual(m721.columnMode, .twoColumn)
        XCTAssertFalse(m721.usesTabBar)
        XCTAssertTrue(m721.usesSplitShell)
        XCTAssertFalse(m721.showsPrimarySidebarByDefault)

        let m941 = WorkspaceLayout.resolve(windowWidth: 941, windowHeight: 1024)
        XCTAssertEqual(m941.columnMode, .twoColumn)

        let m942 = WorkspaceLayout.resolve(windowWidth: 942, windowHeight: 1024)
        XCTAssertEqual(m942.columnMode, .threeColumn)
        XCTAssertTrue(m942.showsPrimarySidebarByDefault)
        XCTAssertTrue(m942.usesSplitShell)

        let m722 = WorkspaceLayout.resolve(windowWidth: 722, windowHeight: 1024)
        XCTAssertEqual(m722.columnMode, .twoColumn)
        let m943 = WorkspaceLayout.resolve(windowWidth: 943, windowHeight: 1024)
        XCTAssertEqual(m943.columnMode, .threeColumn)

        // Accessibility budget: sidebar 250, list 340, detail 480, sep 1 => 2-col 821, 3-col 1072
        XCTAssertEqual(WorkspaceLayout.resolve(windowWidth: 820, windowHeight: 1024, isAccessibilityCategory: true).columnMode, .singleStack)
        XCTAssertEqual(WorkspaceLayout.resolve(windowWidth: 821, windowHeight: 1024, isAccessibilityCategory: true).columnMode, .twoColumn)
        XCTAssertEqual(WorkspaceLayout.resolve(windowWidth: 822, windowHeight: 1024, isAccessibilityCategory: true).columnMode, .twoColumn)
        XCTAssertEqual(WorkspaceLayout.resolve(windowWidth: 1071, windowHeight: 1024, isAccessibilityCategory: true).columnMode, .twoColumn)
        XCTAssertEqual(WorkspaceLayout.resolve(windowWidth: 1072, windowHeight: 1024, isAccessibilityCategory: true).columnMode, .threeColumn)
        XCTAssertEqual(WorkspaceLayout.resolve(windowWidth: 1073, windowHeight: 1024, isAccessibilityCategory: true).columnMode, .threeColumn)
    }

    func testSafeAreaAndSystemSidebarDeduction() {
        // 960 - 20 - 20 = 920 -> downgrades from threeColumn to twoColumn
        let deducted = WorkspaceLayout.resolve(
            windowWidth: 960,
            windowHeight: 800,
            safeAreaLeading: 20,
            safeAreaTrailing: 20
        )
        XCTAssertEqual(deducted.availableWidth, 920)
        XCTAssertEqual(deducted.columnMode, .twoColumn)

        // System sidebar width reduces contentWidth for dashboard metrics & charts
        let withSidebar = WorkspaceLayout.resolve(
            windowWidth: 1100,
            windowHeight: 800,
            systemSidebarWidth: 260
        )
        XCTAssertEqual(withSidebar.contentWidth, 839)
        XCTAssertEqual(withSidebar.columnMode, .threeColumn)
        XCTAssertEqual(withSidebar.dashboardMetricColumns, 2)
        XCTAssertTrue(withSidebar.chartsSideBySide)

        // Wider-than-budget system sidebar leaves < 721pt -> MUST downgrade threeColumn -> twoColumn
        let crampedBySidebar = WorkspaceLayout.resolve(
            windowWidth: 960,
            windowHeight: 800,
            systemSidebarWidth: 280
        )
        XCTAssertEqual(crampedBySidebar.contentWidth, 679)
        XCTAssertEqual(crampedBySidebar.columnMode, .twoColumn)

        // Safe area + keyboard visibility never thrash horizontal column mode
        let kbHidden = WorkspaceLayout.resolve(windowWidth: 942, windowHeight: 1024, isKeyboardVisible: false)
        let kbShown = WorkspaceLayout.resolve(windowWidth: 942, windowHeight: 620, isKeyboardVisible: true)
        XCTAssertEqual(kbHidden.columnMode, .threeColumn)
        XCTAssertEqual(kbShown.columnMode, .threeColumn)
    }

    func testAccessibilityDynamicTypePrioritizesReadability() {
        let normal942 = WorkspaceLayout.resolve(windowWidth: 942, windowHeight: 1024, isAccessibilityCategory: false)
        let ax942 = WorkspaceLayout.resolve(windowWidth: 942, windowHeight: 1024, isAccessibilityCategory: true)
        XCTAssertEqual(normal942.columnMode, .threeColumn)
        XCTAssertEqual(ax942.columnMode, .twoColumn)

        let normal721 = WorkspaceLayout.resolve(windowWidth: 721, windowHeight: 1024, isAccessibilityCategory: false)
        let ax721 = WorkspaceLayout.resolve(windowWidth: 721, windowHeight: 1024, isAccessibilityCategory: true)
        XCTAssertEqual(normal721.columnMode, .twoColumn)
        XCTAssertEqual(ax721.columnMode, .singleStack)

        let axLarge = WorkspaceLayout.resolve(windowWidth: 900, windowHeight: 1024, isAccessibilityCategory: true)
        XCTAssertFalse(axLarge.chartsSideBySide)
        XCTAssertLessThanOrEqual(axLarge.editorFormMaxWidth, 680)
    }

    func testOrientationIndependenceSameWidthSameMode() {
        let portrait = WorkspaceLayout.resolve(windowWidth: 768, windowHeight: 1024)
        let landscapeShort = WorkspaceLayout.resolve(windowWidth: 768, windowHeight: 600)
        XCTAssertEqual(portrait.columnMode, .twoColumn)
        XCTAssertEqual(landscapeShort.columnMode, .twoColumn)
        XCTAssertEqual(portrait.columnMode, landscapeShort.columnMode)
    }

    func testContinuousResizeSweepIsMonotonicWithoutOscillation() {
        var lastRank = -1
        func rank(_ mode: WorkspaceColumnMode) -> Int {
            switch mode {
            case .singleStack: return 0
            case .twoColumn: return 1
            case .threeColumn: return 2
            }
        }
        var w: CGFloat = 320
        while w <= 1366 {
            let m = WorkspaceLayout.resolve(windowWidth: w, windowHeight: 820)
            let r = rank(m.columnMode)
            XCTAssertGreaterThanOrEqual(r, lastRank, "Mode regressed while growing width to \(w)")
            XCTAssertEqual(m.usesTabBar, !m.usesSplitShell)
            lastRank = r
            w += 11
        }
        while w >= 320 {
            let m = WorkspaceLayout.resolve(windowWidth: w, windowHeight: 820)
            let r = rank(m.columnMode)
            XCTAssertLessThanOrEqual(r, lastRank, "Mode jumped up while shrinking width to \(w)")
            XCTAssertEqual(m.usesTabBar, !m.usesSplitShell)
            lastRank = r
            w -= 11
        }
    }

    func testDashboardColumnsAndFormMaxWidths() {
        let phone = WorkspaceLayout.resolve(windowWidth: 390, windowHeight: 844)
        XCTAssertEqual(phone.dashboardMetricColumns, 2)
        XCTAssertEqual(WorkspaceLayout.resolve(windowWidth: 350, windowHeight: 700).dashboardMetricColumns, 1)
        XCTAssertEqual(WorkspaceLayout.resolve(windowWidth: 390, windowHeight: 844, isAccessibilityCategory: true).dashboardMetricColumns, 1)
        XCTAssertFalse(phone.chartsSideBySide)
        XCTAssertEqual(phone.editorFormMaxWidth, 390)
        XCTAssertEqual(phone.loginFormMaxWidth, 390)

        let mid = WorkspaceLayout.resolve(windowWidth: 740, windowHeight: 900)
        XCTAssertEqual(mid.dashboardMetricColumns, 2)
        XCTAssertFalse(mid.chartsSideBySide)
        XCTAssertTrue(mid.editorFormMaxWidth >= 540 && mid.editorFormMaxWidth <= 680)
        XCTAssertEqual(mid.loginFormMaxWidth, 480)

        let wide = WorkspaceLayout.resolve(windowWidth: 1194, windowHeight: 834)
        XCTAssertEqual(wide.dashboardMetricColumns, 3)
        XCTAssertTrue(wide.chartsSideBySide)
        XCTAssertTrue(wide.editorFormMaxWidth >= 540 && wide.editorFormMaxWidth <= 680)
        XCTAssertEqual(wide.loginFormMaxWidth, 480)
    }
}
