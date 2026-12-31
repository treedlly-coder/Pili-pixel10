package com.example.pilinara

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialExpressiveTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.expressiveLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.core.view.WindowCompat

/** Preserve the app's chosen dynamic/custom palette and forced light/dark mode. */
internal object PixelTheme {
    private val required = listOf(
        "primary", "onPrimary", "primaryContainer", "onPrimaryContainer",
        "surface", "onSurface", "surfaceContainer", "onSurfaceVariant", "outlineVariant"
    )
    private val optional = listOf(
        "secondary", "onSecondary", "secondaryContainer", "onSecondaryContainer",
        "tertiary", "onTertiary", "tertiaryContainer", "onTertiaryContainer",
        "surfaceContainerLow", "surfaceContainerHigh", "surfaceContainerHighest",
        "outline", "error", "onError", "errorContainer", "onErrorContainer"
    )

    // StandardMessageCodec uses Long for unsigned ARGB values above Int.MAX_VALUE.
    fun palette(raw: Any?): Bundle? {
        val values = raw as? Map<*, *> ?: return null
        val colors = Bundle()
        for (role in required + optional) {
            if (role in optional && role !in values) continue
            val argb = when (val number = values[role]) {
                is Int -> number
                is Long -> if (number in 0L..0xffffffffL) number.toInt() else return null
                else -> return null
            }
            colors.putInt(role, argb)
        }
        return colors
    }

    fun scheme(dark: Boolean, colors: Bundle): ColorScheme {
        val base = if (dark) darkColorScheme() else expressiveLightColorScheme()
        fun role(name: String, fallback: Color) =
            if (colors.containsKey(name)) Color(colors.getInt(name)) else fallback
        return base.copy(
            primary = Color(colors.getInt("primary")),
            onPrimary = Color(colors.getInt("onPrimary")),
            primaryContainer = Color(colors.getInt("primaryContainer")),
            onPrimaryContainer = Color(colors.getInt("onPrimaryContainer")),
            surface = Color(colors.getInt("surface")),
            onSurface = Color(colors.getInt("onSurface")),
            surfaceContainer = Color(colors.getInt("surfaceContainer")),
            onSurfaceVariant = Color(colors.getInt("onSurfaceVariant")),
            outlineVariant = Color(colors.getInt("outlineVariant")),
            secondary = role("secondary", base.secondary),
            onSecondary = role("onSecondary", base.onSecondary),
            secondaryContainer = role("secondaryContainer", base.secondaryContainer),
            onSecondaryContainer = role("onSecondaryContainer", base.onSecondaryContainer),
            tertiary = role("tertiary", base.tertiary),
            onTertiary = role("onTertiary", base.onTertiary),
            tertiaryContainer = role("tertiaryContainer", base.tertiaryContainer),
            onTertiaryContainer = role("onTertiaryContainer", base.onTertiaryContainer),
            surfaceContainerLow = role("surfaceContainerLow", base.surfaceContainerLow),
            surfaceContainerHigh = role("surfaceContainerHigh", base.surfaceContainerHigh),
            surfaceContainerHighest = role("surfaceContainerHighest", base.surfaceContainerHighest),
            outline = role("outline", base.outline),
            error = role("error", base.error),
            onError = role("onError", base.onError),
            errorContainer = role("errorContainer", base.errorContainer),
            onErrorContainer = role("onErrorContainer", base.onErrorContainer)
        )
    }
}

/** Only dedicated Compose windows set system bar appearances. */
internal fun ComponentActivity.setPixelContent(
    page: PixelPageMetrics.Page,
    dark: Boolean,
    palette: Bundle,
    content: @Composable () -> Unit
) {
    PixelPageMetrics.observe(this, page)
    val scheme = PixelTheme.scheme(dark, palette)
    WindowCompat.enableEdgeToEdge(window)
    WindowCompat.getInsetsController(window, window.decorView).apply {
        isAppearanceLightStatusBars = !dark
        isAppearanceLightNavigationBars = !dark
    }
    setContent {
        MaterialExpressiveTheme(colorScheme = scheme) { content() }
    }
}
