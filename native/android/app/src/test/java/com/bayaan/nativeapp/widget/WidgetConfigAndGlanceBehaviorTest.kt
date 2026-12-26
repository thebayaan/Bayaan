package com.bayaan.nativeapp.widget

import android.app.Application
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.RemoteViews
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import androidx.datastore.preferences.core.emptyPreferences
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.compose
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.widget.bedtime.BedtimeConfigContent
import com.bayaan.nativeapp.widget.quicksurah.QuickSurahConfigContent
import com.bayaan.nativeapp.widget.ui.BayaanWidgetConfigTheme
import com.bayaan.nativeapp.widget.ui.WidgetConfigDialogSurface
import com.bayaan.nativeapp.widget.ui.WidgetSizes
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicInteger

/**
 * Interactive Robolectric + Compose tests for widget configuration screens and Glance state wiring:
 * - Verifies [QuickSurahConfigContent] and [BedtimeConfigContent] sub-step hardware Back returns
 *   to the config Menu rather than exiting the configuration Activity (`R1-MAJOR-7`).
 * - Verifies [com.bayaan.nativeapp.widget.ui.WidgetConfigOptionList] exposes TalkBack
 *   [Role.RadioButton] + selected semantics on picker rows.
 * - Verifies [GlanceState.stored] hydrates complete Rust snapshot/content/catalog/situational
 *   inputs for all 12 Android Glance widget kinds.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class WidgetConfigAndGlanceBehaviorTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private val morningFridayMs = 1_796_977_800_000L
    private val utcTz: TimeZone = TimeZone.getTimeZone("UTC")
    private val nextWidgetId = AtomicInteger(4001)

    @After
    fun tearDown() {
        WidgetEngineLocator.setEngineProviderForTesting(null)
        WidgetEngineGateway.clearCaches()
        ArabicBitmap.clearCache()
        WidgetGlyphBitmaps.clearCache()
    }

    private data class RenderedGlanceTree(
        val remoteViews: RemoteViews,
        val texts: List<String>,
        val imageCount: Int,
        val viewCount: Int,
    )

    private fun composeAndInspectWidget(
        context: Context,
        widget: GlanceAppWidget,
        size: DpSize,
        appWidgetId: Int = nextWidgetId.getAndIncrement(),
    ): RenderedGlanceTree {
        val glanceId = requireNotNull(
            GlanceAppWidgetManager(context).getGlanceIdBy(
                Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId),
            ),
        )
        val remoteViews = runBlocking {
            withContext(Dispatchers.Default) {
                withTimeout(15_000L) {
                    widget.compose(
                        context = context,
                        id = glanceId,
                        size = size,
                        state = emptyPreferences(),
                    )
                }
            }
        }
        assertNotEquals(
            "Expected valid RemoteViews layoutId for ${widget::class.java.simpleName} at $size",
            0,
            remoteViews.layoutId,
        )
        val host = FrameLayout(context)
        val rootView = remoteViews.apply(context, host)
        val texts = mutableListOf<String>()
        var images = 0
        var views = 0
        fun walk(v: View) {
            views++
            if (v is TextView) {
                val t = v.text?.toString()?.trim().orEmpty()
                if (t.isNotEmpty()) texts.add(t)
            }
            if (v is ImageView && v.drawable != null) {
                images++
            }
            if (v is ViewGroup) {
                for (i in 0 until v.childCount) {
                    walk(v.getChildAt(i))
                }
            }
        }
        walk(rootView)
        assertTrue(
            "Expected inflated views for ${widget::class.java.simpleName} at $size",
            views > 0,
        )
        return RenderedGlanceTree(
            remoteViews = remoteViews,
            texts = texts,
            imageCount = images,
            viewCount = views,
        )
    }

    @Test
    fun quickSurahConfigBackHandlerReturnsToMenuAndExposesRadioButtonSemantics() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_cfg_quick_back"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }
            WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz)
            val surahs = WidgetEngineGateway.allSurahs(context, engine)
            val reciters = WidgetStorage.readCatalog(context)?.reciters.orEmpty()
            var cancelled = false

            composeRule.setContent {
                BayaanWidgetConfigTheme(darkTheme = false) {
                    QuickSurahConfigContent(
                        initialConfig = WidgetConfigJson.decodeQuickSurah(null),
                        surahs = surahs,
                        reciters = reciters,
                        onSave = {},
                        onCancel = { cancelled = true },
                    )
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithText("Quick Surah").assertIsDisplayed()

            // Navigate into sub-step PickReciter
            composeRule.onNodeWithText("Reciter").performClick()
            composeRule.waitForIdle()

            val radioMatcher = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.RadioButton)
            composeRule.onNodeWithText("Default reciter")
                .assertIsDisplayed()
                .assert(radioMatcher)
                .assertIsSelected()

            // Pressing hardware Back inside PickReciter returns to Menu without cancelling!
            composeRule.runOnUiThread {
                composeRule.activity.onBackPressedDispatcher.onBackPressed()
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Quick Surah").assertIsDisplayed()
            assertFalse("Back inside QuickSurah sub-step must return to Menu, not cancel", cancelled)
        }
    }

    @Test
    fun bedtimeConfigBackHandlerReturnsToMenuFromAmbientSubStep() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_cfg_bedtime_back"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }
            WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz)
            val surahs = WidgetEngineGateway.allSurahs(context, engine)
            val reciters = WidgetStorage.readCatalog(context)?.reciters.orEmpty()
            var cancelled = false

            composeRule.setContent {
                BayaanWidgetConfigTheme(darkTheme = true) {
                    BedtimeConfigContent(
                        initialConfig = BedtimeConfig(67, null, 30, "rain"),
                        surahs = surahs,
                        reciters = reciters,
                        onSave = {},
                        onCancel = { cancelled = true },
                    )
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithText("Bedtime").assertIsDisplayed()

            // Navigate into Ambient sub-step
            composeRule.onNodeWithText("Ambient Sounds").performClick()
            composeRule.waitForIdle()

            val radioMatcher = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.RadioButton)
            composeRule.onNodeWithText("Rain")
                .assertIsDisplayed()
                .assert(radioMatcher)
                .assertIsSelected()

            // Hardware Back returns to Bedtime Menu
            composeRule.runOnUiThread {
                composeRule.activity.onBackPressedDispatcher.onBackPressed()
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Bedtime").assertIsDisplayed()
            assertFalse("Back inside Bedtime sub-step must return to Menu, not cancel", cancelled)
        }
    }

    @Test
    fun glanceStoredStateHydratesInputsForAll12AndroidGlanceWidgets() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_glance_stored"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }
            WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz)
            WidgetStorage.writeConfig(context, 777, WidgetConfigJson.encode(TasbeehConfig("91")))

            val stored = GlanceState.stored(context, 777)
            assertNotNull("Expected hydrated snapshot JSON in GlanceState", stored.snapshotJson)
            assertNotNull("Expected hydrated content JSON in GlanceState", stored.contentJson)
            assertNotNull("Expected hydrated catalog JSON in GlanceState", stored.catalogJson)
            assertNotNull("Expected hydrated situational JSON in GlanceState", stored.situationalJson)
            assertEquals(WidgetConfigJson.encode(TasbeehConfig("91")), stored.configJson)

            // Every single one of the 12 canonical Android Glance widgets resolves with a Preferences stateDefinition.
            assertEquals(12, BayaanWidgetSyncManager.ALL_ANDROID_WIDGET_KINDS.size)
            for (kind in BayaanWidgetSyncManager.ALL_ANDROID_WIDGET_KINDS) {
                val widget = BayaanWidgetSyncManager.widgetForKind(kind)
                assertNotNull("Missing GlanceAppWidget for $kind", widget)
                assertNotNull("Widget $kind must declare a GlanceStateDefinition", widget!!.stateDefinition)
            }
        }
    }

    // @ai-start
    @Test
    fun unsavedConfigChoicesSurviveARecreatedActivity() {
        val surahs = listOf(
            WidgetSurahInfo(1, "Al-Fatihah", "", "The Opening", "", "surah-1.jpg"),
            WidgetSurahInfo(67, "Al-Mulk", "", "The Sovereignty", "", "surah-67.jpg"),
        )
        val restoration = StateRestorationTester(composeRule)
        var bedtime by mutableStateOf(false)
        restoration.setContent {
            BayaanWidgetConfigTheme(darkTheme = false) {
                if (bedtime) {
                    BedtimeConfigContent(
                        initialConfig = WidgetConfigJson.DEFAULT_BEDTIME,
                        surahs = surahs,
                        reciters = emptyList(),
                        onSave = {},
                        onCancel = {},
                    )
                } else {
                    QuickSurahConfigContent(
                        initialConfig = QuickSurahConfig(listOf(67, 67, 67, 67), null),
                        surahs = surahs,
                        reciters = emptyList(),
                        onSave = {},
                        onCancel = {},
                    )
                }
            }
        }

        composeRule.onNodeWithText("Surah 1").performClick()
        composeRule.onNodeWithText("1. Al-Fatihah").performClick()
        composeRule.onNodeWithText("Reciter").performClick()
        restoration.emulateSavedInstanceStateRestore()
        composeRule.onNodeWithText("Default reciter").performClick()
        composeRule.onNodeWithText("1. Al-Fatihah").assertIsDisplayed()

        composeRule.runOnUiThread { bedtime = true }
        composeRule.onNodeWithText("67. Al-Mulk").performClick()
        composeRule.onNodeWithText("1. Al-Fatihah").performClick()
        restoration.emulateSavedInstanceStateRestore()
        composeRule.onNodeWithText("1. Al-Fatihah").assertIsDisplayed()
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-land")
    fun configDialogKeepsItsWidthLimitOnATablet() {
        composeRule.setContent {
            BayaanWidgetConfigTheme(darkTheme = false) {
                WidgetConfigDialogSurface(title = "t", onCancel = {}) {
                    Box(Modifier.fillMaxWidth().height(10.dp).testTag("body"))
                }
            }
        }
        val bounds = composeRule.onNodeWithTag("body").getUnclippedBoundsInRoot()
        assertTrue("Dialog is ${bounds.width} wide", bounds.width <= 520.dp)
    }
    // @ai-end

    @Test
    fun allTwelveGlanceWidgetsExecuteProvideGlanceInEmptyAndPopulatedStatesAndResponsiveSizes() {
        val context = ApplicationProvider.getApplicationContext<Context>()

        // Phase 1: Empty / unconfigured state (zero engine, cleared SharedPreferences) — all 12
        // GlanceAppWidget.provideGlance implementations must compose cleanly to valid RemoteViews.
        context.getSharedPreferences(WidgetStorage.PREFS_NAME, Context.MODE_PRIVATE).edit().clear().commit()
        WidgetEngineLocator.setEngineProviderForTesting(null)
        WidgetEngineGateway.clearCaches()

        val emptyResults = LinkedHashMap<FfiWidgetKind, RenderedGlanceTree>()
        for (kind in BayaanWidgetSyncManager.ALL_ANDROID_WIDGET_KINDS) {
            val widget = requireNotNull(BayaanWidgetSyncManager.widgetForKind(kind))
            val defaultSize = when (kind) {
                FfiWidgetKind.RECENTLY_PLAYED, FfiWidgetKind.LIBRARY_SHELF -> WidgetSizes.MEDIUM
                else -> WidgetSizes.MEDIUM_TALL
            }
            val tree = composeAndInspectWidget(context, widget, defaultSize)
            assertTrue(
                "Expected non-empty fallback text in empty state for $kind, got ${tree.texts}",
                tree.texts.isNotEmpty(),
            )
            emptyResults[kind] = tree
        }
        assertTrue(emptyResults[FfiWidgetKind.CONTINUE_LISTENING]!!.texts.any { it.contains("Start listening", ignoreCase = true) })
        assertTrue(emptyResults[FfiWidgetKind.CONTINUE_READING]!!.texts.any { it.contains("Start reading", ignoreCase = true) })
        assertTrue(emptyResults[FfiWidgetKind.PINNED_RECITER]!!.texts.any { it.contains("Choose a reciter", ignoreCase = true) })
        assertTrue(emptyResults[FfiWidgetKind.TASBEEH]!!.texts.any { it.contains("Tasbeeh", ignoreCase = true) })

        // Phase 2: Populated live-JNI Rust snapshot + configured 5 widgets across responsive sizes
        // (SMALL, MEDIUM, MEDIUM_TALL, LARGE, and Adhkar SizeMode.Exact 266x344dp).
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_provide_glance_populated"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }

            val reciter = engine.searchReciters(null, null, null, false).first()
            val rewayatId = reciter.rewayat.firstOrNull()?.id
            listOf(1, 36, 67, 18).forEachIndexed { idx, surahId ->
                engine.recordListeningHistory(
                    entry = FfiListeningHistoryEntry(
                        id = "glance-hist-$surahId",
                        reciterId = reciter.id,
                        rewayatId = rewayatId,
                        surahNumber = surahId.toUShort(),
                        positionMs = 30_000uL,
                        durationMs = 180_000uL,
                        isUserUpload = false,
                        userRecitationId = null,
                        titleOverride = null,
                        artistOverride = null,
                        playCount = 1u,
                        updatedAtMs = 1_796_970_000_000L + idx * 5_000L,
                    ),
                    incrementPlays = true,
                )
            }
            runBlocking { session.repository.setLastReadPage(293) }
            engine.createPlaylist(
                FfiUserPlaylist(
                    id = "pl-glance-friday",
                    name = "Friday Al-Kahf",
                    description = null,
                    color = "#1F9D6B",
                    createdAtMs = 1_796_970_000_000L,
                    updatedAtMs = 1_796_970_000_000L,
                    itemCount = 1u,
                ),
            )
            engine.addPlaylistTrack(
                FfiPlaylistTrack(
                    id = "pt-glance-18",
                    playlistId = "pl-glance-friday",
                    surahNumber = 18u,
                    reciterId = reciter.id,
                    rewayatId = rewayatId,
                    userRecitationId = null,
                    orderIndex = 0u,
                    addedAtMs = 1_796_970_000_100L,
                ),
            )
            WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz)

            // Persist realistic per-instance configs for all 5 configurable widgets.
            val quickId = nextWidgetId.getAndIncrement()
            val pinnedId = nextWidgetId.getAndIncrement()
            val tasbeehId = nextWidgetId.getAndIncrement()
            val shelfId = nextWidgetId.getAndIncrement()
            val bedtimeId = nextWidgetId.getAndIncrement()
            WidgetStorage.writeConfig(context, quickId, WidgetConfigJson.encode(QuickSurahConfig(listOf(18, 36, 67, 56), reciter.id)))
            WidgetStorage.writeConfig(context, pinnedId, WidgetConfigJson.encode(PinnedReciterConfig(reciter.id)))
            WidgetStorage.writeConfig(context, tasbeehId, WidgetConfigJson.encode(TasbeehConfig("91")))
            WidgetStorage.writeConfig(context, shelfId, WidgetConfigJson.encode(LibraryShelfConfig("playlist:pl-glance-friday")))
            WidgetStorage.writeConfig(context, bedtimeId, WidgetConfigJson.encode(BedtimeConfig(67, reciter.id, 30, "rain")))

            val sizeMatrix: Map<FfiWidgetKind, Pair<Int?, List<DpSize>>> = linkedMapOf(
                FfiWidgetKind.CONTINUE_LISTENING to (null to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM, WidgetSizes.LARGE)),
                FfiWidgetKind.CONTINUE_READING to (null to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM_TALL)),
                FfiWidgetKind.QUICK_SURAH to (quickId to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM)),
                FfiWidgetKind.PINNED_RECITER to (pinnedId to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM)),
                FfiWidgetKind.AYAH_OF_THE_DAY to (null to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM_TALL, WidgetSizes.LARGE)),
                FfiWidgetKind.TASBEEH to (tasbeehId to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM_TALL)),
                FfiWidgetKind.RECENTLY_PLAYED to (null to listOf(WidgetSizes.MEDIUM, WidgetSizes.LARGE)),
                FfiWidgetKind.LIBRARY_SHELF to (shelfId to listOf(WidgetSizes.MEDIUM, WidgetSizes.LARGE)),
                FfiWidgetKind.BEDTIME to (bedtimeId to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM_TALL)),
                FfiWidgetKind.RECITER_SPOTLIGHT to (null to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM)),
                FfiWidgetKind.ADHKAR to (null to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM_TALL, DpSize(266.dp, 344.dp))),
                FfiWidgetKind.BAYAAN_NOW to (null to listOf(WidgetSizes.SMALL, WidgetSizes.MEDIUM_TALL)),
            )

            assertEquals(12, sizeMatrix.size)
            val populatedByKind = LinkedHashMap<FfiWidgetKind, List<RenderedGlanceTree>>()
            for ((kind, spec) in sizeMatrix) {
                val widget = requireNotNull(BayaanWidgetSyncManager.widgetForKind(kind))
                val (configuredId, sizes) = spec
                val trees = sizes.map { size ->
                    val wid = configuredId ?: nextWidgetId.getAndIncrement()
                    val tree = composeAndInspectWidget(context, widget, size, appWidgetId = wid)
                    assertTrue(
                        "Expected rendered content (texts or bitmaps) for $kind at $size",
                        tree.texts.isNotEmpty() || tree.imageCount > 0,
                    )
                    tree
                }
                populatedByKind[kind] = trees
            }

            // Assert concrete populated content across widget trees (verifying real Glance composition).
            assertTrue(populatedByKind[FfiWidgetKind.CONTINUE_LISTENING]!![1].texts.any { it.contains("Al-Kahf") })
            assertTrue(populatedByKind[FfiWidgetKind.CONTINUE_READING]!![1].texts.any { it.contains("293") })
            assertTrue(populatedByKind[FfiWidgetKind.QUICK_SURAH]!![1].texts.any { it.startsWith("with ") })
            assertTrue(populatedByKind[FfiWidgetKind.PINNED_RECITER]!![1].texts.any { it.contains(reciter.name) })
            assertTrue(populatedByKind[FfiWidgetKind.AYAH_OF_THE_DAY]!![2].texts.any { it.equals("AYAH OF THE DAY", ignoreCase = true) })
            assertTrue(populatedByKind[FfiWidgetKind.TASBEEH]!![0].texts.any { it.startsWith("of ") })
            assertTrue(populatedByKind[FfiWidgetKind.TASBEEH]!![0].imageCount > 0)
            assertTrue(populatedByKind[FfiWidgetKind.RECENTLY_PLAYED]!![0].texts.any { it.contains("Recently Played") })
            assertTrue(populatedByKind[FfiWidgetKind.LIBRARY_SHELF]!![0].texts.any { it.contains("Friday Al-Kahf") })
            assertTrue(populatedByKind[FfiWidgetKind.BEDTIME]!![1].texts.any { it.equals("BEDTIME", ignoreCase = true) })
            assertTrue(populatedByKind[FfiWidgetKind.BEDTIME]!![1].texts.any { it.contains("Al-Mulk") })
            assertTrue(populatedByKind[FfiWidgetKind.BEDTIME]!![1].texts.any { it.contains("30 min · Rain") })
            assertTrue(populatedByKind[FfiWidgetKind.RECITER_SPOTLIGHT]!![1].texts.any { it == "Today's reciter" })
            val adhkarLarge = populatedByKind[FfiWidgetKind.ADHKAR]!![2]
            assertTrue("Expected Adhkar session title in Exact 266x344dp layout: ${adhkarLarge.texts}", adhkarLarge.texts.any { it.contains("Adhkar") })
            assertTrue("Expected 'X of Y' counter in Exact 266x344dp layout: ${adhkarLarge.texts}", adhkarLarge.texts.any { it.contains(" of ") })
            assertTrue("Expected Arabic dhikr bitmap in Adhkar widget", adhkarLarge.imageCount > 0)
        }
    }

    @Test
    @Config(qualifiers = "ar-rSA-ldrtl-w411dp-h915dp-xxhdpi")
    fun allTwelveGlanceWidgetsExecuteProvideGlanceInArabicRtl() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        context.getSharedPreferences(WidgetStorage.PREFS_NAME, Context.MODE_PRIVATE).edit().clear().commit()

        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_provide_glance_ar_rtl"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            runBlocking {
                session.repository.updatePreferences { it.copy(language = LanguageCode.AR) }
                session.repository.setLastReadPage(293)
            }
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }
            WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz)

            assertEquals(12, BayaanWidgetSyncManager.ALL_ANDROID_WIDGET_KINDS.size)
            for (kind in BayaanWidgetSyncManager.ALL_ANDROID_WIDGET_KINDS) {
                val widget = requireNotNull(BayaanWidgetSyncManager.widgetForKind(kind))
                val size = if (kind == FfiWidgetKind.ADHKAR) DpSize(266.dp, 344.dp) else WidgetSizes.MEDIUM_TALL
                val tree = composeAndInspectWidget(context, widget, size)
                assertTrue(
                    "Expected rendered Arabic RTL views/content for $kind",
                    tree.texts.isNotEmpty() || tree.imageCount > 0,
                )
            }
        }
    }
}
