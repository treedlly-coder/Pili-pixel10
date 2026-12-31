package com.example.pilinara

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableStateOf
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// No generic preference access. Dart is the sole writer and acknowledges each
// write with the complete set of booleans read back from its existing store.
private enum class SearchKey {
    searchSuggestion, recordSearchHistory, enableHotKey, enableSearchRcmd, enableSearchWord
}

private fun decodeValues(raw: Any?): Map<String, Boolean>? {
    val map = raw as? Map<*, *> ?: return null
    if (map.size != SearchKey.entries.size) return null
    return SearchKey.entries.associate { it.name to (map[it.name] as? Boolean ?: return null) }
}

internal class PixelSearchSession(
    val id: String,
    val dark: Boolean,
    val colors: Bundle,
    val haptics: Boolean,
    initial: Map<String, Boolean>,
    val channel: MethodChannel
) {
    private val snapshot = mutableStateOf(initial)
    private val busy = mutableStateOf(false)
    private val failure = mutableStateOf<String?>(null)
    private val ended = mutableStateOf(false)
    val values: State<Map<String, Boolean>> = snapshot
    val pending: State<Boolean> = busy
    val error: State<String?> = failure
    val closed: State<Boolean> = ended
    private val handler = Handler(Looper.getMainLooper())
    private var serial = 0
    private val timeout = Runnable {
        if (busy.value) failure.value = "保存时间较长，请返回后重新查看"
    }

    fun change(key: String, value: Boolean) {
        if (busy.value || ended.value || snapshot.value[key] != !value) return
        val field = SearchKey.valueOf(key)
        val order = ++serial
        busy.value = true
        failure.value = null
        handler.postDelayed(timeout, 5000L)
        val callback = object : MethodChannel.Result {
            override fun success(result: Any?) {
                if (ended.value || order != serial || !busy.value) return
                handler.removeCallbacks(timeout)
                val next = decodeValues(result)
                if (next != null) snapshot.value = next
                failure.value = if (next?.get(field.name) == value) null else "保存失败，请重试"
                busy.value = false
            }
            override fun error(code: String, message: String?, details: Any?) = success(null)
            override fun notImplemented() = success(null)
        }
        try {
            channel.invokeMethod("change", mapOf(
                "session" to id, "key" to field.name, "value" to value
            ), callback)
        } catch (_: RuntimeException) {
            callback.success(null)
        }
    }

    fun close() {
        if (ended.value) return
        ended.value = true
        handler.removeCallbacks(timeout)
        runCatching { channel.invokeMethod("closed", id) }
    }
}

/** Only the process-local session survives configuration changes. No Activity,
 * login data, search terms or persistent state are kept in the session. */
internal class PixelSearchBridge(
    host: Activity, messenger: BinaryMessenger, resumed: () -> Boolean
) {
    companion object {
        var current: PixelSearchSession? = null
            private set

        fun finish(id: String?) {
            val session = current ?: return
            if (id != session.id) return
            current = null
            session.close()
        }
    }

    private val channel = MethodChannel(messenger, "PiliPixel/searchPreferences.v1")
    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> result.success(resumed() && !host.isFinishing && !host.isDestroyed &&
                    open(host, call.arguments))
                else -> result.notImplemented()
            }
        }
    }

    private fun open(host: Activity, raw: Any?): Boolean {
        if (current != null) return false
        val data = raw as? Map<*, *> ?: return false
        val id = data["session"] as? String ?: return false
        if (id.length !in 1..64) return false
        val dark = data["dark"] as? Boolean ?: return false
        val colors = PixelTheme.palette(data["colors"]) ?: return false
        val haptics = data["haptics"] as? Boolean ?: return false
        val values = decodeValues(data["values"]) ?: return false
        current = PixelSearchSession(id, dark, colors, haptics, values, channel)
        return try {
            host.startActivity(Intent(host, PixelSearchActivity::class.java).putExtra("session", id))
            true
        } catch (_: RuntimeException) {
            finish(id)
            false
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        current?.takeIf { it.channel === channel }?.let { finish(it.id) }
    }
}
