package com.bayaan.nativeapp.benchmark

import androidx.benchmark.macro.BaselineProfileMode
import androidx.benchmark.macro.CompilationMode
import androidx.benchmark.macro.FrameTimingMetric
import androidx.benchmark.macro.StartupMode
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.LargeTest
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Physical-device 120 Hz / 60 Hz Jetpack Macrobenchmark suite measuring `FrameTimingMetric`
 * (`frameDurationCpuMs` P50/P90/P95/P99 and `frameOverrunMs`) across Bayaan's native Android
 * Mushaf pager, Digital Khatt `MushafCanvas` (`Canvas.drawGlyphs` API 31+ / `drawTextRun` API 24-30),
 * and QCF V4 `QcfPageCanvas` (`COLR`/`CPAL` + 24-typeface LRU).
 *
 * Maps directly to A12 quantitative gates (`ANDROID_SPEC.md §5`) & hardware sign-off `HW-01`:
 * - Frame budget: `<= 8.33 ms` at 120 Hz (`<= 16.67 ms` at 60 Hz), jank `< 1%` (`frameOverrunMs <= 0` P95+)
 * - Zero UniFFI calls or Paint/Rect allocations inside `Canvas.onDraw`
 * - Cooperative `FfiCancellationToken` off-main shaping during rapid multi-page flings
 *
 * Note on Renderer Selection (`dk_v2` vs `qcf_v2` COLR/CPAL):
 * - By default, Bayaan opens the user's persisted Mushaf renderer (`dk_v2` on fresh install).
 * - To benchmark QCF V4 `COLR`/`CPAL` (`QcfPageCanvas`), switch to QCF 1440 in Mushaf Settings
 *   (pre-caching pages 1..60 + 293 + 604) before running this suite on the physical device.
 *
 * Execute on a connected 120 Hz physical Android device:
 * ```bash
 * ./gradlew :benchmark:connectedBenchmarkAndroidTest \
 *   -PbayaanIncludeBenchmark=true \
 *   -Pandroid.testInstrumentationRunnerArguments.class=com.bayaan.nativeapp.benchmark.MushafScrollBenchmark
 * ```
 */
@LargeTest
@RunWith(AndroidJUnit4::class)
class MushafScrollBenchmark {

    @get:Rule
    val benchmarkRule = MacrobenchmarkRule()

    /**
     * Sustained multi-page physical-RTL horizontal pager fling across dense 15-line Mushaf pages
     * (`MushafScreen` `HorizontalPager(reverseLayout = true)` + `MushafCanvas` / `QcfPageCanvas`).
     *
     * Launches page 50 (Surah Al-Imran, dense 15-line layout), flings forward 12 pages in RTL
     * book order (left-to-right swipe), performs 3 smooth slow drags to stress interactive
     * 120 Hz frame pacing, and flings back 6 pages to exercise warm LRU cache hits.
     */
    @Test
    fun mushafHorizontalRtlPagerFling120Hz() {
        benchmarkRule.measureRepeated(
            packageName = BenchmarkConfig.targetPackageName,
            metrics = listOf(FrameTimingMetric()),
            compilationMode = CompilationMode.Partial(
                baselineProfileMode = BaselineProfileMode.UseIfAvailable,
                warmupIterations = 3,
            ),
            startupMode = StartupMode.WARM,
            iterations = BenchmarkConfig.iterations(BenchmarkConfig.DEFAULT_SCROLL_ITERATIONS),
            setupBlock = {
                pressHome()
                startActivityAndWait(BenchmarkConfig.mushafDeepLinkIntent(pageNumber = 50, warmSingleTop = false))
                BenchmarkConfig.waitForMushafPageRendered(device = device, expectedPage = 50)
            },
        ) {
            // 1. Rapid forward RTL page turns (pages 50 -> 62): stresses off-main rustybuzz / QCF shaping & Canvas draw.
            repeat(12) {
                BenchmarkConfig.swipeMushafNextPageRtl(device, steps = 8)
                device.waitForIdle(250L)
            }

            // 2. Smooth continuous drags (pages 62 -> 65): stresses sustained 120 Hz (8.33 ms) frame overrun.
            repeat(3) {
                BenchmarkConfig.dragMushafSlowRtlForward(device, steps = 28)
                device.waitForIdle(350L)
            }

            // 3. Rapid backward RTL page turns (pages 65 -> 59): validates warm LRU typeface/shaping hit pacing.
            repeat(6) {
                BenchmarkConfig.swipeMushafPreviousPageRtl(device, steps = 8)
                device.waitForIdle(250L)
            }
        }
    }

