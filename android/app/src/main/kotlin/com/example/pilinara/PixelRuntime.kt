package com.example.pilinara

import android.app.Activity
import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.display.DisplayManager
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.VibratorManager
import android.view.HapticFeedbackConstants as Haptic
import android.view.Display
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
    // null until the first Flutter frame has been rasterized. Mode 0 = automatic.
    private var selected: String? = null
    private var modeId = 0
    private val automatic get() = selected != null && modeId == 0
    private var writes = 0
    private var duplicates = 0
    private var observingDisplay = false
    private val displays = activity.getSystemService(DisplayManager::class.java)
    private val rates = DisplayRates()
    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayChanged(id: Int) = displayEvent(id)
        override fun onDisplayAdded(id: Int) = displayEvent(id)
        override fun onDisplayRemoved(id: Int) = displayEvent(id, removed = true)
    }
    private var scrolling = false
    private var touching = false
    private var videoRate = 0f
    private var hot = false
    private var closed = false
    private var observingPower = false
    private var lastLimit = false
    private val powerChange = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            limitChanged(power.isPowerSaveMode)
        }
    }
    private val idle = Runnable {
        touching = false
        if (visible && automatic && !scrolling && !limited) applyRate()
    }
    private val thermal = if (Build.VERSION.SDK_INT >= 29) {
        PowerManager.OnThermalStatusChangedListener { status ->
            hot = status >= PowerManager.THERMAL_STATUS_MODERATE
            limitChanged(hot)
        }
    } else null

    private fun limitChanged(restricting: Boolean) {
        if (!visible || closed) return
        // A rapid resume may retain an idle engine. Only deduplicate window
        // requests, so the first restriction callback can still release it.
        if (restricting) {
            clearTouch()
            discardIdle()
        }
        // Light thermal fluctuations, repeated broadcasts or one restriction
        // replacing another do not change the automatic window policy.
        val next = limited
        if (lastLimit == next) return
        lastLimit = next
        if (automatic) applyRate()
    }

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
        lastLimit = limited
        observeDisplay()
        refreshSelection()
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
        observeDisplay()
        resetInteraction()
    }

    fun close() {
        pause()
        closed = true
    }

    private fun observeDisplay() {
        val manager = displays ?: return
        val needed = visible && selected != null && !closed
        if (!needed) rates.stop(SystemClock.elapsedRealtime())
        if (needed == observingDisplay) return
        if (runCatching {
            if (!needed) {
                manager.unregisterDisplayListener(displayListener)
            } else if (Build.VERSION.SDK_INT >= 36) {
                val events = DisplayManager.EVENT_TYPE_DISPLAY_REFRESH_RATE or
                    DisplayManager.EVENT_TYPE_DISPLAY_CHANGED or
                    DisplayManager.EVENT_TYPE_DISPLAY_ADDED or DisplayManager.EVENT_TYPE_DISPLAY_REMOVED
                manager.registerDisplayListener(activity.mainExecutor, events, displayListener)
            } else {
                manager.registerDisplayListener(displayListener, main)
            }
        }.isSuccess) {
            observingDisplay = needed
            if (needed) sampleCurrentDisplay()
        }
    }

    private fun sampleCurrentDisplay() {
        runCatching { sampleDisplay(checkNotNull(activity.display)) }
            .onFailure { rates.stop(SystemClock.elapsedRealtime()) }
    }

    private fun sampleDisplay(display: Display) {
        val now = SystemClock.elapsedRealtime()
        if (!display.isValid || display.state == Display.STATE_OFF) rates.stop(now)
        else rates.observe(display.displayId, display.refreshRate, now)
    }

    private fun displayEvent(id: Int, removed: Boolean = false) {
        if (!observingDisplay || !visible || closed) return
        runCatching {
            val display = activity.display
            val current = display?.displayId ?: -1
            if (!rates.accepts(id, current)) return
            if (display == null || (removed && id == current)) {
                rates.stop(SystemClock.elapsedRealtime())
            } else {
                sampleDisplay(display)
            }
            // Most callbacks are rate changes. Observation must not drive
            // another rate request or inflate the duplicate counter.
            if (selected != null && selected != AUTO) refreshSelection(onlyChanged = true)
        }
    }

    // Match 0.29.10's saved format exactly, including 119.88 Hz -> 119.
    // A recycled mode ID alone must never select a different resolution.
    private fun Display.Mode.key() =
        "#${this.modeId} ${physicalWidth}x$physicalHeight @ ${refreshRate.toInt()}Hz"

    private fun findMode(key: String?): Int? {
        if (key == null || key == AUTO) return 0
        return runCatching {
            activity.display?.supportedModes?.firstOrNull { it.key() == key }?.modeId
        }.getOrNull()
    }

    // If an old display disappears, use automatic hints until it returns.
    // Do not erase the stored preference or replace it with the active mode.
    private fun refreshSelection(onlyChanged: Boolean = false) {
        if (closed || !visible || selected == null) return
        val next = findMode(selected) ?: 0
        if (onlyChanged && next == modeId) return
        if (modeId != next) {
            modeId = next
            clearInteraction()
        }
        applyRate()
    }

    fun reattachDisplay(key: String?): Boolean =
        selected != null || selectDisplay(key, restore = true)

    fun selectDisplay(key: String?, restore: Boolean): Boolean {
        if (closed || (!restore && (!visible || key == null))) return false
        val next = findMode(key) ?: if (restore) 0 else return false
        val old = selected
        val oldId = modeId
        selected = key ?: AUTO
        modeId = next
        if (oldId != next) clearInteraction()
        if (!applyRate()) {
            selected = old
            modeId = oldId
            applyRate()
            return false
        }
        observeDisplay()
        return true
    }

    private val limited get() = hot || power.isPowerSaveMode

    private fun clearTouch() {
        main.removeCallbacks(idle)
        touching = false
    }

    private fun clearInteraction() {
        scrolling = false
        clearTouch()
    }

    private fun resetInteraction() {
        clearInteraction()
        applyRate()
    }

    fun scroll(active: Boolean) {
        // Manual mode prevents automatic hints, not measurement. This signal
        // is sent by the recommendation list only at the two scroll edges.
        if (visible && observingDisplay) {
            if (active) sampleCurrentDisplay()
            rates.scroll(active, SystemClock.elapsedRealtime())
        }
        if (!automatic || !visible || scrolling == active) return
        scrolling = active
        if (!touching && !limited) applyRate()
    }

    fun touch(action: Int) {
        if (!automatic || !visible) return
        when (action) {
            MotionEvent.ACTION_DOWN -> {
                if (limited) return
                main.removeCallbacks(idle)
                val raise = !touching && !scrolling
                touching = true
                if (raise) applyRate()
                main.postDelayed(idle, 4000)
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                if (!touching) return
                main.removeCallbacks(idle)
                main.postDelayed(idle, if (action == MotionEvent.ACTION_CANCEL) 0L else 450L)
            }
        }
    }

    fun video(rate: Int) {
        videoRate = if (rate == 60 || rate == 120) rate.toFloat() else 0f
        applyRate()
    }

    private fun reason(): String = when {
        !visible -> "background"
        selected == null -> "pending"
        modeId != 0 -> "manual"
        hot -> "thermal"
        power.isPowerSaveMode -> "saving"
        scrolling -> "scroll"
        touching -> "touch"
        videoRate > 0 -> "video"
        else -> "system"
    }

    // Only this method owns both window hints. A manual mode and a rate
    // request are mutually exclusive, and pausing releases both in one write.
    private fun applyRate(): Boolean {
        if (closed || selected == null) return !closed
        return runCatching {
            val id = if (visible) modeId else 0
            val rate = when (reason()) {
                "touch", "scroll" -> 120f
                "video" -> videoRate
                else -> 0f
            }
            val window = activity.window
            val params = window.attributes
            if (params.preferredDisplayModeId == id && params.preferredRefreshRate == rate) {
                duplicates++
            } else {
                val next = android.view.WindowManager.LayoutParams()
                next.copyFrom(params)
                next.preferredDisplayModeId = id
                next.preferredRefreshRate = rate
                window.attributes = next
                writes++
            }
            true
        }.getOrDefault(false)
    }

    // A read never changes a preference or reapplies a mode.
    fun displaySnapshot(): Map<String, Any>? = runCatching {
        val display = activity.display ?: return null
        val params = activity.window.attributes
        val supported = display.supportedModes
        if (observingDisplay && visible && !closed) sampleDisplay(display)
        val now = SystemClock.elapsedRealtime()
        mapOf<String, Any>(
            "modes" to supported.map { it.key() },
            "selected" to (selected ?: AUTO),
            "available" to (selected == null || selected == AUTO || modeId != 0),
            "actual" to display.refreshRate.toDouble(),
            "active" to display.mode.key(),
            "request" to params.preferredRefreshRate.toDouble(),
            "preferred" to params.preferredDisplayModeId,
            "reason" to reason(),
            "writes" to writes,
            "duplicates" to duplicates,
            "changes" to rates.changes,
            "dwell" to rates.snapshot(now),
            "scrollDwell" to rates.scrollSnapshot(now),
            "scrollChanges" to rates.scrollChanges,
            "lastScrollDwell" to rates.lastScrollSnapshot(now),
            "lastScrollChanges" to rates.lastScrollChanges
        )
    }.getOrNull()

    private companion object {
        const val AUTO = "#0 0x0 @ 0Hz"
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
