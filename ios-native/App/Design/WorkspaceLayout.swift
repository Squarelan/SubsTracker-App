import SwiftUI

public enum WorkspaceColumnMode: String, Equatable, Sendable {
    case singleStack
    case twoColumn
    case threeColumn
}

public struct WorkspaceLayoutBudget: Equatable, Sendable {
    public let primarySidebar: CGFloat
    public let listColumn: CGFloat
    public let detailColumn: CGFloat
    public let separatorWidth: CGFloat

    public init(
        primarySidebar: CGFloat = 220,
        listColumn: CGFloat = 300,
        detailColumn: CGFloat = 420,
        separatorWidth: CGFloat = 1
    ) {
        self.primarySidebar = primarySidebar
        self.listColumn = listColumn
        self.detailColumn = detailColumn
        self.separatorWidth = separatorWidth
    }

    public static let standard = WorkspaceLayoutBudget(
        primarySidebar: 220,
        listColumn: 300,
        detailColumn: 420,
        separatorWidth: 1
    )

    public static let accessibility = WorkspaceLayoutBudget(
        primarySidebar: 250,
        listColumn: 340,
        detailColumn: 480,
        separatorWidth: 1
    )

    public var twoColumnMinimum: CGFloat {
        listColumn + detailColumn + separatorWidth
    }

    public var threeColumnMinimum: CGFloat {
        primarySidebar + listColumn + detailColumn + separatorWidth * 2
    }
}

public struct WorkspaceLayoutMetrics: Equatable, Sendable {
    public let windowWidth: CGFloat
    public let windowHeight: CGFloat
    public let availableWidth: CGFloat
    public let contentWidth: CGFloat
    public let columnMode: WorkspaceColumnMode
    public let budget: WorkspaceLayoutBudget
    public let isAccessibilityCategory: Bool
    public let isKeyboardVisible: Bool

    public var showsPrimarySidebarByDefault: Bool {
        columnMode == .threeColumn
    }

    public var usesSplitShell: Bool {
        columnMode != .singleStack
    }

    public var usesTabBar: Bool {
        columnMode == .singleStack
    }

    public var dashboardMetricColumns: Int {
        if isAccessibilityCategory {
            return contentWidth >= 780 ? 2 : 1
        }
        if contentWidth >= 860 { return 3 }
        if contentWidth >= 520 { return 2 }
        return 1
    }

    public var chartsSideBySide: Bool {
        !isAccessibilityCategory && contentWidth >= 760
    }

    public var editorFormMaxWidth: CGFloat {
        guard availableWidth >= 540 else { return availableWidth }
        let cap: CGFloat = isAccessibilityCategory ? 680 : 620
        return min(availableWidth, cap)
    }

    public var loginFormMaxWidth: CGFloat {
        let cap: CGFloat = isAccessibilityCategory ? 520 : 480
        return availableWidth >= cap ? cap : availableWidth
    }
}

/// Pure width/accessibility-based workspace layout engine.
/// Never relies on device idiom or portrait/landscape orientation alone.
public enum WorkspaceLayout {
    public static func resolve(
        windowWidth: CGFloat,
        windowHeight: CGFloat,
        safeAreaLeading: CGFloat = 0,
        safeAreaTrailing: CGFloat = 0,
        systemSidebarWidth: CGFloat = 0,
        isAccessibilityCategory: Bool = false,
        isKeyboardVisible: Bool = false,
        budget: WorkspaceLayoutBudget? = nil
    ) -> WorkspaceLayoutMetrics {
        let effectiveBudget = budget ?? (isAccessibilityCategory ? .accessibility : .standard)
        let usable = max(0, windowWidth - max(0, safeAreaLeading) - max(0, safeAreaTrailing))

        let mode: WorkspaceColumnMode
        if systemSidebarWidth > 0 {
            let remaining = max(0, usable - systemSidebarWidth - effectiveBudget.separatorWidth)
            if remaining >= effectiveBudget.twoColumnMinimum {
                mode = .threeColumn
            } else if usable >= effectiveBudget.twoColumnMinimum {
                mode = .twoColumn
            } else {
                mode = .singleStack
            }
        } else if usable >= effectiveBudget.threeColumnMinimum {
            mode = .threeColumn
        } else if usable >= effectiveBudget.twoColumnMinimum {
            mode = .twoColumn
        } else {
            mode = .singleStack
        }

        let contentWidth: CGFloat
        if systemSidebarWidth > 0 {
            contentWidth = max(0, usable - systemSidebarWidth - effectiveBudget.separatorWidth)
        } else if mode == .threeColumn {
            contentWidth = max(0, usable - effectiveBudget.primarySidebar - effectiveBudget.separatorWidth)
        } else {
            contentWidth = usable
        }

        return WorkspaceLayoutMetrics(
            windowWidth: max(0, windowWidth),
            windowHeight: max(0, windowHeight),
            availableWidth: usable,
            contentWidth: contentWidth,
            columnMode: mode,
            budget: effectiveBudget,
            isAccessibilityCategory: isAccessibilityCategory,
            isKeyboardVisible: isKeyboardVisible
        )
    }
}

private struct WorkspaceLayoutMetricsKey: EnvironmentKey {
    static let defaultValue = WorkspaceLayout.resolve(windowWidth: 390, windowHeight: 844)
}

public extension EnvironmentValues {
    var workspaceLayoutMetrics: WorkspaceLayoutMetrics {
        get { self[WorkspaceLayoutMetricsKey.self] }
        set { self[WorkspaceLayoutMetricsKey.self] = newValue }
    }
}

/// Centers and caps form/card content cleanly on wide windows while remaining full-width on narrow windows.
struct CenteredAdaptiveFormWidth: ViewModifier {
    let maxWidth: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

extension View {
    func centeredAdaptiveMaxWidth(_ maxWidth: CGFloat) -> some View {
        modifier(CenteredAdaptiveFormWidth(maxWidth: maxWidth))
    }
}
