package com.bayaan.nativeapp.migration

import android.app.LocaleManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.os.LocaleList
import android.os.Looper
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.core.os.LocaleListCompat
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.analytics.AnalyticsHttpTransport
import com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.createMainThreadEmptyComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.widget.BayaanWidgetSyncManager
import com.bayaan.nativeapp.widget.WidgetEngineGateway
import com.bayaan.nativeapp.widget.WidgetStorage
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.time.Duration
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.zip.CRC32
import kotlinx.coroutines.Dispatchers
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config

/**
 * End-to-end cold-boot Robolectric + live-JNI integration tests running the REAL production
 * [BayaanApplication.onCreate] + [MainActivity] (`onCreate`, `onStart`, `onResume`,
 * `BayaanLocalizationProvider`, `AndroidUpgradeProgressOverlay`, `BayaanWidgetSyncManager`,
 * `RustBayaanRepository`, `RustSettingsBridge`, and `BayaanNavHost`) against a seeded Android
 * RN v2.x sandbox.
 *
 * Directly verifies closure of:
 * 1. `R2-BLOCKER-1`: Zero pre-migration `app:settings:v1` / `i18n.language_preference` clobbering
 *    by `BayaanLocalizationProvider` on Frame 0, full preservation of all canonical migrated
 *    settings (`language == AR`, `languageChoice == AR`, `readingThemeId`, `darkReadingThemeId`,
 *    `rewayah`, `mushafScript`, `appearanceMode`, `accent`, `askEveryTime`, `lastScreenWasMushaf`),
 *    and deterministic cold Mushaf restore on Frame 0 after overlay dismissal.
 * 2. `R2-BLOCKER-2`: Zero destructive `bayaan_widgets` queue/snapshot deletion during/after
 *    migration failure (across cold `onStart()`, warm `pause().stop().start().resume()`, and
 *    explicit `BayaanWidgetSyncManager.syncAsync`) and exact `1x` `pendingTasbeeh` migration
 *    (`33`, NEVER double-counted to `66`).
 * 3. `R2-MINOR-1`: Process-scoped [BayaanApplication.launchRetryUpgradeMigration] recovery from
 *    cold-boot failure.
 * 4. `R2-MINOR-3`: Background-boot process startup without `MainActivity` hydrates migrated
 *    analytics consent + `device_id` without emitting a spurious `app_opened` event until
 *    `MainActivity` genuinely mounts in foreground.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = ColdBootUpgradeSeededApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
class AndroidColdBootUpgradeIntegrationTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadEmptyComposeRule()

    @Volatile
    private var lastPumpError: Throwable? = null

    @After
    fun tearDown() {
        runCatching {
            val app = ApplicationProvider.getApplicationContext<BayaanApplication>()
            if (app is ColdBootUpgradeSeededApplication) {
                app.startGate.countDown()
            }
            if (app is ColdBootPerAppLocaleOverrideApplication) {
                app.startGate.countDown()
            }
            app.getSystemService(LocaleManager::class.java)
                ?.setApplicationLocales(LocaleList.getEmptyLocaleList())
            app.shutdown()
        }
        runCatching {
            AppCompatDelegate.setApplicationLocales(LocaleListCompat.getEmptyLocaleList())
        }
    }

    private fun waitUntil(
        timeoutMs: Long = 10_000L,
        pumpCompose: Boolean = true,
        predicate: () -> Boolean,
    ): Boolean {
        lastPumpError = null
        val deadline = System.currentTimeMillis() + timeoutMs
        val mainLooper = Shadows.shadowOf(Looper.getMainLooper())
        while (System.currentTimeMillis() < deadline) {
            mainLooper.idle()
            if (pumpCompose) {
                runCatching { composeRule.mainClock.advanceTimeBy(16L) }
                    .onFailure { lastPumpError = it }
                runCatching { composeRule.waitForIdle() }
                    .onFailure { lastPumpError = it }
            }
            if (predicate()) return true
            mainLooper.idleFor(Duration.ofMillis(16L))
            if (predicate()) return true
            Thread.sleep(15L)
        }
        mainLooper.idle()
        if (pumpCompose) {
            runCatching { composeRule.waitForIdle() }
                .onFailure { lastPumpError = it }
        }
        return predicate()
    }

    // ── 1. End-to-End Cold-Boot RN v2 Upgrade (`R2-BLOCKER-1` & `R2-BLOCKER-2`) ─

    @Test
    @Config(sdk = [34], application = ColdBootUpgradeSeededApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun coldBootRnV2UpgradePreservesAllCanonicalSettingsExact1xTasbeehAndColdMushafRestore() {
        composeRule.mainClock.autoAdvance = false
        val app = ApplicationProvider.getApplicationContext<ColdBootUpgradeSeededApplication>()
        app.attachPlayerBridge(InMemoryPlayerBridge())

        // 1. Cold-boot probe synchronously entered Migrating BEFORE MainActivity mounts.
        assertTrue("Expected blocking upgrade startup before Frame 0", app.isBlockingUpgradeStartup())
        assertTrue(
            "Expected Migrating state, got ${app.upgradeMigrator.state.value}",
            app.upgradeMigrator.state.value is AndroidUpgradeState.Migrating,
        )

        // 2. Mount REAL MainActivity (onCreate + BayaanLocalizationProvider + Frame 0 + onStart + onResume)
        //    while migration is deterministically held in Migrating behind startGate.
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()
        assertTrue(
            "Expected upgrade progress overlay on Frame 0",
            waitUntil {
                runCatching {
                    composeRule.onNodeWithTag("android-upgrade-progress-overlay").assertIsDisplayed()
                    true
                }.getOrDefault(false)
            },
        )

        // 3. Prove ZERO pre-migration settings/language clobber (`R2-BLOCKER-1`) and ZERO
        //    premature pendingTasbeeh drain (`R2-BLOCKER-2`) while blocking migration is active!
        assertNull(
            "BayaanLocalizationProvider must NOT pre-write app:settings:v1 before migration",
            app.nativeEngine.engine.getPreference("app:settings:v1"),
        )
        assertNull(
            "BayaanLocalizationProvider must NOT pre-write i18n.language_preference before migration",
            app.nativeEngine.engine.getPreference("i18n.language_preference"),
        )
        assertEquals(
            "MainActivity.onStart() must NOT drain pendingTasbeeh into UserDb before Rust Stage 9",
            0u,
            app.nativeEngine.engine.getTasbihStats(TASBEEH_DATE).todayTotalTaps,
        )
        val rawWidgetsMidMigration = app.getLegacySharedPreferences(
            AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
            Context.MODE_PRIVATE,
        )
        assertEquals(
            "pendingTasbeeh must remain untouched in bayaan_widgets while migration is running",
            PENDING_TASBEEH_JSON,
            rawWidgetsMidMigration.getString("pendingTasbeeh", null),
        )
        assertEquals(CONFIG_42_JSON, rawWidgetsMidMigration.getString("config.42", null))

        // 4. Release background migration gate and wait for verified completion + overlay dismissal.
        app.startGate.countDown()
        assertTrue(
            "Expected live-JNI cold-boot upgrade migration to complete, got ${app.upgradeMigrator.state.value}",
            waitUntil(timeoutMs = 15_000L) {
                app.upgradeMigrator.state.value is AndroidUpgradeState.Completed
            },
        )
        assertFalse("Blocking startup must clear upon Completed", app.isBlockingUpgradeStartup())

        // 5. Verify ALL canonical migrated settings survived un-clobbered across Rust, Repository,
        //    SettingsBridge, and BayaanLocalizationController (`R2-BLOCKER-1`).
        val settings = app.settingsBridge.state.value
        val repoAppSettings = app.repository.observeAppSettings().value
        val repoPrefs = app.repository.observePreferences().value
        val ffiSettings = app.nativeEngine.engine.getAppSettings()

        assertEquals("Migrated Arabic language preserved in SettingsBridge", LanguageCode.AR, settings.language)
        assertEquals("Migrated AppLanguageChoice.AR preserved in SettingsBridge", AppLanguageChoice.AR, settings.languageChoice)
        assertEquals("Migrated Arabic language preserved in LocalizationController", LanguageCode.AR, app.localizationController.activeLanguage.value)
        assertEquals("Migrated AppLanguageChoice.AR preserved in LocalizationController", AppLanguageChoice.AR, app.localizationController.languageChoice.value)
        assertEquals("Migrated light readingThemeId preserved", "sand", settings.readingThemeId)
        assertEquals("Migrated darkReadingThemeId preserved", "dark-amber", settings.darkReadingThemeId)
        assertEquals("Migrated AppearanceMode.DARK preserved", AppearanceMode.DARK, settings.appearanceMode)
        assertEquals("Migrated primary accent preserved", "Teal", settings.accent)
        assertTrue("Migrated askEveryTime=true preserved", settings.askEveryTime)
        assertTrue("Migrated tajweed=true preserved", settings.tajweed)
        assertTrue("Migrated showThemes=true preserved", settings.showThemes)
        assertEquals("vertical", settings.mushafScrollDirection)
        assertEquals("fullscreen", settings.mushafPageDesign)
        assertEquals("Migrated rewayah WARSH preserved in Rust UserDb", FfiRewayahId.WARSH, ffiSettings.rewayah)
        assertEquals("Migrated rewayah WARSH preserved in Repository", RewayahId.WARSH, repoPrefs.rewayah)
        assertEquals("Migrated script MADANI1421 preserved in Rust UserDb", FfiMushafScript.MADANI1421, ffiSettings.mushafScript)
        assertEquals("Migrated script MADANI_1421 preserved in Repository", MushafScript.MADANI_1421, repoPrefs.mushafScript)
        assertEquals("Migrated language AR preserved in Rust UserDb", FfiLanguageCode.AR, ffiSettings.language)
        assertTrue("Migrated lastScreenWasMushaf preserved in Rust UserDb", ffiSettings.lastScreenWasMushaf)
        assertTrue(
            "Migrated lastScreenWasMushaf must be synchronously hydrated in Repository before Frame 0",
            repoAppSettings.lastScreenWasMushaf,
        )
        assertEquals(
            "Migrated analytics.device_id preserved unquoted",
            "dev-uuid-cold-boot-r3",
            app.nativeEngine.engine.getPreference("analytics.device_id"),
        )
        assertEquals("Migrated bookmarks count preserved", 2, app.nativeEngine.engine.listBookmarks().size)
        assertEquals(
            "Post-migration AppCompatDelegate sync watermark must be persisted as true",
            "true",
            app.nativeEngine.engine.getPreference(AndroidUpgradeMigrator.PREF_I18N_APPCOMPAT_LOCALE_SYNCED),
        )

        // 6. Verify BayaanNavHost executed cold Mushaf restore deterministically after overlay dismissal.
        val restoredMushaf = waitUntil { BayaanRoutes.routeBase(activity.lastObservedRoute) == "mushaf" }
        assertTrue(
            "Expected cold Mushaf restore to open Mushaf route (" +
                "observed=${activity.lastObservedRoute}, isMushaf=${activity.isMushafRouteActive}, " +
                "lifecycle=${activity.lifecycle.currentState}, finishing=${activity.isFinishing}, " +
                "destroyed=${activity.isDestroyed}, uiLang=${activity.lastObservedUiLanguage}, " +
                "dir=${activity.lastObservedLayoutDirection}, pumpErr=${lastPumpError?.stackTraceToString()})",
            restoredMushaf,
        )

        // 7. Verify EXACT 1x Tasbeeh count (33, NEVER double-counted to 66!) & post-verification
        //    widget queue drain with pinned config.42 preserved verbatim (`R2-BLOCKER-2`).
        assertEquals(
            "pendingTasbeeh must equal EXACTLY 33 (zero 2x double-counting)",
            33u,
            app.nativeEngine.engine.getTasbihStats(TASBEEH_DATE).todayTotalTaps,
        )
        val rawWidgetsAfter = app.getLegacySharedPreferences(
            AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
            Context.MODE_PRIVATE,
        )
        assertFalse(
            "pendingTasbeeh must be drained only after Rust verification passes",
            rawWidgetsAfter.contains("pendingTasbeeh"),
        )
        assertEquals("Pinned widget config.42 must survive verbatim", CONFIG_42_JSON, rawWidgetsAfter.getString("config.42", null))
        assertEquals("Live adhkarSession must survive verbatim", ADHKAR_SESSION_JSON, rawWidgetsAfter.getString("adhkarSession", null))

        repeat(6) {
            runCatching { composeRule.mainClock.advanceTimeBy(200L) }
            Shadows.shadowOf(Looper.getMainLooper()).idle()
            runCatching { composeRule.waitForIdle() }
        }
        controller.pause().stop().destroy()
    }

    // ── 2. Cold-Boot Failure Preservation Across Activity Resume + Retry Recovery (`R2-BLOCKER-2`, `R2-MINOR-1`) ─

    @Test
    @Config(sdk = [34], application = ColdBootFailureSeededApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun coldBootFailurePreservesAllLegacyWidgetQueuesAndFilesAcrossActivityResumeAndRecoversOnRetry() {
        composeRule.mainClock.autoAdvance = false
        val app = ApplicationProvider.getApplicationContext<ColdBootFailureSeededApplication>()
        app.attachPlayerBridge(InMemoryPlayerBridge())

        val qcfV2File = File(app.filesDir, "${AndroidLegacyMigrationDiscovery.QCF_FONTS_SUBDIR}/QCF2001.ttf")
        val stalePartFile = File(app.filesDir, "001_rec.mp3.part")
        assertTrue("Seeded QCF2001.ttf must exist before Activity launch", qcfV2File.isFile)
        assertTrue("Seeded .part file must exist before Activity launch", stalePartFile.isFile)

        // 1. Cold-boot probe failure put upgradeMigrator directly into Failed before MainActivity mounts.
        assertTrue("Expected Failed state on cold-boot probe error", app.upgradeMigrator.state.value is AndroidUpgradeState.Failed)
        assertTrue("Failed state must block app startup", app.isBlockingUpgradeStartup())

        // 2. Mount REAL MainActivity (cold onStart) AND cycle warm background/foreground (warm onStart)
        //    plus invoke BayaanWidgetSyncManager.syncAsync directly while still in Failed state.
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        assertTrue(
            "Expected error retry overlay on Frame 0",
            waitUntil {
                runCatching {
                    composeRule.onNodeWithTag("android-upgrade-progress-overlay").assertIsDisplayed()
                    true
                }.getOrDefault(false)
            },
        )
        controller.pause().stop()
        controller.start().resume()
        BayaanWidgetSyncManager.syncAsync(app)
        assertNull(
            "WidgetEngineGateway.refreshSnapshotFromEngine must be a no-op while blocked on Failed",
            WidgetEngineGateway.refreshSnapshotFromEngine(app, app.nativeEngine.engine),
        )
        assertEquals(
            "BayaanWidgetSyncManager.drainArtworkRequests must be a no-op while blocked on Failed",
            0,
            BayaanWidgetSyncManager.drainArtworkRequests(app, app.nativeEngine.engine),
        )
        // Prove live Home Screen widget config edits are NOT silently dropped during failure (`R3-MAJOR-3`).
        val liveConfig99 = """{"dhikrId":"92","label":"Alhamdulillah"}"""
        WidgetStorage.writeConfig(app, 99, liveConfig99)
        assertEquals(
            "Live Home Screen widget config writes must succeed even while blocked on Failed",
            liveConfig99,
            WidgetStorage.readConfigJson(app, 99),
        )
        Thread.sleep(200L)
        Shadows.shadowOf(Looper.getMainLooper()).idle()

        // 3. Assert 100% ZERO deletion and ZERO snapshot clobber across bayaan_widgets & disk!
        val rawWidgetsDuringFailure = app.getLegacySharedPreferences(
            AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
            Context.MODE_PRIVATE,
        )
        assertEquals(
            "pendingTasbeeh must NEVER be deleted on migration failure",
            PENDING_TASBEEH_JSON,
            rawWidgetsDuringFailure.getString("pendingTasbeeh", null),
        )
        assertEquals(
            "pendingEvents must NEVER be deleted on migration failure",
            PENDING_EVENTS_JSON,
            rawWidgetsDuringFailure.getString("pendingEvents", null),
        )
        assertEquals(
            "commandQueue must NEVER be deleted on migration failure",
            COMMAND_QUEUE_JSON,
            rawWidgetsDuringFailure.getString("commandQueue", null),
        )
        assertEquals(
            "config.42 must remain untouched on migration failure",
            CONFIG_42_JSON,
            rawWidgetsDuringFailure.getString("config.42", null),
        )
        assertEquals(
            "Pre-upgrade widget snapshot must NEVER be overwritten with empty pre-migration UserDb",
            PRE_UPGRADE_SNAPSHOT_JSON,
            rawWidgetsDuringFailure.getString("snapshot", null),
        )
        assertEquals(
            "No pendingTasbeeh may be prematurely drained into UserDb on failure",
            0u,
            app.nativeEngine.engine.getTasbihStats(TASBEEH_DATE).todayTotalTaps,
        )
        assertTrue("QCF2001.ttf must remain untouched on disk after migration failure", qcfV2File.isFile)
        assertTrue("001_rec.mp3.part must remain untouched on disk after migration failure", stalePartFile.isFile)

        // 4. Recover by clicking the REAL overlay Retry button wired to process-scoped
        //    `app.launchRetryUpgradeMigration()` (`R3-MAJOR-2`) and verify full parity!
        app.shouldFailProbe = false
        composeRule.onNodeWithTag("android-upgrade-retry-button").assertIsDisplayed().performClick()
        assertTrue(
            "Expected overlay Retry button to complete recovery, got ${app.upgradeMigrator.state.value}",
            waitUntil(timeoutMs = 15_000L) {
                app.upgradeMigrator.state.value is AndroidUpgradeState.Completed
            },
        )
        assertFalse(app.isBlockingUpgradeStartup())
        assertEquals(
            "Retry recovery must import pendingTasbeeh EXACTLY ONCE (33)",
            33u,
            app.nativeEngine.engine.getTasbihStats(TASBEEH_DATE).todayTotalTaps,
        )
        assertFalse(rawWidgetsDuringFailure.contains("pendingTasbeeh"))
        assertEquals(CONFIG_42_JSON, rawWidgetsDuringFailure.getString("config.42", null))
        assertEquals(liveConfig99, rawWidgetsDuringFailure.getString("config.99", null))
        assertEquals(LanguageCode.AR, app.settingsBridge.state.value.language)
        assertEquals(AppLanguageChoice.AR, app.settingsBridge.state.value.languageChoice)
        assertEquals("sand", app.settingsBridge.state.value.readingThemeId)
        assertEquals(FfiRewayahId.WARSH, app.nativeEngine.engine.getAppSettings().rewayah)
        assertTrue(app.repository.observeAppSettings().value.lastScreenWasMushaf)

        repeat(6) {
            runCatching { composeRule.mainClock.advanceTimeBy(200L) }
            Shadows.shadowOf(Looper.getMainLooper()).idle()
            runCatching { composeRule.waitForIdle() }
        }
        controller.pause().stop().destroy()
    }

    // ── 3. Background Boot Without MainActivity Suppresses `app_opened` (`R2-MINOR-3`) ─

    @Test
    @Config(sdk = [34], application = ColdBootBackgroundSeededApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun backgroundBootWithoutMainActivityHydratesConsentWithoutEmittingAppOpened() {
        composeRule.mainClock.autoAdvance = false
        val app = ApplicationProvider.getApplicationContext<ColdBootBackgroundSeededApplication>()
        app.attachPlayerBridge(InMemoryPlayerBridge())

        // 1. Wait for cold-boot upgrade migration to complete in background WITHOUT mounting MainActivity.
        assertTrue(
            "Expected background-boot upgrade migration to complete, got ${app.upgradeMigrator.state.value}",
            waitUntil(timeoutMs = 15_000L, pumpCompose = false) {
                app.upgradeMigrator.state.value is AndroidUpgradeState.Completed
            },
        )
        app.analyticsCoordinator.flush()

        // 2. Migrated analytics consent & device_id hydrated cleanly, but ZERO `app_opened` fired!
        assertTrue(app.nativeEngine.engine.analyticsGetConsent())
        assertEquals("dev-uuid-bg-boot", app.nativeEngine.engine.getPreference("analytics.device_id"))
        assertTrue(
            "Analytics policy must be hydrated and ready to capture after background upgrade",
            app.analyticsCoordinator.policy.value.isReadyToCapture,
        )
        assertTrue(
            "Background process boot without MainActivity must emit ZERO app_opened payloads, got ${app.postedPayloads}",
            app.postedPayloads.isEmpty(),
        )

        // 3. When MainActivity later mounts in foreground, app_opened emits cleanly with migrated device_id.
        assertTrue(
            "Repository appSettings.lastScreenWasMushaf must be hydrated BEFORE MainActivity mounts",
            app.repository.observeAppSettings().value.lastScreenWasMushaf,
        )
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        val activity = controller.get()
        assertTrue(
            "Foreground MainActivity mount must emit app_opened with migrated unquoted device_id",
            waitUntil {
                app.analyticsCoordinator.flush()
                app.postedPayloads.any {
                    it.contains("\"event\":\"app_opened\"") &&
                        it.contains("\"distinct_id\":\"dev-uuid-bg-boot\"")
                }
            },
        )
        // Let Compose Navigation settle its initial cold-restore NavBackStackEntry lifecycle
        // past INITIALIZED (including AnimatedContent's 700ms default transition) before teardown.
        val settledMushaf = waitUntil {
            BayaanRoutes.routeBase(activity.lastObservedRoute) == "mushaf" &&
                activity.isMushafRouteActive
        }
        assertTrue(
            "Expected cold Mushaf restore to settle on foreground launch (" +
                "route=${activity.lastObservedRoute}, isMushaf=${activity.isMushafRouteActive}, " +
                "lastReadPage=${app.nativeEngine.getLastReadPage()}, " +
                "lastScreenWasMushaf=${app.repository.observeAppSettings().value.lastScreenWasMushaf}, " +
                "uiLang=${activity.lastObservedUiLanguage}, dir=${activity.lastObservedLayoutDirection}, " +
                "lifecycle=${activity.lifecycle.currentState}, finishing=${activity.isFinishing}, " +
                "pumpErr=${lastPumpError})",
            settledMushaf,
        )
        repeat(6) {
            runCatching { composeRule.mainClock.advanceTimeBy(200L) }
            Shadows.shadowOf(Looper.getMainLooper()).idle()
            runCatching { composeRule.waitForIdle() }
        }
        controller.pause().stop().destroy()
    }

    // ── 4. Android 13+ Pre-Existing Per-App Locale Override Does Not Clobber Migration (`R3-BLOCKER-1`) ─

    @Test
    @Config(sdk = [34], application = ColdBootPerAppLocaleOverrideApplication::class, qualifiers = "w411dp-h915dp-xxhdpi")
    fun coldBootUpgradeWithPreExistingAndroid13PerAppLocalePreservesAllMigratedSettings() {
        composeRule.mainClock.autoAdvance = false
        val app = ApplicationProvider.getApplicationContext<ColdBootPerAppLocaleOverrideApplication>()
        app.attachPlayerBridge(InMemoryPlayerBridge())

        assertTrue("Expected blocking upgrade startup before Frame 0", app.isBlockingUpgradeStartup())
        val controller = Robolectric.buildActivity(MainActivity::class.java).setup()
        assertTrue(
            "Expected upgrade progress overlay on Frame 0",
            waitUntil {
                runCatching {
                    composeRule.onNodeWithTag("android-upgrade-progress-overlay").assertIsDisplayed()
                    true
                }.getOrDefault(false)
            },
        )

        // Pre-existing Android 13+ Per-App Locale ("en") is active on LocaleManager, yet
        // BayaanLocalizationProvider MUST NOT pre-write `app:settings:v1` or
        // `i18n.language_preference` while migration is blocking startup!
        val activity = controller.get()
        val appTags = app.getSystemService(LocaleManager::class.java)?.applicationLocales?.toLanguageTags()
        val actTags = activity.getSystemService(LocaleManager::class.java)?.applicationLocales?.toLanguageTags()
        val appCompatTags = AppCompatDelegate.getApplicationLocales().toLanguageTags()
        assertTrue(
            "Expected pre-existing Per-App Locale 'en' to be present during cold-boot probe " +
                "(appTags='$appTags', actTags='$actTags', appCompatTags='$appCompatTags', seedErr=${app.localeSeedError})",
            appCompatTags.startsWith("en"),
        )
        assertNull(
            "Pre-existing Per-App Locale must NOT write default app:settings:v1 before migration",
            app.nativeEngine.engine.getPreference("app:settings:v1"),
        )
        assertNull(
            "Pre-existing Per-App Locale must NOT write i18n.language_preference before migration",
            app.nativeEngine.engine.getPreference("i18n.language_preference"),
        )

        app.startGate.countDown()
        assertTrue(
            "Expected migration to complete cleanly with pre-existing Per-App Locale",
            waitUntil(timeoutMs = 15_000L) {
                app.upgradeMigrator.state.value is AndroidUpgradeState.Completed
            },
        )

        // All canonical migrated RN v2 settings survived un-clobbered!
        val settings = app.settingsBridge.state.value
        val ffiSettings = app.nativeEngine.engine.getAppSettings()
        assertEquals(LanguageCode.AR, settings.language)
        assertEquals(AppLanguageChoice.AR, settings.languageChoice)
        assertEquals(LanguageCode.AR, app.localizationController.activeLanguage.value)
        assertEquals("sand", settings.readingThemeId)
        assertEquals("dark-amber", settings.darkReadingThemeId)
        assertEquals(AppearanceMode.DARK, settings.appearanceMode)
        assertEquals("Teal", settings.accent)
        assertTrue(settings.askEveryTime)
        assertEquals(FfiRewayahId.WARSH, ffiSettings.rewayah)
        assertEquals(FfiMushafScript.MADANI1421, ffiSettings.mushafScript)
        assertTrue(ffiSettings.lastScreenWasMushaf)
        assertTrue(app.repository.observeAppSettings().value.lastScreenWasMushaf)
        assertTrue(AppCompatDelegate.getApplicationLocales().toLanguageTags().startsWith("ar"))

        repeat(6) {
            runCatching { composeRule.mainClock.advanceTimeBy(200L) }
            Shadows.shadowOf(Looper.getMainLooper()).idle()
            runCatching { composeRule.waitForIdle() }
        }
        controller.pause().stop().destroy()
    }

    internal companion object {
        const val TASBEEH_DATE = "2026-11-18"
        const val PENDING_TASBEEH_JSON = """[{"dhikrId":"91","count":33,"day":"2026-11-18","reset":false}]"""
        const val PENDING_EVENTS_JSON = """[{"name":"glance_tap","ts":1730030000000}]"""
        const val COMMAND_QUEUE_JSON = """[{"command":{"type":"play"},"enqueuedAt":1730030000000}]"""
        const val ADHKAR_SESSION_JSON = """{"period":"evening","index":1}"""
        const val CONFIG_42_JSON = """{"dhikrId":"91","label":"SubhanAllah"}"""
        const val PRE_UPGRADE_SNAPSHOT_JSON = """{"version":2,"source":"rn_v2_pre_upgrade"}"""
    }
}

/** Real [BayaanApplication] subclass seeding a full Android RN v2 sandbox before `super.onCreate()`. */
class ColdBootUpgradeSeededApplication : BayaanApplication() {
    val startGate: CountDownLatch = CountDownLatch(1)

