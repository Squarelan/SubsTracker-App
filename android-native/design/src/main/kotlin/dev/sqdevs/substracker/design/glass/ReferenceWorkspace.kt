package dev.sqdevs.substracker.design.glass

import androidx.compose.runtime.compositionLocalOf

/**
 * Pure width/accessibility-based workspace layout engine matching
 * iOS e5d42dc `WorkspaceLayout.swift` and `tools/layout.py`.
 * Never alters `AdaptiveLayout` constants used by NATIVE mode.
 */
/** Test-only override for simulating single-Activity window resizing (P17/P18/P19/P22). */
val LocalDebugWindowWidthDp = compositionLocalOf<Int?> { null }

data class RefColumns(
    val count: Int,
    val rail: Int,
    val list: Int,
    val detail: Int,
) {
    val bottomTabs: Boolean get() = count == 1
    val usesSplitShell: Boolean get() = count >= 2
    val showsPrimarySidebarByDefault: Boolean get() = count == 3
}

data class RefWorkspaceMetrics(
    val windowWidth: Int,
    val availableWidth: Int,
    val columns: RefColumns,
    val dashboardCanvas: Int,
    val dashboardMetricColumns: Int,
    val chartsSideBySide: Boolean,
    val isAccessibility: Boolean,
    val systemSidebarWidth: Int = 0,
) {
    val editorFormMaxWidth: Int
        get() {
            if (availableWidth < 540) return availableWidth
            return minOf(availableWidth, if (isAccessibility) 680 else 620)
        }

    val loginFormMaxWidth: Int
        get() {
            val cap = if (isAccessibility) 520 else 480
            return if (availableWidth >= cap) cap else availableWidth
        }
}

/**
 * Exact formula from `tools/layout.py` & `docs/superpowers/plans/2027-01-03-android-ios-parity.md`.
 * Invariant: rail + list + detail + (count - 1) == max(0, width).
 */
fun refColumns(width: Int, large: Boolean = false): RefColumns {
    val w = width.coerceAtLeast(0)
    val minRail = if (large) 250 else 220
    val minList = if (large) 340 else 300
    val minDetail = if (large) 480 else 420
    val need = minList + minDetail + 1
    if (w < need) return RefColumns(1, 0, 0, w)
    val three = w >= need + minRail + 1
    val rail = if (three) minOf(maxOf(minRail, 224), w - need - 1) else 0
    val available = w - rail - if (three) 1 else 0
    val list = minOf(390, available - minDetail - 1)
    return RefColumns(if (three) 3 else 2, rail, list, available - list - 1)
}

object ReferenceWorkspace {
    fun resolve(
        windowWidth: Int,
        safeAreaLeading: Int = 0,
        safeAreaTrailing: Int = 0,
        systemSidebarWidth: Int = 0,
        large: Boolean = false,
    ): RefWorkspaceMetrics {
        val usable = (windowWidth - safeAreaLeading.coerceAtLeast(0) - safeAreaTrailing.coerceAtLeast(0)).coerceAtLeast(0)
        val minList = if (large) 340 else 300
        val minDetail = if (large) 480 else 420
        val needTwo = minList + minDetail + 1

        val cols = if (systemSidebarWidth > 0) {
            val remaining = (usable - systemSidebarWidth - 1).coerceAtLeast(0)
            if (remaining >= needTwo) {
                val list = minOf(390, remaining - minDetail - 1)
                RefColumns(3, systemSidebarWidth, list, remaining - list - 1)
            } else if (usable >= needTwo) {
                val list = minOf(390, usable - minDetail - 1)
                RefColumns(2, 0, list, usable - list - 1)
            } else {
                RefColumns(1, 0, 0, usable)
            }
        } else {
            refColumns(usable, large)
        }

        val canvas = if (cols.count == 3) {
            (usable - cols.rail - 1).coerceAtLeast(0)
        } else {
            usable
        }
        val metricCols = when {
            large -> if (canvas >= 780) 2 else 1
            canvas >= 860 -> 3
            canvas >= 360 -> 2
            else -> 1
        }
        val parallelCharts = !large && canvas >= 760
        return RefWorkspaceMetrics(
            windowWidth = windowWidth.coerceAtLeast(0),
            availableWidth = usable,
            columns = cols,
            dashboardCanvas = canvas,
            dashboardMetricColumns = metricCols,
            chartsSideBySide = parallelCharts,
            isAccessibility = large,
            systemSidebarWidth = systemSidebarWidth.coerceAtLeast(0),
        )
    }

    /**
     * Vertical separating hinge projection: avoids drawing interactive content across the hinge
     * and falls back to single-stack if either side cannot fit its minimum column width.
     */
    fun resolveWithFold(
        windowWidth: Int,
        fold: FoldInfo,
        large: Boolean = false,
    ): RefWorkspaceMetrics {
        if (!fold.halfOpened || !fold.verticalHinge || !fold.separating || !fold.hasHinge) {
            return resolve(windowWidth = windowWidth, large = large)
        }
        val left = fold.hingeLeftDp.toInt().coerceAtLeast(0)
        val right = (windowWidth - fold.hingeRightDp.toInt()).coerceAtLeast(0)
        val minList = if (large) 340 else 300
        val minDetail = if (large) 480 else 420
        if (left >= minList && right >= minDetail) {
            val cols = RefColumns(count = 2, rail = 0, list = left, detail = right)
            val canvas = windowWidth.coerceAtLeast(0)
            return RefWorkspaceMetrics(
                windowWidth = canvas,
                availableWidth = canvas,
                columns = cols,
                dashboardCanvas = canvas,
                dashboardMetricColumns = when {
                    large -> if (canvas >= 780) 2 else 1
                    canvas >= 860 -> 3
                    canvas >= 360 -> 2
                    else -> 1
                },
                chartsSideBySide = !large && canvas >= 760,
                isAccessibility = large,
            )
        }
        return resolve(windowWidth = left.coerceAtLeast(right), large = large)
    }
}
