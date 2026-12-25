package com.bayaan.nativeapp.benchmark

import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.benchmark.macro.BaselineProfileMode
import androidx.benchmark.macro.CompilationMode
import androidx.benchmark.macro.ExperimentalMacrobenchmarkApi
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import java.util.regex.Pattern
import org.junit.Assert.assertTrue

/**
 * Shared configuration and UiAutomator helpers for Bayaan Android A12 physical-device
 * Jetpack Macrobenchmark suites (`HW-01` & `HW-06`).
 *
 * Targets the authoritative Play Store package identity (`com.bayaan.app`, `ANDROID_SPEC.md §2.1`)
 * and aligns selectors directly with production Compose semantics in:
 * - `HomeScreen.kt`: `testTag("home_screen_root")`, `testTag("home_shelf_list")`
 * - `MushafCanvas.kt` & `QcfPageCanvas.kt`: `semantics { contentDescription = "Mushaf, Page $page..." }`
 * - `MushafScreen.kt`: physical-RTL `HorizontalPager(reverseLayout = true)`
 */
internal object BenchmarkConfig {

    const val DEFAULT_PACKAGE_NAME: String = "com.bayaan.app"
    const val DEFAULT_STARTUP_ITERATIONS: Int = 5
    const val DEFAULT_SCROLL_ITERATIONS: Int = 5
    const val CONTENT_READY_TIMEOUT_MS: Long = 10_000L
    const val PAGE_SETTLE_IDLE_MS: Long = 1_500L

    val targetPackageName: String
        get() = InstrumentationRegistry.getArguments()
            .getString("bayaan.benchmark.targetPackage")
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: DEFAULT_PACKAGE_NAME

    fun iterations(defaultCount: Int): Int {
        val raw = InstrumentationRegistry.getArguments()
            .getString("bayaan.benchmark.iterations")
            ?.trim()
            ?.toIntOrNull()
        return raw?.coerceIn(1, 50) ?: defaultCount
    }

    /**
     * Compilation mode of the Mushaf suites: the state of an app installed from Google Play.
     *
     * Below API 34, and without root, Macrobenchmark can only reach that state by uninstalling the app, which
     * deletes the renderer choice and the cached QCF fonts. Runs that depend on such prepared state pass the
     * `bayaan.benchmark.keepAppData=true` argument, and there the compilation state is left as it is.
     */
    @OptIn(ExperimentalMacrobenchmarkApi::class)
    fun mushafCompilationMode(): CompilationMode {
        val keepAppData = InstrumentationRegistry.getArguments()
            .getString("bayaan.benchmark.keepAppData")
            ?.trim()
            .equals("true", ignoreCase = true)
        return if (keepAppData && Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            CompilationMode.Ignore()
        } else {
            CompilationMode.Partial(
                baselineProfileMode = BaselineProfileMode.UseIfAvailable,
                warmupIterations = 3,
            )
        }
    }

    fun mushafDeepLinkIntent(pageNumber: Int, warmSingleTop: Boolean = false): Intent {
        val clamped = pageNumber.coerceIn(1, 604)
        return Intent(Intent.ACTION_VIEW, Uri.parse("bayaan://mushaf/$clamped")).apply {
            `package` = targetPackageName
            addCategory(Intent.CATEGORY_DEFAULT)
            addCategory(Intent.CATEGORY_BROWSABLE)
            addFlags(
                if (warmSingleTop) {
                    Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                } else {
                    Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
                },
            )
        }
    }

    /**
     * Dispatches a warm `bayaan://mushaf/<page>` deep link via `am start` into an already
     * foregrounded `singleTask` `MainActivity` (`onNewIntent`).
     *
     * Avoids `MacrobenchmarkScope.startActivityAndWait`, which waits for `Until.newWindow()` and
     * stalls/throws when reusing the live `singleTask` Activity window.
     */
    fun launchWarmMushafDeepLink(device: UiDevice, pageNumber: Int) {
        val clamped = pageNumber.coerceIn(1, 604)
        device.executeShellCommand(
            "am start -a android.intent.action.VIEW -d bayaan://mushaf/$clamped -p $targetPackageName",
        )
    }