    override fun onCreate() {
        runCatching { AppCompatDelegate.setApplicationLocales(LocaleListCompat.getEmptyLocaleList()) }
        ColdBootSandboxSeeder.seedFullSandbox(
            app = this,
            analyticsEnabled = false,
            deviceId = "dev-uuid-cold-boot-r3",
            includeCommandQueue = false,
        )
        super.onCreate()
    }

    override fun awaitColdBootUpgradeStartGate() {
        startGate.await(10, TimeUnit.SECONDS)
    }
}

/**
 * Real [BayaanApplication] subclass simulating an Android 13+ Play Store upgrade where a
 * pre-existing Per-App Language override (`"en"`) is already persisted in `LocaleManager`
 * while the RN v2 sandbox carries Arabic (`"ar"`) + custom themes/rewayah/Mushaf session.
 */
class ColdBootPerAppLocaleOverrideApplication : BayaanApplication() {
    val startGate: CountDownLatch = CountDownLatch(1)

    @Volatile
    var localeSeedError: Throwable? = null

    override fun onCreate() {
        runCatching {
            // Simulate an existing Android 13+ Play Store install whose one-time AppCompat
            // API 32->33 storage sync already ran (AppLocalesMetadataHolderService enabled)
            // so AppCompatActivity.attachBaseContext does not overwrite the OS LocaleManager
            // override with empty legacy XML storage.
            packageManager.setComponentEnabledSetting(
                ComponentName(this, "androidx.appcompat.app.AppLocalesMetadataHolderService"),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            val lm = requireNotNull(getSystemService(LocaleManager::class.java)) {
                "LocaleManager service was null on SDK 34"
            }
            lm.applicationLocales = LocaleList.forLanguageTags("en")
        }.onFailure { localeSeedError = it }
        ColdBootSandboxSeeder.seedFullSandbox(
            app = this,
            analyticsEnabled = false,
            deviceId = "dev-uuid-per-app-locale",
            includeCommandQueue = false,
        )
        super.onCreate()
    }

    override fun awaitColdBootUpgradeStartGate() {
        startGate.await(10, TimeUnit.SECONDS)
    }
}

/** Real [BayaanApplication] subclass simulating a cold-boot probe failure with retryable recovery. */
class ColdBootFailureSeededApplication : BayaanApplication() {
    @Volatile
    var shouldFailProbe: Boolean = true

