package dev.sqdevs.substracker.design.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.text.selection.LocalTextSelectionColors
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import top.yukonga.miuix.kmp.theme.Colors
import top.yukonga.miuix.kmp.theme.MiuixTheme
import top.yukonga.miuix.kmp.theme.darkColorScheme
import top.yukonga.miuix.kmp.theme.lightColorScheme

enum class AppThemePreset(
    val id: String, val label: String,
    val accent: Long, val darkAccent: Long,
    val lightSurface: Long, val lightBg: Long,
    val darkSurface: Long, val darkBg: Long,
) {
    VERCEL_BLACK("vercel-black", "Vercel 纯黑", 0xFF145ED4, 0xFF77B3FF, 0xFFFFFFFF, 0xFFF5F6F8, 0xFF16181D, 0xFF000000),
    GRAPHITE_GRAY("graphite-gray", "石墨深灰", 0xFF4B5563, 0xFF9CA3AF, 0xFFFFFFFF, 0xFFF2F3F5, 0xFF191B20, 0xFF08090B),
    CLASSIC_BLUE_BLACK("classic-blue-black", "经典蓝黑", 0xFF145ED4, 0xFF77B3FF, 0xFFFFFFFF, 0xFFF4F6FA, 0xFF121B2B, 0xFF060B14),
    WARM_BLACK("warm-black", "暖黑", 0xFFB45309, 0xFFFBBF24, 0xFFFFFDF9, 0xFFF4F0E8, 0xFF1C1613, 0xFF0C0907),
    COOL_BLACK("cool-black", "冷黑", 0xFF0E7490, 0xFF38BDF8, 0xFFFFFFFF, 0xFFF0F6F9, 0xFF101C24, 0xFF060D12);

    fun accentColor(dark: Boolean): Color = Color(if (dark) darkAccent else accent)
    fun background(dark: Boolean): Color = Color(if (dark) darkBg else lightBg)
    fun surface(dark: Boolean): Color = Color(if (dark) darkSurface else lightSurface)
    companion object { fun fromId(id: String?): AppThemePreset = entries.firstOrNull { it.id == id } ?: VERCEL_BLACK }
}

@Immutable
data class AppSemanticColors(
    val online: Color, val onlineSoft: Color, val amber: Color, val amberSoft: Color,
    val danger: Color, val dangerSoft: Color, val cardSurface: Color,
    val border: Color, val borderHover: Color, val secondaryText: Color, val tertiaryText: Color,
    val fill1: Color, val fill2: Color, val background: Color, val onBackground: Color, val accent: Color,
)

fun lightSemantic(preset: AppThemePreset) = AppSemanticColors(
    online = Color(0xFF0F7B55), onlineSoft = Color(0x1C0F7B55), amber = Color(0xFFB45309), amberSoft = Color(0x20D97706),
    danger = Color(0xFFC62828), dangerSoft = Color(0x18DC2626), cardSurface = Color(preset.lightSurface),
    border = Color(0x14181C24), borderHover = Color(0x26181C24), secondaryText = Color(0xFF525C6D),
    tertiaryText = Color(0xFF606A7B), fill1 = Color(0x0A181C24), fill2 = Color(0x14181C24),
    background = Color(preset.lightBg), onBackground = Color(0xFF101318), accent = Color(preset.accent),
)

fun darkSemantic(preset: AppThemePreset) = AppSemanticColors(
    online = Color(0xFF4ADE80), onlineSoft = Color(0x244ADE80), amber = Color(0xFFFBBF24), amberSoft = Color(0x24FBBF24),
    danger = Color(0xFFF87171), dangerSoft = Color(0x24F87171), cardSurface = Color(preset.darkSurface),
    border = Color(0x1AFFFFFF), borderHover = Color(0x2EFFFFFF), secondaryText = Color(0xFFA9B0BF),
    tertiaryText = Color(0xFF8C95A6), fill1 = Color(0x0FFFFFFF), fill2 = Color(0x1CFFFFFF),
    background = Color(preset.darkBg), onBackground = Color(0xFFF2F4F8), accent = Color(preset.darkAccent),
)

val LocalAppColors = staticCompositionLocalOf { lightSemantic(AppThemePreset.VERCEL_BLACK) }
val LocalDarkTheme = staticCompositionLocalOf { false }

object AppTheme {
    val colors: AppSemanticColors @Composable get() = LocalAppColors.current
    val isDark: Boolean @Composable get() = LocalDarkTheme.current
}

