package dev.sqdevs.substracker.design.theme

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * UI experience mode injected from `app` BuildConfig into `design` & `feature` modules
 * so feature modules never depend on `app` and default Native mode remains untouched.
 */
enum class UiExperienceMode {
    NATIVE,
    IOS_PARITY,
}

val LocalUiExperienceMode = staticCompositionLocalOf { UiExperienceMode.NATIVE }

/**
 * Exact visual measurements & palette tokens derived from SubsTracker iOS e5d42dc
 * (`01-design.md`, M37/M43/M47/M48, P01/P03).
 */
@Immutable
data class IosRefPalette(
    val groupedBackground: Color,
    val groupedSurface: Color,
    val elevatedSurface: Color,
    val accent: Color,
    val separator: Color,
    val label: Color,
    val secondaryLabel: Color,
    val tertiaryLabel: Color,
    val rowSelected: Color,
    val sidebarSelectedFill: Color,
    val fillTertiary: Color,
    val dockPillResting: Color,
    val dockShellTint: Color,
    val destructive: Color,
    val warning: Color,
    val positive: Color,
)

object IosReferenceTokens {
    // Layout measurements (dp) from 01-design.md
    val OuterMargin = 16.dp
    val RowHorizontalPadding = 20.dp
    val ListIconSize = 38.dp
    val ListIconRadius = 10.dp
    val ListIconTextGap = 10.dp
    val ListDividerStart = 68.dp // RowHorizontalPadding(20) + Icon(38) + Gap(10)
    val CardRadius = 26.dp
    val GroupedCardRadius = 20.dp
    val SettingsIconSize = 28.dp
    val SettingsIconRadius = 7.dp
    val FilterChipVisualHeight = 32.dp
    val FilterChipTouchHeight = 48.dp
    val FilterChipGap = 6.dp
    val DetailPrimaryMaxWidth = 280.dp
    val DetailActionSize = 44.dp
    val DetailActionGap = 10.dp
    val SidebarCapsuleInsetH = 4.dp
    val SidebarCapsuleInsetV = 2.dp
    val ModalMaxWidthRegular = 620.dp
    val ModalMaxWidthAccessibility = 680.dp
    val LoginMaxWidthRegular = 480.dp
    val LoginMaxWidthAccessibility = 520.dp
    val SeparatorThickness = 0.5.dp

    // Measured iOS colors
    val AccentBlue = Color(0xFF0A85FF)
    val AccentBlueDark = Color(0xFF0A84FF)

    val LightPalette = IosRefPalette(
        groupedBackground = Color(0xFFF2F2F7),
        groupedSurface = Color(0xFFFFFFFF),
        elevatedSurface = Color(0xFFFFFFFF),
        accent = AccentBlue,
        separator = Color(0x1F3C3C43),
        label = Color(0xFF000000),
        secondaryLabel = Color(0x993C3C43),
        tertiaryLabel = Color(0x663C3C43),
        rowSelected = Color(0xFFD2E3F8),
        sidebarSelectedFill = AccentBlue.copy(alpha = 0.14f),
        fillTertiary = Color(0x1F767680),
        dockPillResting = Color(0xFFE3E4E9),
        dockShellTint = Color(0xCCF7F7FA),
        destructive = Color(0xFFFF3B30),
        warning = Color(0xFFFF9500),
        positive = Color(0xFF34C759),
    )

    val DarkPalette = IosRefPalette(
        groupedBackground = Color(0xFF000000),
        groupedSurface = Color(0xFF1C1C1E),
        elevatedSurface = Color(0xFF2C2C2E),
        accent = AccentBlueDark,
        separator = Color(0x3D545458),
        label = Color(0xFFFFFFFF),
        secondaryLabel = Color(0x99EBEBF5),
        tertiaryLabel = Color(0x66EBEBF5),
        rowSelected = AccentBlueDark.copy(alpha = 0.24f),
        sidebarSelectedFill = AccentBlueDark.copy(alpha = 0.22f),
        fillTertiary = Color(0x3D767680),
        dockPillResting = Color(0xFF38383A),
        dockShellTint = Color(0xCC1E1E22),
        destructive = Color(0xFFFF453A),
        warning = Color(0xFFFF9F0A),
        positive = Color(0xFF30D158),
    )

    fun palette(dark: Boolean): IosRefPalette = if (dark) DarkPalette else LightPalette

    // Typography scale (tabular numerals for amounts & dates)
    val LargeTitle = TextStyle(fontSize = 34.sp, lineHeight = 41.sp, fontWeight = FontWeight.Bold)
    val InlineTitle = TextStyle(fontSize = 17.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold)
    val Body = TextStyle(fontSize = 17.sp, lineHeight = 22.sp, fontWeight = FontWeight.Normal)
    val BodyMedium = TextStyle(fontSize = 17.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold)
    val Subheadline = TextStyle(fontSize = 15.sp, lineHeight = 20.sp, fontWeight = FontWeight.Medium)
    val Caption = TextStyle(fontSize = 12.sp, lineHeight = 16.sp, fontWeight = FontWeight.Normal)
    val TabularAmount = TextStyle(fontSize = 16.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum")
    val TabularDate = TextStyle(fontSize = 13.sp, lineHeight = 18.sp, fontWeight = FontWeight.Normal, fontFeatureSettings = "tnum")
    val TabularHeroAmount = TextStyle(fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold, fontFeatureSettings = "tnum")
}