    override fun onCreate() {
        runCatching { AppCompatDelegate.setApplicationLocales(LocaleListCompat.getEmptyLocaleList()) }
        ColdBootSandboxSeeder.seedFullSandbox(
            app = this,
            analyticsEnabled = false,
            deviceId = "dev-uuid-cold-boot-fail",
            includeCommandQueue = true,
        )
        super.onCreate()
    }

    override fun probeColdBootUpgradeRequirement(): AndroidMigrationRequirement {
        if (shouldFailProbe) {
            throw IllegalStateException("Simulated cold-boot probe failure")
        }
        return super.probeColdBootUpgradeRequirement()
    }
}

/** Real [BayaanApplication] subclass verifying background-boot analytics without mounting `MainActivity`. */
class ColdBootBackgroundSeededApplication : BayaanApplication() {
    val postedPayloads: CopyOnWriteArrayList<String> = CopyOnWriteArrayList()

    override fun createAnalyticsCoordinator(): BayaanAnalyticsCoordinator =
        BayaanAnalyticsCoordinator(
            engineProvider = { nativeEngine.engine },
            buildAnalyticsEnabled = true,
            postHogApiKey = "phc_cold_boot_bg_test",
            sentryDsn = "",
            transport = AnalyticsHttpTransport { _, _, _, body ->
                postedPayloads += body.toString(Charsets.UTF_8)
                200
            },
            ioDispatcher = Dispatchers.Unconfined,
            watchdogDispatcher = Dispatchers.Unconfined,
            enablePeriodicPostHogFlush = false,
        )

