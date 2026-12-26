package com.bayaan.nativeapp.shell

import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.net.Uri
import android.os.LocaleList
import android.os.Looper
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.os.LocaleListCompat
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.createMainThreadEmptyComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.navigation.DeepLinkTarget
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.settings.applyLanguageSelection
import com.bayaan.nativeapp.widget.WidgetClock
import com.bayaan.nativeapp.widget.WidgetConfigJson
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetStorage
import java.io.File
import java.time.Duration
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config

/**
 * Full [MainActivity] Robolectric lifecycle tests verifying:
 * - Phone orientation lock (`SCREEN_ORIENTATION_PORTRAIT`) vs Tablet / unfolded foldable
 *   orientation unlock (`SCREEN_ORIENTATION_UNSPECIFIED`).
 * - Dynamic foldable unfold via `onConfigurationChanged` unlocking orientation live.
 * - Warm `onNewIntent` deep-link routing strictly via Rust `parseDeepLinkWithContext` (incl.
 *   `?t=<seconds>` reciter deep links, Mushaf single-instance reuse, and forbidden route rejection).
 * - End-to-end Share-In `ACTION_SEND` (single file -> Rust `UserDb` persistence + `OpenOrganizeSheet`)
 *   and `ACTION_SEND_MULTIPLE` (multi-file -> Rust `UserDb` persistence + `NavigateToUploadsList`)
 *   running safely on `lifecycleScope` without self-cancellation.
 * - Warm `onStart()` foreground resume draining pending Tasbeeh taps into Rust `UserDb`.
 * - API 30 (`Build.VERSION_CODES.R`) Level-6 root hardware Back calling `moveTaskToBack(false)`
 *   instead of finishing [MainActivity].
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = BayaanApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BayaanMainActivityLifecycleRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadEmptyComposeRule()

    @After
    fun tearDown() {
        runCatching {
            AppCompatDelegate.setApplicationLocales(LocaleListCompat.getEmptyLocaleList())
        }
        runCatching {
            ApplicationProvider.getApplicationContext<BayaanApplication>().shutdown()
        }
    }

    private fun attachSafeTestPlayer(): BayaanApplication {
        composeRule.mainClock.autoAdvance = false
        val app = ApplicationProvider.getApplicationContext<BayaanApplication>()
        app.attachPlayerBridge(InMemoryPlayerBridge())
        return app
    }

    private fun waitUntil(timeoutMs: Long = 5_000L, predicate: () -> Boolean): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        val mainLooper = Shadows.shadowOf(Looper.getMainLooper())
        while (System.currentTimeMillis() < deadline) {
            mainLooper.idle()
            runCatching { composeRule.mainClock.advanceTimeBy(16L) }
            runCatching { composeRule.waitForIdle() }
            if (predicate()) return true
            mainLooper.idleFor(Duration.ofMillis(16L))
            if (predicate()) return true
            Thread.sleep(15L)
        }
        mainLooper.idle()
        runCatching { composeRule.waitForIdle() }
        return predicate()
    }

    @Test
    fun phonePinsPortraitAndFoldableUnfoldUnlocksOrientationLive() {
        attachSafeTestPlayer()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()
        assertEquals(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT, activity.requestedOrientation)

        // Simulate unfolding a foldable to 720dp x 840dp without Activity recreation.
        val unfoldedConfig = Configuration(activity.resources.configuration).apply {
            screenWidthDp = 720
            screenHeightDp = 840
            smallestScreenWidthDp = 720
        }
        activity.onConfigurationChanged(unfoldedConfig)
        assertEquals(ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED, activity.requestedOrientation)

        // Simulate refolding back to phone outer screen (360dp x 800dp) outside Mushaf.
        val foldedConfig = Configuration(activity.resources.configuration).apply {
            screenWidthDp = 360
            screenHeightDp = 800
            smallestScreenWidthDp = 360
        }
        activity.isMushafRouteActive = false
        activity.onConfigurationChanged(foldedConfig)
        assertEquals(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT, activity.requestedOrientation)

        controller.pause().stop().destroy()
    }

    /**
     * Before Android 15 the height leaves out the system bars. As a phone the tablet was turned upright again,
     * where it was a tablet and free to turn, and so on.
     */
    @Test
    fun aSmallTabletHeldSidewaysIsNotTurnedBack() {
        attachSafeTestPlayer()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()
        for ((width, height) in listOf(600 to 888, 960 to 528, 600 to 888)) {
            activity.onConfigurationChanged(
                Configuration(activity.resources.configuration).apply {
                    screenWidthDp = width
                    screenHeightDp = height
                    smallestScreenWidthDp = 600
                },
            )
            assertEquals("$width x $height", ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED, activity.requestedOrientation)
        }
        controller.pause().stop().destroy()
    }

    @Test
    @Config(sdk = [34], application = BayaanApplication::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun tabletUnlocksOrientationOnColdLaunch() {
        attachSafeTestPlayer()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()
        assertEquals(ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED, activity.requestedOrientation)
        controller.pause().stop().destroy()
    }

    @Test
    fun warmOnNewIntentRoutesCanonicalDeepLinksAndRejectsForbiddenRoutes() {
        attachSafeTestPlayer()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()
        assertNotNull(activity)
        assertTrue(
            "Expected initial Home route (observed=${activity.lastObservedRoute})",
            waitUntil { activity.lastObservedRoute == BayaanRoutes.HOME },
        )

        // Warm reciter deep link with ?rewayah=warsh&t=90
        controller.newIntent(
            Intent(Intent.ACTION_VIEW, Uri.parse("bayaan://reciter/mishary-alafasy/18?rewayah=warsh&t=90")),
        )
        assertTrue(
            "Expected Reciter detail route to activate on warm intent, got ${activity.lastObservedRoute}",
            waitUntil { activity.lastObservedRoute == BayaanRoutes.RECITER_DETAIL_PATTERN },
        )

        // Warm Mushaf query deep link (rewritten in Rust to MushafPage reuse)
        controller.newIntent(
            Intent(Intent.ACTION_VIEW, Uri.parse("bayaan://mushaf?page=42")),
        )
        assertTrue(
            "Expected Mushaf route to activate on warm intent, got ${activity.lastObservedRoute}",
            waitUntil { BayaanRoutes.routeBase(activity.lastObservedRoute) == "mushaf" && activity.isMushafRouteActive },
        )

        // Forbidden Hifz / Khatmah routes must be rejected cleanly without overwriting Mushaf route
        val routeBeforeForbidden = activity.lastObservedRoute
        controller.newIntent(Intent(Intent.ACTION_VIEW, Uri.parse("bayaan://hifz")))
        controller.newIntent(Intent(Intent.ACTION_VIEW, Uri.parse("bayaan://khatmah")))
        Shadows.shadowOf(Looper.getMainLooper()).idle()
        assertNull("Forbidden deep links must not populate pendingDeepLink", activity.peekPendingDeepLink())
        assertEquals(routeBeforeForbidden, activity.lastObservedRoute)

        assertFalse(activity.isFinishing)
        controller.pause().stop().destroy()
    }

    @Test
    fun actionSendSingleAudioImportsIntoRustUserDbAndRoutesToOrganizeWithoutSelfCancellation() {
        val app = attachSafeTestPlayer()
        val audioFile = File(tempFolder.newFolder("share_single"), "recitation_single.mp3").apply {
            writeBytes(ByteArray(1024) { 0x55 })
        }
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "audio/mpeg"
            putExtra(Intent.EXTRA_STREAM, Uri.fromFile(audioFile))
        }

        val controller = Robolectric.buildActivity(MainActivity::class.java, shareIntent).setup()
        val activity = controller.get()

        // Action was cleared upon ingestion so configuration changes will never re-import the file.
        assertEquals(null, activity.intent.action)

        // Import coroutine must NOT self-cancel on pendingShareIn clearing: must persist in Rust UserDb
        // and emit DeepLinkTarget.Uploads(organizeUploadId = <id>).
        assertTrue(
            "Expected single Share-In import to complete and set post-import Uploads target " +
                "(target=${activity.lastShareInPostImportTarget}, route=${activity.lastObservedRoute}, " +
                "pendingUris=${activity.peekPendingShareUris().size}, upgrade=${app.upgradeMigrator.state.value})",
            waitUntil { activity.lastShareInPostImportTarget is DeepLinkTarget.Uploads },
        )
        val postTarget = activity.lastShareInPostImportTarget as DeepLinkTarget.Uploads
        assertNotNull("Single Share-In must set organizeUploadId", postTarget.organizeUploadId)

        val persisted = app.nativeEngine.engine.listUserUploads()
        assertTrue(
            "Expected persisted Rust UserDb upload matching ${postTarget.organizeUploadId}",
            persisted.any { it.id == postTarget.organizeUploadId && it.originalFilename == "recitation_single.mp3" },
        )
        assertTrue(
            "Expected Uploads route to activate after Share-In import, got ${activity.lastObservedRoute}",
            waitUntil { BayaanRoutes.routeBase(activity.lastObservedRoute) == "uploads" },
        )
        assertFalse(activity.isFinishing)
        controller.pause().stop().destroy()
    }

    @Test
    fun actionSendMultipleAudioImportsAllFilesIntoRustUserDbAndRoutesToUploadsList() {
        val app = attachSafeTestPlayer()
        val dir = tempFolder.newFolder("share_multi")
        val audio1 = File(dir, "clip_one.mp3").apply { writeBytes(ByteArray(1024) { 0x31 }) }
        val audio2 = File(dir, "clip_two.m4a").apply { writeBytes(ByteArray(1536) { 0x32 }) }
        val shareIntent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
            type = "audio/*"
            putParcelableArrayListExtra(
                Intent.EXTRA_STREAM,
                arrayListOf(Uri.fromFile(audio1), Uri.fromFile(audio2)),
            )
        }

        val controller = Robolectric.buildActivity(MainActivity::class.java, shareIntent).setup()
        val activity = controller.get()

        assertTrue(
            "Expected multi-file Share-In import to complete",
            waitUntil { activity.lastShareInPostImportTarget is DeepLinkTarget.Uploads },
        )
        val postTarget = activity.lastShareInPostImportTarget as DeepLinkTarget.Uploads
        assertNull("Multi-file Share-In must navigate to uploads list (organizeUploadId == null)", postTarget.organizeUploadId)

        val persistedNames = app.nativeEngine.engine.listUserUploads().map { it.originalFilename }.toSet()
        assertTrue(persistedNames.contains("clip_one.mp3"))
        assertTrue(persistedNames.contains("clip_two.m4a"))
        assertFalse(activity.isFinishing)
        controller.pause().stop().destroy()
    }

    @Test
    fun warmOnStartForegroundResumeDrainsPendingWidgetTasbeehIntoRustUserDb() {
        val app = attachSafeTestPlayer()
        app.getSharedPreferences(WidgetStorage.PREFS_NAME, Context.MODE_PRIVATE).edit().clear().commit()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val dhikrId = WidgetConfigJson.DEFAULT_DHIKR_ID
        val todayYmd = WidgetClock.localDayKey()

        // Background activity, then simulate 2 Home Screen Tasbeeh taps while app is stopped.
        controller.pause().stop()
        repeat(2) {
            WidgetEngineGateway.appendPendingTasbeeh(
                context = app,
                dhikrId = dhikrId,
                todayYmd = todayYmd,
                reset = false,
                engine = app.nativeEngine.engine,
            )
        }
        assertTrue(WidgetStorage.readPendingTasbeehJson(app).contains(dhikrId))

        // Warm foreground resume triggers onStart() -> BayaanWidgetSyncManager.syncAsync(app)
        // which drains pendingTasbeeh into Rust UserDb and refreshes widget snapshot.
        controller.start().resume()
        assertTrue(
            "Expected warm onStart() to drain pendingTasbeeh into Rust UserDb",
            waitUntil {
                WidgetStorage.readPendingTasbeehJson(app) == "[]" &&
                    app.nativeEngine.engine.getTasbihStats(todayYmd).todayTotalTaps >= 2u
            },
        )
        controller.pause().stop().destroy()
    }

    @Test
    @Config(sdk = [30], application = BayaanApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun api30RootBackMovesTaskToBackInsteadOfFinishingActivity() {
        attachSafeTestPlayer()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()

        // Pressing Back on Home root on Android 11 (API 30) invokes moveTaskToBack(false)
        // rather than calling finish().
        activity.onBackPressedDispatcher.onBackPressed()
        assertFalse("API <= 30 root Back must moveTaskToBack rather than finish()", activity.isFinishing)
        assertTrue(activity.onBackPressedDispatcher.hasEnabledCallbacks())

        controller.pause().stop().destroy()
    }

    @Test
    @Config(sdk = [34], application = BayaanApplication::class, qualifiers = "ar-rEG-ldrtl-w411dp-h915dp-xxhdpi")
    fun arabicDeviceColdLaunchPreservesSystemChoiceAndRendersRtlWithoutLetterSpacing() {
        val app = attachSafeTestPlayer()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()

        assertTrue(
            "Expected MainActivity BayaanTheme to receive Arabic RTL without letter spacing " +
                "(dir=${activity.lastObservedLayoutDirection}, ls=${activity.lastObservedAllowsLetterSpacing}, " +
                "lang=${activity.lastObservedUiLanguage})",
            waitUntil {
                activity.lastObservedLayoutDirection == LayoutDirection.Rtl &&
                    activity.lastObservedAllowsLetterSpacing == false &&
                    activity.lastObservedUiLanguage == LanguageCode.AR
            },
        )
        assertEquals(AppLanguageChoice.SYSTEM, app.localizationController.languageChoice.value)
        assertEquals(LanguageCode.AR, app.localizationController.activeLanguage.value)
        val persistedPref = app.nativeEngine.engine.getPreference(RustSettingsBridge.KEY_LANGUAGE_PREFERENCE)
        assertFalse(
            "Cold launch on Arabic device must NOT clobber i18n.language_preference to 'en' (got=$persistedPref)",
            persistedPref?.trim()?.trim('"').equals("en", ignoreCase = true),
        )

        controller.pause().stop().destroy()
    }

    @Test
    fun mainActivityLanguageSwitchEnArEnSystemAndLiveOnConfigurationChangedReconcileWithoutReversion() {
        val app = attachSafeTestPlayer()
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()

        assertTrue(
            "Expected initial English LTR on en-US device",
            waitUntil {
                activity.lastObservedLayoutDirection == LayoutDirection.Ltr &&
                    activity.lastObservedUiLanguage == LanguageCode.EN
            },
        )

        // 1. Switch EN -> AR via canonical applyLanguageSelection: must NOT revert while async IO runs.
        applyLanguageSelection(
            choice = AppLanguageChoice.AR,
            engine = app.nativeEngine.engine,
            bridge = app.settingsBridge,
            localizationController = app.localizationController,
            onLanguageChanged = {},
            deviceLocaleTags = listOf("en-US"),
        )
        assertTrue(
            "Expected AR switch to apply RTL immediately without reversion",
            waitUntil {
                activity.lastObservedLayoutDirection == LayoutDirection.Rtl &&
                    activity.lastObservedAllowsLetterSpacing == false &&
                    activity.lastObservedUiLanguage == LanguageCode.AR
            },
        )
        runBlocking { app.settingsBridge.awaitPendingWrites() }
        assertTrue(
            "AR RTL must remain stable after async SettingsBridge persistence completes",
            waitUntil {
                activity.lastObservedLayoutDirection == LayoutDirection.Rtl &&
                    app.localizationController.activeLanguage.value == LanguageCode.AR &&
                    app.localizationController.languageChoice.value == AppLanguageChoice.AR
            },
        )
        assertTrue(AppCompatDelegate.getApplicationLocales().toLanguageTags().startsWith("ar"))

        // 2. Switch AR -> EN: must flip cleanly back to LTR without reversion.
        applyLanguageSelection(
            choice = AppLanguageChoice.EN,
            engine = app.nativeEngine.engine,
            bridge = app.settingsBridge,
            localizationController = app.localizationController,
            onLanguageChanged = {},
            deviceLocaleTags = listOf("en-US"),
        )
        runBlocking { app.settingsBridge.awaitPendingWrites() }
        assertTrue(
            "Expected EN switch to flip back to LTR",
            waitUntil {
                activity.lastObservedLayoutDirection == LayoutDirection.Ltr &&
                    activity.lastObservedAllowsLetterSpacing == true &&
                    activity.lastObservedUiLanguage == LanguageCode.EN
            },
        )
        assertTrue(AppCompatDelegate.getApplicationLocales().toLanguageTags().startsWith("en"))

        // 3. Switch EN -> SYSTEM: clears per-app AppCompatDelegate override & persists 'system'.
        applyLanguageSelection(
            choice = AppLanguageChoice.SYSTEM,
            engine = app.nativeEngine.engine,
            bridge = app.settingsBridge,
            localizationController = app.localizationController,
            onLanguageChanged = {},
            deviceLocaleTags = listOf("en-US"),
        )
        runBlocking { app.settingsBridge.awaitPendingWrites() }
        assertTrue(AppCompatDelegate.getApplicationLocales().isEmpty)
        assertEquals(AppLanguageChoice.SYSTEM, app.localizationController.languageChoice.value)

        // 4. Live OS locale transition en-US -> ar-EG via onConfigurationChanged (configChanges="...|locale|layoutDirection").
        val arConfig = Configuration(activity.resources.configuration).apply {
            setLocales(LocaleList.forLanguageTags("ar-EG"))
        }
        activity.onConfigurationChanged(arConfig)
        assertTrue(
            "Expected live onConfigurationChanged(ar-EG) in SYSTEM mode to flip MainActivity to Arabic RTL",
            waitUntil {
                activity.lastObservedLayoutDirection == LayoutDirection.Rtl &&
                    activity.lastObservedAllowsLetterSpacing == false &&
                    activity.lastObservedUiLanguage == LanguageCode.AR &&
                    app.localizationController.languageChoice.value == AppLanguageChoice.SYSTEM
            },
        )

        controller.pause().stop().destroy()
    }
}
