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
    check(r.scrollSnapshot(4250).isEmpty() && r.lastScrollSnapshot(4250).isEmpty())
    scrollWindows()
    interruptedScroll()
    println("DisplayRates PASS pause, screen handover, unrelated display, jitter, dwell and scroll windows")
}

private fun scrollWindows() {
    val r = DisplayRates()
    r.scroll(true, 0) // No valid display yet.
    r.observe(0, 60f, 100)
    check(r.scrollSnapshot(200).isEmpty())
    r.scroll(true, 200)
    r.scroll(true, 225)
    r.observe(0, 119.88f, 250)
    r.observe(0, 120f, 300)
    val live = r.lastScrollSnapshot(325)
    check(live == mapOf("60" to 50L, "120" to 75L))
    check(r.scrollSnapshot(325) == live && r.lastScrollChanges == 1)
    r.scroll(false, 350)
    r.scroll(false, 400)
    r.observe(0, 60f, 450) // Idle time and changes stay out of the scroll window.
    check(live["120"] == 75L)
    check(r.scrollSnapshot(500) == mapOf("60" to 50L, "120" to 100L))
    check(r.lastScrollSnapshot(500) == r.scrollSnapshot(500))
    check(r.snapshot(500) == mapOf("60" to 200L, "120" to 200L))
    check(r.changes == 2 && r.scrollChanges == 1)

    r.scroll(true, 500)
    r.scroll(false, 500) // Zero-length reversals must not erase the last sample.
    check(r.lastScrollChanges == 1 && r.lastScrollSnapshot(500)["120"] == 100L)
    r.scroll(true, 500)
    r.observe(0, 90f, 500)
    r.scroll(false, 550)
    check(r.scrollChanges == 1 && r.lastScrollChanges == 0)
    check(r.lastScrollSnapshot(600) == mapOf("90" to 50L))
    check(r.scrollSnapshot(600) == mapOf("60" to 50L, "120" to 100L, "90" to 50L))
}

private fun interruptedScroll() {
    val r = DisplayRates()
    r.observe(0, 120f, 0)
    r.scroll(true, 100)
    r.stop(180)
    r.observe(0, 60f, 900)
    r.scroll(false, 950)
    check(r.lastScrollSnapshot(980) == mapOf("120" to 80L))
    r.scroll(true, 1000)
    r.observe(1, 90f, 1070)
    check(r.lastScrollSnapshot(1200) == mapOf("60" to 70L))
    r.scroll(true, 1200)
    r.observe(1, Float.POSITIVE_INFINITY, 1210)
    r.observe(1, 60f, 1300)
    check(r.lastScrollSnapshot(1400) == mapOf("90" to 10L))
    check(r.scrollSnapshot(1400) == mapOf("120" to 80L, "60" to 70L, "90" to 10L))
    check(r.scrollChanges == 0 && r.lastScrollChanges == 0 && r.changes == 0)
}