/** Last composed app theme state, used by the Activity privacy overlay outside composition. */
object AppThemeRuntime {
    @Volatile
    var currentDark: Boolean? = null
}

@Composable
fun SubsTrackerTheme(
    preset: AppThemePreset,
    themeMode: String,
    content: @Composable () -> Unit,
) {
    val dark = when (themeMode) {
        "dark" -> true
        "light" -> false
        else -> isSystemInDarkTheme()
    }
    SideEffect { AppThemeRuntime.currentDark = dark }
    val uiMode = LocalUiExperienceMode.current
    val baseSemantic = if (dark) darkSemantic(preset) else lightSemantic(preset)
    val semantic = if (uiMode == UiExperienceMode.IOS_PARITY) {
        val ios = IosReferenceTokens.palette(dark)
        val useIosBlue = preset == AppThemePreset.VERCEL_BLACK || preset == AppThemePreset.CLASSIC_BLUE_BLACK
        baseSemantic.copy(
            background = ios.groupedBackground,
            cardSurface = ios.groupedSurface,
            onBackground = ios.label,
            secondaryText = ios.secondaryLabel,
            tertiaryText = ios.tertiaryLabel,
            border = ios.separator,
            accent = if (useIosBlue) ios.accent else baseSemantic.accent,
            online = ios.positive,
            amber = ios.warning,
            danger = ios.destructive,
            fill1 = if (dark) Color(0x1AFFFFFF) else Color(0x0D000000),
            fill2 = ios.fillTertiary,
        )
    } else baseSemantic
    val baseMiuix: Colors = if (dark) {
        darkColorScheme(
            primary = Color(preset.darkAccent), onPrimary = Color(0xFF07101F),
            background = Color(preset.darkBg), onBackground = Color(0xFFF2F4F8),
            surface = Color(preset.darkBg), onSurface = Color(0xFFF2F4F8),
            surfaceVariant = Color(preset.darkSurface), onSurfaceSecondary = Color(0xCCFFFFFF),
            onSurfaceVariantSummary = Color(0x99FFFFFF), onSurfaceVariantActions = Color(0x80FFFFFF),
            surfaceContainer = Color(preset.darkSurface), onSurfaceContainer = Color(0xFFF2F4F8),
            surfaceContainerHigh = Color(preset.darkSurface), surfaceContainerHighest = Color(preset.darkSurface),
            onSurfaceContainerVariant = Color(0xFFA9B0BF), onSurfaceContainerHigh = Color(0xFFE6E9EF),
            outline = Color(0x33FFFFFF), dividerLine = Color(0x1FFFFFFF),
            error = Color(0xFFF87171), onError = Color(0xFF2A0808),
        )
    } else {
        lightColorScheme(
            primary = Color(preset.accent), onPrimary = Color.White,
            background = Color(preset.lightBg), onBackground = Color(0xFF101318),
            surface = Color(preset.lightBg), onSurface = Color(0xFF101318),
            surfaceVariant = Color(preset.lightSurface), onSurfaceSecondary = Color(0xCC101318),
            onSurfaceVariantSummary = Color(0x99101318), onSurfaceVariantActions = Color(0x80101318),
            surfaceContainer = Color(preset.lightSurface), onSurfaceContainer = Color(0xFF101318),
            surfaceContainerHigh = Color(preset.lightSurface), surfaceContainerHighest = Color(preset.lightSurface),
            onSurfaceContainerVariant = Color(0xFF525C6D), onSurfaceContainerHigh = Color(0xFF2E3746),
            outline = Color(0x1F101318), dividerLine = Color(0x14101318),
            error = Color(0xFFC62828), onError = Color.White,
        )
    }
    CompositionLocalProvider(
        LocalAppColors provides semantic,
        LocalDarkTheme provides dark,
        LocalTextSelectionColors provides TextSelectionColors(handleColor = semantic.accent, backgroundColor = semantic.accent.copy(alpha = 0.25f)),
    ) {
        MiuixTheme(colors = baseMiuix) {
            MaterialTheme(
                colorScheme = if (dark) darkColorScheme(
                    primary = semantic.accent, background = semantic.background, surface = semantic.cardSurface,
                    onSurface = semantic.onBackground, onBackground = semantic.onBackground, error = semantic.danger,
                ) else lightColorScheme(
                    primary = semantic.accent, background = semantic.background, surface = semantic.cardSurface,
                    onSurface = semantic.onBackground, onBackground = semantic.onBackground, error = semantic.danger,
                ),
                content = content,
            )
        }
    }
}
