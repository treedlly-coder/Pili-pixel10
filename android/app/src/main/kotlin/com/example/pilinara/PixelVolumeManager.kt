package com.example.pilinara

import android.content.Context
import android.database.ContentObserver
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.KeyEvent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/** The only writer is a foreground user request. Every notification is read-only. */
internal class PixelVolumeManager(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "PiliPixel/mediaVolume")
    private val audio = requireNotNull(context.applicationContext.getSystemService(AudioManager::class.java))
    private val resolver = context.applicationContext.contentResolver
    private val handler = Handler(Looper.getMainLooper())
    private val media = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build()
    private val stream = AudioManager.STREAM_MUSIC
    private var foreground = false
    private var wanted = false
    private var active = false
    private var previous: List<Any>? = null
    private var retries = 0
    private var force = false
    private val update = Runnable { publish() }

    private fun publish() {
        if (!active) return
        val next = snapshot()
        if (next == null && retries++ < 2) {
            handler.postDelayed(update, 20)
            return
        }
        retries = 0
        if (force || next == null || next != previous) {
            previous = next
            channel.invokeMethod("state", next)
        }
        force = false
    }

    // Coalesce notifications without indefinitely postponing a long key repeat.
    private fun refresh() {
        if (active && !handler.hasCallbacks(update)) handler.postDelayed(update, 40)
    }

    private val settled = Runnable {
        force = true
        refresh()
    }
    private fun routeChanged() {
        if (!active) return
        refresh()
        handler.removeCallbacks(settled)
        handler.postDelayed(settled, 450)
    }

    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) = routeChanged()
        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) = routeChanged()
    }
    private val settings = object : ContentObserver(handler) {
        override fun onChange(selfChange: Boolean) = refresh()
    }

    fun afterKey(key: Int, action: Int) {
        if (key == KeyEvent.KEYCODE_VOLUME_UP || key == KeyEvent.KEYCODE_VOLUME_DOWN ||
            key == KeyEvent.KEYCODE_VOLUME_MUTE) {
            if (action == KeyEvent.ACTION_UP) force = true
            refresh()
        }
    }

    private fun route(): String = audio.getAudioDevicesForAttributes(media)
        .map { it.id }.sorted().joinToString(",")

    private fun snapshot(): List<Any>? = runCatching {
        val id = route()
        val low = audio.getStreamMinVolume(stream)
        val high = audio.getStreamMaxVolume(stream)
        val level = audio.getStreamVolume(stream)
        if (id.isEmpty() || high <= low || level !in low..high || id != route()) null
        else listOf(level, low, high, id, audio.isVolumeFixed)
    }.getOrNull()

    private fun write(value: Double?, target: String?): List<Any>? {
        if (!foreground || value == null || !value.isFinite() || target.isNullOrEmpty()) return null
        val before = snapshot() ?: return null
        if (target != before[3] || before[4] == true) return before
        val low = before[1] as Int
        val high = before[2] as Int
        val index = low + (value.coerceIn(0.0, 1.0) * (high - low)).roundToInt()
        if (index != before[0]) {
            runCatching {
                if (route() == target) audio.setStreamVolume(stream, index, 0)
            }
        }
        refresh()
        return snapshot()
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "watch" -> {
                    wanted = call.arguments == true
                    sync()
                    result.success(null)
                }
                "read" -> result.success(snapshot())
                "write" -> {
                    val args = call.arguments as? Map<*, *>
                    result.success(write((args?.get("value") as? Number)?.toDouble(),
                        args?.get("route") as? String))
                }
                else -> result.notImplemented()
            }
        }
    }

    fun resumed(value: Boolean) {
        foreground = value
        sync()
    }

    private fun sync() {
        if (active == (foreground && wanted)) return
        active = foreground && wanted
        previous = null
        retries = 0
        force = false
        if (active) {
            runCatching { resolver.registerContentObserver(Settings.System.CONTENT_URI, true, settings) }
            runCatching { audio.registerAudioDeviceCallback(devices, handler) }
            refresh()
        } else {
            handler.removeCallbacks(update)
            handler.removeCallbacks(settled)
            runCatching { resolver.unregisterContentObserver(settings) }
            runCatching { audio.unregisterAudioDeviceCallback(devices) }
        }
    }

    fun close() {
        resumed(false)
        channel.setMethodCallHandler(null)
    }
}
