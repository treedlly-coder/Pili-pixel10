package com.example.pilinara

import kotlin.math.roundToInt

/** Main-thread accounting for the foreground display reported by Android.
 * Never count a pause, a move between displays or fractional Hz jitter as a switch.
 */
internal class DisplayRates {
    private class Window {
        val dwell = mutableMapOf<String, Long>()
        var changes = 0
    }

    private var screen = -1
    private var hz = 0
    private var since = 0L
    private val foreground = Window()
    private val scrolling = Window()
    private var current: Window? = null
    private var last = Window()
    val changes get() = foreground.changes
    val scrollChanges get() = scrolling.changes
    val lastScrollChanges get() = (current ?: last).changes

    fun accepts(id: Int, current: Int): Boolean = id >= 0 && (id == current || id == screen)

    fun observe(id: Int, rate: Float, now: Long) {
        if (id < 0 || !rate.isFinite() || rate < 1f || rate > 1000f) {
            stop(now)
            return
        }
        val next = rate.roundToInt()
        if (id == screen && hz == next) return
        if (id != screen) {
            stop(now)
        } else {
            accrue(now)
            foreground.changes++
            current?.let {
                // A callback at the exact start has no earlier measured interval.
                if (it.dwell.isNotEmpty()) {
                    it.changes++
                    scrolling.changes++
                }
            }
        }
        screen = id
        hz = next
        since = now
    }

    private fun add(target: MutableMap<String, Long>, now: Long) {
        if (hz == 0 || now <= since) return
        val key = hz.toString()
        target[key] = (target[key] ?: 0L) + (now - since)
    }

    // Split all overlapping windows at the same instant. No per-frame clock
    // or extra callbacks are needed, and reading a snapshot never splits one.
    private fun accrue(now: Long) {
        add(foreground.dwell, now)
        current?.let {
            add(scrolling.dwell, now)
            add(it.dwell, now)
        }
        since = now
    }

    fun scroll(active: Boolean, now: Long) {
        if (hz == 0 || active == (current != null)) return
        accrue(now)
        if (active) current = Window() else finishScroll()
    }

    private fun finishScroll() {
        current?.let { if (it.dwell.isNotEmpty()) last = it }
        current = null
    }

    fun stop(now: Long) {
        accrue(now)
        finishScroll()
        screen = -1
        hz = 0
    }

    fun snapshot(now: Long) = foreground.dwell.toMutableMap().also { add(it, now) }

    fun scrollSnapshot(now: Long) = scrolling.dwell.toMutableMap().also {
        if (current != null) add(it, now)
    }

    fun lastScrollSnapshot(now: Long) = (current ?: last).dwell.toMutableMap().also {
        if (current != null) add(it, now)
    }
}