    override fun onCreate() {
        runCatching { AppCompatDelegate.setApplicationLocales(LocaleListCompat.getEmptyLocaleList()) }
        ColdBootSandboxSeeder.seedFullSandbox(
            app = this,
            analyticsEnabled = true,
            deviceId = "dev-uuid-bg-boot",
            includeCommandQueue = false,
        )
        super.onCreate()
    }
}

/** Minimal self-contained authentic RN v2 Android sandbox seeder for cold-boot integration tests. */
private object ColdBootSandboxSeeder {

    fun seedFullSandbox(
        app: BayaanApplication,
        analyticsEnabled: Boolean,
        deviceId: String,
        includeCommandQueue: Boolean,
    ) {
        val filesDir = app.filesDir.apply { mkdirs() }
        val sqliteDir = File(filesDir, AndroidLegacyMigrationDiscovery.SQLITE_SUBDIR).apply { mkdirs() }
        val mmkvDir = File(filesDir, AndroidLegacyMigrationDiscovery.MMKV_SUBDIR).apply { mkdirs() }
        val qcfDir = File(filesDir, AndroidLegacyMigrationDiscovery.QCF_FONTS_SUBDIR).apply { mkdirs() }
        val rkFile = app.getDatabasePath(AndroidLegacyMigrationDiscovery.RK_STORAGE_DB_NAME)
        rkFile.parentFile?.mkdirs()

        execSqlite(
            File(sqliteDir, "verse-annotations.db"),
            """
            CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            INSERT INTO bookmarks VALUES ('cb-bm-1', '2:255', 2, 255, 1730000000000);
            INSERT INTO bookmarks VALUES ('cb-bm-2', '18:10', 18, 10, 1730000001000);
            INSERT INTO notes VALUES ('cb-note-1', '2:255', 2, 255, 'Cold boot note', 1730000002000, 1730000002000);
            """.trimIndent(),
        )

        val rkEntries = linkedMapOf(
            "analytics-consent-store" to """{"state":{"analyticsEnabled":$analyticsEnabled},"version":0}""",
            "settings-storage" to """{"state":{"askEveryTime":true,"defaultReciterSelection":"useDefault","browseViewMode":"list","browseSortOption":"revelation","reciterProfileViewMode":"card","reciterProfileSortOption":"desc","reciterPreferences":{},"recitersViewOpenCount":3},"version":0}""",
            "theme-storage" to """{"state":{"themeMode":"dark","primaryColor":"Teal"},"version":0}""",
            "mushaf-settings" to JsonObject(
                mapOf(
                    "state" to JsonObject(
                        mapOf(
                            "rewayah" to JsonPrimitive("warsh"),
                            "showTajweed" to JsonPrimitive(true),
                            "showThemes" to JsonPrimitive(true),
                            "showWBW" to JsonPrimitive(true),
                            "mushafRenderer" to JsonPrimitive("dk_v2"),
                            "viewMode" to JsonPrimitive("reading"),
                            "scrollDirection" to JsonPrimitive("vertical"),
                            "pageLayout" to JsonPrimitive("fullscreen"),
                            "lightThemeId" to JsonPrimitive("sand"),
                            "darkThemeId" to JsonPrimitive("dark-amber"),
                        ),
                    ),
                    "version" to JsonPrimitive(22),
                ),
            ).toString(),
        )
        writeRkStorage(rkFile, rkEntries)

        writeMmkvV4(mmkvDir, "i18n") {
            putString("language_preference", "ar")
        }
        writeMmkvV4(mmkvDir, "mushaf-session") {
            putBool("lastScreenWasMushaf", true)
            putF64("lastReadPage", 293.0)
        }
        writeMmkvV4(mmkvDir, "analytics") {
            putString("device_id", deviceId)
        }

        File(qcfDir, "QCF2001.ttf").writeBytes("legacy-qcf-v2-bytes".toByteArray())
        File(filesDir, "001_rec.mp3.part").writeBytes("partial-mp3-bytes".toByteArray())

        val widgetsEditor = app.getLegacySharedPreferences(
            AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME,
            Context.MODE_PRIVATE,
        ).edit()
            .clear()
            .putString("pendingTasbeeh", AndroidColdBootUpgradeIntegrationTest.PENDING_TASBEEH_JSON)
            .putString("pendingEvents", AndroidColdBootUpgradeIntegrationTest.PENDING_EVENTS_JSON)
            .putString("adhkarSession", AndroidColdBootUpgradeIntegrationTest.ADHKAR_SESSION_JSON)
            .putString("config.42", AndroidColdBootUpgradeIntegrationTest.CONFIG_42_JSON)
            .putString("snapshot", AndroidColdBootUpgradeIntegrationTest.PRE_UPGRADE_SNAPSHOT_JSON)
        if (includeCommandQueue) {
            widgetsEditor.putString("commandQueue", AndroidColdBootUpgradeIntegrationTest.COMMAND_QUEUE_JSON)
        }
        widgetsEditor.commit()
    }

