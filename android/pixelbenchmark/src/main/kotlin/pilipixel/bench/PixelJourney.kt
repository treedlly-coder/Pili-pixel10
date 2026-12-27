package pilipixel.bench

import androidx.benchmark.macro.*
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Until
import org.junit.Rule
import org.junit.Test

private const val APP = "io.github.treedllycoder.pilipixel10.bench"

class PixelJourney {
    @get:Rule val bench = MacrobenchmarkRule()
    private val runs = InstrumentationRegistry.getArguments().getString("runs")
        ?.toIntOrNull()?.coerceIn(1, 30) ?: 5

    @Test fun cold() = bench.measureRepeated(
        packageName = APP, metrics = listOf(StartupTimingMetric()),
        compilationMode = CompilationMode.None(), startupMode = StartupMode.COLD,
        iterations = runs, setupBlock = { pressHome() }
    ) { startActivityAndWait() }

    private fun MacrobenchmarkScope.awaitFeed() {
        check(device.wait(Until.hasObject(By.res("pixel_feed_video")), 20000)) {
            "No ordinary video cards. Check network and select the App feed."
        }
    }

    private fun MacrobenchmarkScope.scroll() {
        val x = device.displayWidth / 2
        val top = device.displayHeight / 3
        val bottom = device.displayHeight * 3 / 4
        repeat(3) { device.swipe(x, bottom, x, top, 36); device.waitForIdle(750) }
        repeat(3) { device.swipe(x, top, x, bottom, 36); device.waitForIdle(750) }
        awaitFeed()
    }

    @Test fun feed() = bench.measureRepeated(
        packageName = APP, metrics = listOf(FrameTimingMetric()),
        compilationMode = CompilationMode.None(), iterations = runs,
        setupBlock = { startActivityAndWait(); awaitFeed() }
    ) { scroll() }

    @Test fun watchAndReturn() = bench.measureRepeated(
        packageName = APP, metrics = listOf(FrameTimingMetric()),
        compilationMode = CompilationMode.None(), iterations = runs,
        setupBlock = { startActivityAndWait(); awaitFeed() }
    ) {
        val card = device.findObjects(By.res("pixel_feed_video"))
            .first { it.visibleBounds.height() > device.displayHeight / 10 }
        val start = android.os.SystemClock.elapsedRealtimeNanos()
        card.click()
        check(device.wait(Until.hasObject(By.res("pixel_vod_ready")), 25000)) {
            "Enable autoplay and disable automatic fullscreen."
        }
        // Includes UiAutomator polling. Report separately from renderer frames.
        val elapsed = (android.os.SystemClock.elapsedRealtimeNanos() - start) / 1_000_000
        InstrumentationRegistry.getInstrumentation().sendStatus(0, android.os.Bundle().apply {
            putLong("clickToReadyObservedMs", elapsed)
        })
        device.pressBack()
        awaitFeed()
    }

    @OptIn(ExperimentalMetricApi::class)
    @Test fun energy() = bench.measureRepeated(
        packageName = APP,
        metrics = listOf(PowerMetric(PowerMetric.Energy())),
        compilationMode = CompilationMode.None(), iterations = runs,
        setupBlock = { startActivityAndWait(); awaitFeed() }
    ) { scroll() }
}
