package com.example.pilinara

import android.app.Activity
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.view.HapticFeedbackConstants as Haptic
import android.view.MotionEvent
import kotlin.concurrent.thread

/** Activity-scoped display hints. Never hold a display mode across background or PiP. */
internal class PixelRuntime(private val activity: Activity) {
    private val main = Handler(Looper.getMainLooper())
    private val power = requireNotNull(activity.getSystemService(PowerManager::class.java))
    private var visible = false
    private var automatic = false
    private var touching = false
    private var videoRate = 0f
    private var hot = false
    private var closed = false
    private val idle = Runnable {
        touching = false
        applyRate()
    }
    private val thermal = if (Build.VERSION.SDK_INT >= 29) {
        PowerManager.OnThermalStatusChangedListener { status ->
            hot = status >= PowerManager.THERMAL_STATUS_MODERATE
            applyRate()
        }
    } else null

    fun resume() {
        if (visible) return
        visible = true
        if (Build.VERSION.SDK_INT >= 29) {
            thermal?.let { listener ->
                runCatching {
                    hot = power.currentThermalStatus >= PowerManager.THERMAL_STATUS_MODERATE
                    power.addThermalStatusListener(listener)
                }
            }
        }
        applyRate()
    }

    fun pause() {
        if (visible && Build.VERSION.SDK_INT >= 29) {
            thermal?.let { listener ->
                runCatching { power.removeThermalStatusListener(listener) }
            }
        }
        visible = false
        resetInteraction()
    }

    fun close() {
        pause()
        closed = true
    }

    fun automatic(value: Boolean) {
        automatic = value
        resetInteraction()
    }

    fun resetInteraction() {
        main.removeCallbacks(idle)
        touching = false
        applyRate()
    }

    fun touch(action: Int) {
        if (!automatic || !visible) return
        when (action) {
            MotionEvent.ACTION_DOWN -> {
                main.removeCallbacks(idle)
                touching = true
                applyRate()
                main.postDelayed(idle, 4000)
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                main.removeCallbacks(idle)
                main.postDelayed(idle, 1400)
            }
        }
    }

    fun video(rate: Int) {
        videoRate = if (rate == 60 || rate == 120) rate.toFloat() else 0f
        applyRate()
    }

    private fun applyRate() {
        if (closed || Build.VERSION.SDK_INT < 34) return
        val params = activity.window.attributes
        val rate = when {
            !automatic || !visible || activity.isInPictureInPictureMode ||
                params.preferredDisplayModeId != 0 || hot || power.isPowerSaveMode -> 0f
            touching -> 120f
            else -> videoRate
        }
        if (params.preferredRefreshRate != rate) {
            params.preferredRefreshRate = rate
            activity.window.attributes = params
        }
    }

    fun feedback(kind: String) {
        if (!visible || !activity.hasWindowFocus()) return
        val effect = if (Build.VERSION.SDK_INT >= 34) {
            when (kind) {
                "toggleOn" -> Haptic.TOGGLE_ON
                "toggleOff" -> Haptic.TOGGLE_OFF
                "arm" -> Haptic.GESTURE_THRESHOLD_ACTIVATE
                "disarm" -> Haptic.GESTURE_THRESHOLD_DEACTIVATE
                "confirm" -> Haptic.CONFIRM
                "hold" -> Haptic.LONG_PRESS
                else -> Haptic.SEGMENT_TICK
            }
        } else Haptic.VIRTUAL_KEY
        activity.window.decorView.performHapticFeedback(effect)
    }

    // Query vendor decoders off the platform thread. Unknown capabilities are never a veto.
    fun decoders(done: (List<String>) -> Unit) {
        thread(name = "PiliPixel-CodecProbe", isDaemon = true) {
            val supported = mutableSetOf<String>()
            if (Build.VERSION.SDK_INT >= 29) runCatching {
                val target = MediaCodecInfo.VideoCapabilities.PerformancePoint(1920, 1080, 60)
                for (codec in MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos) {
                    if (codec.isEncoder || codec.isAlias || !codec.isHardwareAccelerated) continue
                    for (mime in codec.supportedTypes) {
                        val format = when (mime) {
                            "video/avc" -> "AVC"
                            "video/hevc" -> "HEVC"
                            "video/av01" -> "AV1"
                            else -> continue
                        }
                        runCatching probe@{
                            val caps = codec.getCapabilitiesForType(mime).videoCapabilities
                                ?: return@probe
                            val points = caps.supportedPerformancePoints
                            if (caps.areSizeAndRateSupported(1920, 1080, 60.0) &&
                                (points.isNullOrEmpty() || points.any { it.covers(target) })) {
                                supported.add(format)
                            }
                        }
                    }
                }
            }
            main.post { if (!closed) done(supported.toList()) }
        }
    }
}
