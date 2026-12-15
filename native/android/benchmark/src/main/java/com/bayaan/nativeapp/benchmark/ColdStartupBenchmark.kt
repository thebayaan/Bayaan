package com.bayaan.nativeapp.benchmark

import androidx.benchmark.macro.BaselineProfileMode
import androidx.benchmark.macro.CompilationMode
import androidx.benchmark.macro.FrameTimingMetric
import androidx.benchmark.macro.StartupMode
import androidx.benchmark.macro.StartupTimingMetric
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.LargeTest
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Physical-device Jetpack Macrobenchmark suite measuring **TTID** (`timeToInitialDisplayMs`) and
 * **TTFD** (`timeToFullDisplayMs`) for Bayaan Native Android (`com.bayaan.app`).
 *
 * Maps directly to A12 quantitative gates (`ANDROID_SPEC.md §5`) & hardware sign-off `HW-06`:
 * - Rust Phase 1 `BayaanEngine.openFast` `< 15 ms` (verified in Modal Cloud JNI benchmark)
 * - Native Android cold TTID target: `>= 2.5x–3x` faster than `origin/develop@e7495f2e` RN Release
 * - Captures `StartupTimingMetric()` (TTID + TTFD via `reportFullyDrawn` / `ReportDrawnWhen`)
 *   alongside `FrameTimingMetric()` so first-frame hydration stalls are immediately surfaced.
 *
 * Execute on a connected physical Android device (Android 10+ / API 29+ recommended for full
 * Perfetto + `<profileable>` traces):
 * ```bash
 * ./gradlew :benchmark:connectedBenchmarkAndroidTest \
 *   -PbayaanIncludeBenchmark=true \
 *   -Pandroid.testInstrumentationRunnerArguments.class=com.bayaan.nativeapp.benchmark.ColdStartupBenchmark
 * ```
 */
@LargeTest
@RunWith(AndroidJUnit4::class)
class ColdStartupBenchmark {

    @get:Rule
    val benchmarkRule = MacrobenchmarkRule()

    /**
     * Worst-case cold launch immediately after installation with zero ART AOT compilation
     * (`CompilationMode.None()`). Measures raw JIT + Phase 1 `openFast` + first Compose frame.
     */
    @Test
    fun startupColdCompilationNone() {
        benchmarkRule.measureRepeated(
            packageName = BenchmarkConfig.targetPackageName,
            metrics = listOf(StartupTimingMetric(), FrameTimingMetric()),
            compilationMode = CompilationMode.None(),
            startupMode = StartupMode.COLD,
            iterations = BenchmarkConfig.iterations(BenchmarkConfig.DEFAULT_STARTUP_ITERATIONS),
            setupBlock = {
                pressHome()
            },
        ) {
            startActivityAndWait()
            BenchmarkConfig.waitForInitialContentReady(device)
        }
    }

    /**
     * Authoritative production Google Play cold launch (`CompilationMode.Partial` with
     * `BaselineProfileMode.UseIfAvailable` + 3 warmup iterations). Primary TTID/TTFD comparison
     * benchmark against `origin/develop@e7495f2e` React Native + Hermes Release (`HW-06`).
     */
    @Test
    fun startupColdCompilationPartial() {
        benchmarkRule.measureRepeated(
            packageName = BenchmarkConfig.targetPackageName,
            metrics = listOf(StartupTimingMetric(), FrameTimingMetric()),
            compilationMode = CompilationMode.Partial(
                baselineProfileMode = BaselineProfileMode.UseIfAvailable,
                warmupIterations = 3,
            ),
            startupMode = StartupMode.COLD,
            iterations = BenchmarkConfig.iterations(BenchmarkConfig.DEFAULT_STARTUP_ITERATIONS),
            setupBlock = {
                pressHome()
            },
        ) {
            startActivityAndWait()
            BenchmarkConfig.waitForInitialContentReady(device)
        }
    }

    /**
     * Warm Activity launch (process resident in memory, `MainActivity` recreated). Measures
     * Compose root tree inflation + cached `BayaanEngine` hydration bind time.
     */
    @Test
    fun startupWarmCompilationPartial() {
        benchmarkRule.measureRepeated(
            packageName = BenchmarkConfig.targetPackageName,
            metrics = listOf(StartupTimingMetric(), FrameTimingMetric()),
            compilationMode = CompilationMode.Partial(
                baselineProfileMode = BaselineProfileMode.UseIfAvailable,
                warmupIterations = 3,
            ),
            startupMode = StartupMode.WARM,
            iterations = BenchmarkConfig.iterations(BenchmarkConfig.DEFAULT_STARTUP_ITERATIONS),
            setupBlock = {
                pressHome()
            },
        ) {
            startActivityAndWait()
            BenchmarkConfig.waitForInitialContentReady(device)
        }
    }

    /**
     * Cold deep-link startup directly into Mushaf page 42 (Surah Al-Baqarah / Ayat al-Kursi)
     * via `bayaan://mushaf/42`. Measures end-to-end TTID/TTFD from cold process start through
     * Rust `openFast`, deep-link routing, off-main page shaping, and native Canvas draw.
     */
    @Test
    fun startupColdDeepLinkMushafPage42() {
        benchmarkRule.measureRepeated(
            packageName = BenchmarkConfig.targetPackageName,
            metrics = listOf(StartupTimingMetric(), FrameTimingMetric()),
            compilationMode = CompilationMode.Partial(
                baselineProfileMode = BaselineProfileMode.UseIfAvailable,
                warmupIterations = 3,
            ),
            startupMode = StartupMode.COLD,
            iterations = BenchmarkConfig.iterations(BenchmarkConfig.DEFAULT_STARTUP_ITERATIONS),
            setupBlock = {
                pressHome()
            },
        ) {
            startActivityAndWait(BenchmarkConfig.mushafDeepLinkIntent(pageNumber = 42, warmSingleTop = false))
            BenchmarkConfig.waitForMushafPageRendered(device = device, expectedPage = 42)
        }
    }
}