    /**
     * Waits until the main Bayaan process window is foregrounded and either the hydrated
     * Home shelf list (`home_shelf_list` / scrollable root) or a restored Mushaf page canvas
     * (`Mushaf, Page ...`) has rendered its first interactive content frame.
     */
    fun waitForInitialContentReady(
        device: UiDevice,
        timeoutMs: Long = CONTENT_READY_TIMEOUT_MS,
    ) {
        val pkg = targetPackageName
        val pkgVisible = device.wait(Until.hasObject(By.pkg(pkg).depth(0)), timeoutMs)
        assertTrue(
            "Timed out waiting for $pkg window to reach foreground within ${timeoutMs}ms",
            pkgVisible,
        )

        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            if (
                device.hasObject(By.res(pkg, "home_shelf_list")) ||
                device.hasObject(By.res("home_shelf_list")) ||
                device.hasObject(By.res(pkg, "home_screen_root")) ||
                device.hasObject(By.res("home_screen_root")) ||
                device.hasObject(By.descContains("Mushaf, Page")) ||
                device.hasObject(By.pkg(pkg).scrollable(true))
            ) {
                device.waitForIdle(PAGE_SETTLE_IDLE_MS)
                return
            }
            Thread.sleep(50L)
        }
        // Final idle wait so TTFD/TTID capture finishes cleanly even if semantics differ by locale.
        device.waitForIdle(PAGE_SETTLE_IDLE_MS)
    }

    /**
     * Waits until a Mushaf page (`MushafCanvas` or `QcfPageCanvas`) exposes the accessibility node
     * `"Mushaf, Page <N>, <Surah>"`. The surah is only named once the page data is loaded; before that the
     * node of the still empty page reads `"Mushaf, Page <N>"`. UiAutomator matches the whole description,
     * so the pattern has to cover the surah too.
     */
    fun waitForMushafPageRendered(
        device: UiDevice,
        expectedPage: Int? = null,
        timeoutMs: Long = CONTENT_READY_TIMEOUT_MS,
    ) {
        val selector = if (expectedPage != null) {
            By.desc(Pattern.compile("Mushaf, Page $expectedPage, .+"))
        } else {
            By.desc(Pattern.compile("Mushaf, Page \\d+, .+"))
        }
        val found = device.wait(Until.hasObject(selector), timeoutMs)
        assertTrue(
            "Timed out waiting for Mushaf page canvas (${expectedPage ?: "any"}) within ${timeoutMs}ms. " +
                "Verify com.bayaan.app has staged bayaan_data assets and bayaan://mushaf deep links registered.",
            found,
        )
        device.waitForIdle(PAGE_SETTLE_IDLE_MS)
    }

    /**
     * Performs a physical-RTL Mushaf forward page turn (`page N -> page N+1`).
     *
     * Because `MushafScreen.kt` configures `HorizontalPager(reverseLayout = true)` inside an
     * explicit LTR container for authentic Arabic book turning, advancing to the next page drags
     * from left (~18% display width) toward right (~84% display width).
     */
    fun swipeMushafNextPageRtl(device: UiDevice, steps: Int = 10) {
        val width = device.displayWidth
        val height = device.displayHeight
        val startX = (width * 0.18f).toInt()
        val endX = (width * 0.84f).toInt()
        val midY = (height * 0.50f).toInt()
        device.swipe(startX, midY, endX, midY, steps)
    }

    /**
     * Performs a physical-RTL Mushaf previous page turn (`page N -> page N-1`), dragging
     * from right (~84% display width) toward left (~18% display width).
     */
    fun swipeMushafPreviousPageRtl(device: UiDevice, steps: Int = 10) {
        val width = device.displayWidth
        val height = device.displayHeight
        val startX = (width * 0.84f).toInt()
        val endX = (width * 0.18f).toInt()
        val midY = (height * 0.50f).toInt()
        device.swipe(startX, midY, endX, midY, steps)
    }

    /**
     * Performs a smooth continuous horizontal drag without fast ballistic fling to stress-test
     * 120 Hz per-frame draw latency (`8.33 ms` frame budget) during interactive page dragging.
     */
    fun dragMushafSlowRtlForward(device: UiDevice, steps: Int = 28) {
        val width = device.displayWidth
        val height = device.displayHeight
        val startX = (width * 0.16f).toInt()
        val endX = (width * 0.86f).toInt()
        val midY = (height * 0.50f).toInt()
        device.drag(startX, midY, endX, midY, steps)
    }
}
