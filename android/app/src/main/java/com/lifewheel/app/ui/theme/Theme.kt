package com.lifewheel.app.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Colour tokens from spec section 6. */
@Immutable
data class LwColors(
    val bg: Color,
    val ink: Color,
    val mut: Color,
    val line: Color,
    val pane: Color,
    val pet: Color,
    val acc: Color,
    val up: Color,
    val dark: Boolean,
)

val LightLw = LwColors(
    bg = Color(0xFFFFFFFF), ink = Color(0xFF171A24), mut = Color(0xFF5B6174), line = Color(0xFFE2E5ED),
    pane = Color(0xFFF4F5F9), pet = Color(0xFF2643C4), acc = Color(0xFFE0451F), up = Color(0xFF1D7A46), dark = false,
)

val DarkLw = LwColors(
    bg = Color(0xFF10121A), ink = Color(0xFFE9ECF5), mut = Color(0xFF9CA3B7), line = Color(0xFF272B39),
    pane = Color(0xFF171A25), pet = Color(0xFF7B93FF), acc = Color(0xFFFF7A57), up = Color(0xFF5FD08F), dark = true,
)

val LocalLw = staticCompositionLocalOf { LightLw }

object Lw {
    val colors: LwColors
        @Composable @ReadOnlyComposable get() = LocalLw.current
}

/** Size steps: 34 big number, 28 screen title, 20 section, 16 body, 13 small. System font (Roboto). */
object LwType {
    val big = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.Bold, fontSize = 34.sp, lineHeight = 38.sp)
    val title = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.Bold, fontSize = 28.sp, lineHeight = 34.sp)
    val section = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.SemiBold, fontSize = 20.sp, lineHeight = 26.sp)
    val body = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.Normal, fontSize = 16.sp, lineHeight = 23.sp)
    val bodyBold = body.copy(fontWeight = FontWeight.SemiBold)
    val small = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.Normal, fontSize = 13.sp, lineHeight = 18.sp)
}

val CardShape = RoundedCornerShape(14.dp)
val ButtonShape = RoundedCornerShape(10.dp)

@Composable
fun LifeWheelTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val c = if (dark) DarkLw else LightLw
    val scheme = if (dark) {
        darkColorScheme(
            primary = c.pet, onPrimary = c.bg, secondary = c.pet, onSecondary = c.bg,
            background = c.bg, onBackground = c.ink, surface = c.bg, onSurface = c.ink,
            surfaceVariant = c.pane, onSurfaceVariant = c.mut, outline = c.line, outlineVariant = c.line,
            error = c.acc, onError = c.bg, secondaryContainer = c.pet.copy(alpha = 0.22f), onSecondaryContainer = c.ink,
            surfaceContainer = c.pane, surfaceContainerHigh = c.pane, surfaceContainerHighest = c.pane,
            surfaceContainerLow = c.pane, surfaceContainerLowest = c.bg, inverseSurface = c.ink, inverseOnSurface = c.bg,
            inversePrimary = LightLw.pet, primaryContainer = c.pet.copy(alpha = 0.22f), onPrimaryContainer = c.ink,
        )
    } else {
        lightColorScheme(
            primary = c.pet, onPrimary = c.bg, secondary = c.pet, onSecondary = c.bg,
            background = c.bg, onBackground = c.ink, surface = c.bg, onSurface = c.ink,
            surfaceVariant = c.pane, onSurfaceVariant = c.mut, outline = c.line, outlineVariant = c.line,
            error = c.acc, onError = c.bg, secondaryContainer = c.pet.copy(alpha = 0.14f), onSecondaryContainer = c.ink,
            surfaceContainer = c.pane, surfaceContainerHigh = c.pane, surfaceContainerHighest = c.pane,
            surfaceContainerLow = c.pane, surfaceContainerLowest = c.bg, inverseSurface = c.ink, inverseOnSurface = c.bg,
            inversePrimary = DarkLw.pet, primaryContainer = c.pet.copy(alpha = 0.14f), onPrimaryContainer = c.ink,
        )
    }
    val typography = Typography(
        displaySmall = LwType.big,
        headlineMedium = LwType.title,
        titleLarge = LwType.section,
        titleMedium = LwType.bodyBold,
        bodyLarge = LwType.body,
        bodyMedium = LwType.body.copy(fontSize = 15.sp),
        bodySmall = LwType.small,
        labelLarge = LwType.body.copy(fontWeight = FontWeight.Medium, fontSize = 15.sp),
        labelMedium = LwType.small.copy(fontWeight = FontWeight.Medium),
    )
    val shapes = Shapes(small = ButtonShape, medium = CardShape, large = CardShape)
    CompositionLocalProvider(LocalLw provides c) {
        MaterialTheme(colorScheme = scheme, typography = typography, shapes = shapes, content = content)
    }
}
