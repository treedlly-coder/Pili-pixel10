package com.example.pilinara

import android.os.Bundle
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.expressiveLightColorScheme
import androidx.compose.ui.graphics.Color

/** Use the selected app theme, including custom colors and forced light/dark mode. */
internal object PixelTheme {
    private val roles = listOf(
        "primary", "onPrimary", "primaryContainer", "onPrimaryContainer",
        "surface", "onSurface", "surfaceContainer", "onSurfaceVariant", "outlineVariant"
    )

    // StandardMessageCodec uses Long for unsigned ARGB values above Int.MAX_VALUE.
    fun palette(raw: Any?): Bundle? {
        val values = raw as? Map<*, *> ?: return null
        val colors = Bundle()
        for (role in roles) {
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
        return base.copy(
            primary = Color(colors.getInt("primary")),
            onPrimary = Color(colors.getInt("onPrimary")),
            primaryContainer = Color(colors.getInt("primaryContainer")),
            onPrimaryContainer = Color(colors.getInt("onPrimaryContainer")),
            surface = Color(colors.getInt("surface")),
            onSurface = Color(colors.getInt("onSurface")),
            surfaceContainer = Color(colors.getInt("surfaceContainer")),
            onSurfaceVariant = Color(colors.getInt("onSurfaceVariant")),
            outlineVariant = Color(colors.getInt("outlineVariant"))
        )
    }
}
