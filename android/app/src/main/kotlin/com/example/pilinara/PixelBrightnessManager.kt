package com.example.pilinara

import android.app.Activity
import android.hardware.display.DisplayManager
import android.os.Build
import android.provider.Settings
import android.view.WindowManager.LayoutParams
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Main looper only. A lease belongs to one visible playback route. */
internal class PixelBrightnessManager(
    private val activity: Activity,
    messenger: BinaryMessenger
) {
    private val channel = MethodChannel(messenger, "PiliPixel/windowBrightness")
    // RAW is a public constant only on 37.2+. Do not treat the nonlinear
    // percentage slider as a window override. Resolve once, on the first drag.
    private val rawUnit: Int? by lazy {
        if (Build.VERSION.SDK_INT < 37) null else runCatching {
            DisplayManager::class.java.getField("BRIGHTNESS_UNIT_RAW").getInt(null)
        }.getOrNull()
    }
    private var foreground = false
    private var session: Long? = null
    private var previous = LayoutParams.BRIGHTNESS_OVERRIDE_NONE
    private var applied: Float? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Number>("id")?.toLong()
            result.success(runCatching {
                when {
                    call.method == "inspect" -> activity.window.attributes.screenBrightness.toDouble()
                    id == null -> null
                    call.method == "release" -> {
                        if (session == id) release()
                        null
                    }
                    !foreground || activity.isFinishing || activity.isDestroyed -> null
                    call.method == "claim" -> {
                        release()
                        session = id
                        true
                    }
                    session != id -> null
                    call.method == "read" -> read()?.toDouble()
                    call.method == "write" -> {
                        val value = call.argument<Number>("level")?.toFloat()
                        if (value == null || !value.isFinite() || value !in 0f..1f) null
                        else write(value.coerceAtLeast(0.01f))
                    }
                    else -> null
                }
            }.getOrNull())
        }
    }

    private fun read(): Float? {
        val windowValue = activity.window.attributes.screenBrightness
        if (windowValue in 0f..1f) return windowValue
        val unit = rawUnit
        if (Build.VERSION.SDK_INT >= 37 && unit != null) {
            val raw = runCatching {
                val id = activity.display?.displayId ?: return@runCatching null
                activity.getSystemService(DisplayManager::class.java)
                    ?.getBrightness(id, unit)
            }.getOrNull()
            if (raw != null && raw in 0f..1f) return raw
        }
        // Approximation when RAW is unavailable or a display query is rejected.
        val legacy = Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS, -1)
        return if (legacy in 0..255) legacy / 255f else null
    }

    private fun write(value: Float): Boolean {
        val window = activity.window
        val params = window.attributes
        if (applied == null) previous = params.screenBrightness
        if (params.screenBrightness != value) {
            params.screenBrightness = value
            window.attributes = params
        }
        applied = value
        return true
    }

    private fun release() {
        session = null
        val old = applied ?: return
        val window = activity.window
        val params = window.attributes
        if (params.screenBrightness == old) {
            params.screenBrightness = previous
            window.attributes = params
        }
        applied = null
    }

    fun resumed(active: Boolean) {
        foreground = active
        if (!active) runCatching { release() }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        resumed(false)
    }
}