    private fun execSqlite(dbFile: File, sql: String) {
        val db = SQLiteDatabase.openDatabase(
            dbFile.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or
                SQLiteDatabase.CREATE_IF_NECESSARY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            db.rawQuery("PRAGMA journal_mode=DELETE;", null).use { it.moveToFirst() }
            for (stmt in sql.split(';')) {
                val trimmed = stmt.trim()
                if (trimmed.isNotEmpty()) db.execSQL(trimmed)
            }
        } finally {
            db.close()
        }
    }

    private fun writeRkStorage(dbFile: File, entries: Map<String, String>) {
        val db = SQLiteDatabase.openDatabase(
            dbFile.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or
                SQLiteDatabase.CREATE_IF_NECESSARY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            db.rawQuery("PRAGMA journal_mode=DELETE;", null).use { it.moveToFirst() }
            db.execSQL("CREATE TABLE IF NOT EXISTS catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);")
            for ((k, v) in entries) {
                db.execSQL("INSERT OR REPLACE INTO catalystLocalStorage (key, value) VALUES (?, ?);", arrayOf(k, v))
            }
        } finally {
            db.close()
        }
    }

    private class MmkvBuilder {
        private val recordsBuf = ByteArrayOutputStream()

        fun putString(key: String, value: String) {
            val utf8 = value.toByteArray(Charsets.UTF_8)
            val inner = ByteArrayOutputStream()
            writeVarint32(utf8.size, inner)
            inner.write(utf8)
            appendRaw(key, inner.toByteArray())
        }

