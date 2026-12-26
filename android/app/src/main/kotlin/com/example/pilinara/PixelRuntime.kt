package com.example.pilinara

import android.app.Activity
import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibratorManager
import android.view.HapticFeedbackConstants as Haptic
import android.view.MotionEvent
import kotlin.concurrent.thread

/** Activity-scoped display hints, cleared on pause. */
internal class PixelRuntime(
    private val activity: Activity,
    private val discardIdle: () -> Unit
) {
    // The profile only adjusts UI work. It never gates install or playback.
    val g5Profile: Boolean by lazy {
        Build.MANUFACTURER.equals("Google", ignoreCase = true) &&
            (Build.MODEL.equals("Pixel 10", ignoreCase = true) ||
                (Build.VERSION.SDK_INT >= 31 &&
                    Build.SOC_MODEL.replace(" ", "").equals("TensorG5", ignoreCase = true)))
    }

    private val main = Handler(Looper.getMainLooper())
    private val power = requireNotNull(activity.getSystemService(PowerManager::class.java))
    private var visible = false
    private var automatic = false
    private var scrolling = false
    private var touching = false
    private var videoRate = 0f
    private var hot = false
    private var closed = false
    private var observingPower = false
    private val powerChange = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (power.isPowerSaveMode) discardIdle()
            applyRate()
        }
    }
    private val idle = Runnable {
        touching = false
        applyRate()
    }
    private val thermal = if (Build.VERSION.SDK_INT >= 29) {
        PowerManager.OnThermalStatusChangedListener { status ->
            hot = status >= PowerManager.THERMAL_STATUS_MODERATE
            if (hot) discardIdle()
            applyRate()
        }
    } else null

    fun conditions(): Map<String, Any> = mapOf(
        "thermal" to runCatching {
            if (Build.VERSION.SDK_INT >= 29) power.currentThermalStatus else -1
        }.getOrDefault(-1),
        "saving" to power.isPowerSaveMode
    )

    fun canWarm(): Boolean = runCatching {
        val manager = requireNotNull(activity.getSystemService(ActivityManager::class.java))
        val memory = ActivityManager.MemoryInfo()
        manager.getMemoryInfo(memory)
        !closed && visible && activity.hasWindowFocus() && !hot && !power.isPowerSaveMode &&
            !manager.isLowRamDevice && !memory.lowMemory &&
            memory.availMem > memory.threshold + 128L * 1024 * 1024
    }.getOrDefault(false)

    fun resume() {
        if (closed || visible) return
        visible = true
        if (Build.VERSION.SDK_INT >= 34 && !observingPower) {
            observingPower = runCatching {
                activity.registerReceiver(
                    powerChange, IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED),
                    Context.RECEIVER_NOT_EXPORTED
                )
            }.isSuccess
        }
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
        if (observingPower) {
            runCatching { activity.unregisterReceiver(powerChange) }
            observingPower = false
        }
        visible = false
        resetInteraction()
    }

    fun close() {
        pause()
        closed = true
    }

    fun automatic(value: Boolean) {
        if (automatic == value) return
        automatic = value
        resetInteraction()
    }

    fun resetInteraction() {
        scrolling = false
        main.removeCallbacks(idle)
        touching = false
        applyRate()
    }

    fun scroll(active: Boolean) {
        if (!automatic || !visible || scrolling == active) return
        scrolling = active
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
                main.postDelayed(idle, if (action == MotionEvent.ACTION_CANCEL) 0L else 450L)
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
            !automatic || !visible ||
                params.preferredDisplayModeId != 0 || hot || power.isPowerSaveMode -> 0f
            touching || scrolling -> 120f
            else -> videoRate
        }
        if (params.preferredRefreshRate != rate) {
            params.preferredRefreshRate = rate
            activity.window.attributes = params
        }
    }

    // Query once, on first interaction. Never synthesize a waveform or override
    // system haptic preferences, even when the device skips a subtle tick.
    private val hasMotor by lazy {
        if (Build.VERSION.SDK_INT < 31) true else runCatching {
            activity.getSystemService(VibratorManager::class.java)
                ?.defaultVibrator?.hasVibrator() ?: false
        }.getOrDefault(true)
    }

    fun feedback(kind: String) {
        if (!visible || !activity.hasWindowFocus() || !hasMotor) return
        val effect = if (Build.VERSION.SDK_INT >= 34) {
            when (kind) {
                "toggleOn" -> Haptic.TOGGLE_ON
                "toggleOff" -> Haptic.TOGGLE_OFF
                "arm" -> Haptic.GESTURE_THRESHOLD_ACTIVATE
                "disarm" -> Haptic.GESTURE_THRESHOLD_DEACTIVATE
                "confirm" -> Haptic.CONFIRM
                "hold" -> Haptic.LONG_PRESS
                "soft" -> Haptic.SEGMENT_FREQUENT_TICK
                "transport" -> Haptic.VIRTUAL_KEY
                "tick" -> Haptic.SEGMENT_TICK
                else -> return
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