    /**
     * Warm single-instance deep-link page jumps (`bayaan://mushaf/{page}`) interleaved with
     * adjacent page turns across structurally diverse Quran pages:
     * - Page 1: Al-Fatihah (centered opening ornament + Surah banner)
     * - Page 42: Al-Baqarah / Ayat al-Kursi (dense 15 lines + Tajweed/Allah spans)
     * - Page 293: Al-Kahf (Surah header + Basmala transition mid-page)
     * - Page 604: Al-Ikhlas / Al-Falaq / An-Nas (3 Surah headers on final page)
     *
     * Exercises `MainActivity.onNewIntent` single-instance reuse (zero duplicate Mushaf stack),
     * Rust shaping cache churn, and QCF V4 24-typeface LRU switching.
     */
    @Test
    fun mushafWarmDeepLinkJumpsAndCanvasSwitch() {
        val jumpPages = listOf(42, 293, 604, 50, 1)
        benchmarkRule.measureRepeated(
            packageName = BenchmarkConfig.targetPackageName,
            metrics = listOf(FrameTimingMetric()),
            compilationMode = CompilationMode.Partial(
                baselineProfileMode = BaselineProfileMode.UseIfAvailable,
                warmupIterations = 3,
            ),
            startupMode = StartupMode.WARM,
            iterations = BenchmarkConfig.iterations(BenchmarkConfig.DEFAULT_SCROLL_ITERATIONS),
            setupBlock = {
                pressHome()
                startActivityAndWait(BenchmarkConfig.mushafDeepLinkIntent(pageNumber = 1, warmSingleTop = false))
                BenchmarkConfig.waitForMushafPageRendered(device = device, expectedPage = 1)
            },
        ) {
            for (page in jumpPages) {
                BenchmarkConfig.launchWarmMushafDeepLink(device = device, pageNumber = page)
                BenchmarkConfig.waitForMushafPageRendered(device = device, expectedPage = page)
                // Adjacent swipe on each jumped region to verify neighbor pre-shaping (`beyondViewportPageCount = 1`).
                if (page < 604) {
                    BenchmarkConfig.swipeMushafNextPageRtl(device, steps = 10)
                    device.waitForIdle(300L)
                } else {
                    BenchmarkConfig.swipeMushafPreviousPageRtl(device, steps = 10)
                    device.waitForIdle(300L)
                }
            }
        }
    }

    /**
     * Exercises single-tap immersive chrome toggles (`MushafTopChromeBar` & `MushafBottomChromeBar`
     * `AnimatedVisibility`) interleaved with 120 Hz RTL page swipes.
     *
     * Verifies Compose stability / strong-skipping on `MushafCanvas` and `QcfPageCanvas`: toggling
     * chrome visibility MUST NOT trigger unnecessary Canvas invalidations or drop 120 Hz frames.
     */
    @Test
    fun mushafImmersiveChromeToggleDuringScroll() {
        benchmarkRule.measureRepeated(
            packageName = BenchmarkConfig.targetPackageName,
            metrics = listOf(FrameTimingMetric()),
            compilationMode = CompilationMode.Partial(
                baselineProfileMode = BaselineProfileMode.UseIfAvailable,
                warmupIterations = 3,
            ),
            startupMode = StartupMode.WARM,
            iterations = BenchmarkConfig.iterations(BenchmarkConfig.DEFAULT_SCROLL_ITERATIONS),
            setupBlock = {
                pressHome()
                startActivityAndWait(BenchmarkConfig.mushafDeepLinkIntent(pageNumber = 42, warmSingleTop = false))
                BenchmarkConfig.waitForMushafPageRendered(device = device, expectedPage = 42)
            },
        ) {
            val centerX = device.displayWidth / 2
            val centerY = device.displayHeight / 2

            repeat(5) {
                // Single tap toggles immersive chrome (hides/shows top & bottom chrome + status bar).
                device.click(centerX, centerY)
                device.waitForIdle(400L)

                // Swipe to next page immediately after chrome animation.
                BenchmarkConfig.swipeMushafNextPageRtl(device, steps = 12)
                device.waitForIdle(350L)

                // Single tap restores chrome.
                device.click(centerX, centerY)
                device.waitForIdle(400L)
            }
        }
    }
}