        fun putF64(key: String, value: Double) {
            val bytes = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putDouble(value).array()
            appendRaw(key, bytes)
        }

        fun putBool(key: String, value: Boolean) {
            appendRaw(key, byteArrayOf(if (value) 1 else 0))
        }

        fun buildPayload(): ByteArray {
            val out = ByteArrayOutputStream()
            writeVarint32(0, out)
            out.write(recordsBuf.toByteArray())
            return out.toByteArray()
        }

        private fun appendRaw(key: String, rawVal: ByteArray) {
            val keyBytes = key.toByteArray(Charsets.UTF_8)
            writeVarint32(keyBytes.size, recordsBuf)
            recordsBuf.write(keyBytes)
            writeVarint32(rawVal.size, recordsBuf)
            recordsBuf.write(rawVal)
        }

        private fun writeVarint32(value: Int, out: ByteArrayOutputStream) {
            var v = value
            while ((v and 0x7F.inv()) != 0) {
                out.write((v and 0x7F) or 0x80)
                v = v ushr 7
            }
            out.write(v and 0x7F)
        }
    }

    private fun writeMmkvV4(dir: File, storeId: String, build: MmkvBuilder.() -> Unit) {
        val builder = MmkvBuilder().apply(build)
        val payload = builder.buildPayload()
        val crcDigest = CRC32().apply { update(payload) }.value.toInt()
        val data = ByteArray(4 + payload.size)
        System.arraycopy(payload, 0, data, 4, payload.size)

        val crc = ByteArray(112)
        val crcBuf = ByteBuffer.wrap(crc).order(ByteOrder.LITTLE_ENDIAN)
        crcBuf.putInt(0, crcDigest)
        crcBuf.putInt(4, 4)
        crcBuf.putInt(8, 1)
        crcBuf.putInt(28, payload.size)
        crcBuf.putLong(104, 0L)

        File(dir, storeId).writeBytes(data)
        File(dir, "$storeId.crc").writeBytes(crc)
    }
}
