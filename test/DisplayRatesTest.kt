package com.example.pilinara

fun main() {
    val r = DisplayRates()
    check(!r.accepts(2, 0))
    r.observe(0, 119.88f, 100)
    r.observe(0, 120f, 350)
    check(r.changes == 0 && r.snapshot(500) == mapOf("120" to 400L))
    check(r.snapshot(550) == mapOf("120" to 450L))
    r.observe(0, 59.94f, 600)
    r.stop(950)
    r.stop(1300)
    check(r.changes == 1 && r.snapshot(1700) == mapOf("120" to 500L, "60" to 350L))
    r.observe(0, 120f, 3000)
    check(r.accepts(0, 2) && r.accepts(2, 2) && !r.accepts(1, 2))
    r.observe(2, 90f, 3300)
    check(!r.accepts(0, 2))
    r.observe(2, Float.NaN, 3500)
    r.observe(2, 60f, 4200)
    check(r.changes == 1 && r.snapshot(4250) ==
        mapOf("120" to 800L, "60" to 400L, "90" to 200L))
    println("DisplayRates PASS pause, screen handover, unrelated display, jitter and dwell")
}
