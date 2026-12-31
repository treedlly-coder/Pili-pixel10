package com.example.pilinara

import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.FrameMetrics
import android.view.Window
import androidx.activity.ComponentActivity
import androidx.core.view.doOnAttach
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner

/** Main thread only. Retain two numeric samples, never a window, bridge, or setting. */
internal object PixelPageMetrics {
    enum class Page(val label: String) { SEARCH("搜索偏好"), REPORT("性能详情") }

    private class Sample {
        var commitMs: Long? = null
        var frames = 0
        var slow = 0
        var missing = 0
    }

    private val latest = mutableMapOf<Page, Sample>()

    fun observe(activity: ComponentActivity, page: Page) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val started = SystemClock.elapsedRealtime()
        val sample = Sample()
        val window = activity.window
        activity.lifecycle.addObserver(object : DefaultLifecycleObserver {
            private var active = false
            private var resumes = 0
            private var attached = false
            private val listener = Window.OnFrameMetricsAvailableListener { _, metrics, dropped ->
                if (!active) return@OnFrameMetricsAvailableListener
                sample.missing += dropped
                if (metrics.getMetric(FrameMetrics.FIRST_DRAW_FRAME) != 0L) return@OnFrameMetricsAvailableListener
                val total = metrics.getMetric(FrameMetrics.TOTAL_DURATION)
                val deadline = metrics.getMetric(FrameMetrics.DEADLINE)
                if (deadline > 0 && total >= 0) {
                    sample.frames++
                    if (total >= deadline) sample.slow++
                }
            }

            override fun onResume(owner: LifecycleOwner) {
                active = true
                latest[page] = sample
                val visit = ++resumes
                // The window may still be unattached on the first onResume.
                window.decorView.doOnAttach { view ->
                    if (!active || visit != resumes || !view.isHardwareAccelerated) return@doOnAttach
                    if (visit == 1) {
                        view.viewTreeObserver.registerFrameCommitCallback {
                            if (active && visit == resumes) sample.commitMs = SystemClock.elapsedRealtime() - started
                        }
                    }
                    attached = runCatching {
                        window.addOnFrameMetricsAvailableListener(listener, Handler(Looper.getMainLooper()))
                    }.isSuccess
                }
            }

            override fun onPause(owner: LifecycleOwner) {
                active = false
                if (attached) runCatching { window.removeOnFrameMetricsAvailableListener(listener) }
                attached = false
            }
        })
    }

    fun summary(): String = latest.entries.joinToString("\n") { (page, sample) ->
        val first = sample.commitMs?.let { "$it ms" } ?: "—"
        val frames = if (sample.frames > 0) "${sample.slow}/${sample.frames}" else "—"
        "${page.label}　首帧提交 $first　后续超预算 $frames　漏报 ${sample.missing}"
    }
}
