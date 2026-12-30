package com.example.pilinara

import kotlin.math.roundToInt

/** Main-thread accounting for the foreground display reported by Android.
 * Never count a pause, a move between displays or fractional Hz jitter as a switch.
 */
internal class DisplayRates {
    private var screen = -1
    private var hz = 0
    private var since = 0L
    private val totals = mutableMapOf<String, Long>()
    var changes = 0
        private set

    fun accepts(id: Int, current: Int): Boolean = id == current || id == screen

    fun observe(id: Int, rate: Float, now: Long) {
        if (!rate.isFinite() || rate < 1f || rate > 1000f) {
            stop(now)
            return
        }
        val next = rate.roundToInt()
        if (id == screen && hz == next) return
        if (id == screen && hz > 0) changes++
        stop(now)
        screen = id
        hz = next
        since = now
    }

    private fun add(target: MutableMap<String, Long>, now: Long) {
        if (hz == 0) return
        val key = hz.toString()
        target[key] = (target[key] ?: 0L) + (now - since).coerceAtLeast(0L)
    }

    fun stop(now: Long) {
        add(totals, now)
        screen = -1
        hz = 0
    }

    fun snapshot(now: Long): Map<String, Long> = totals.toMutableMap().also { add(it, now) }
}
