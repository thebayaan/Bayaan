package com.bayaan.nativeapp.widget

import android.app.AlarmManager
import android.app.Application
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.Uri
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.test.core.app.ApplicationProvider
import androidx.work.ListenableWorker
import androidx.work.testing.TestListenableWorkerBuilder
import androidx.work.testing.WorkManagerTestInitHelper
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.core.ffi.FfiWidgetAdhkarPeriodKind
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionAction
import com.bayaan.core.ffi.FfiWidgetAdhkarSessionState
import com.bayaan.core.ffi.FfiWidgetAmbientSound
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.core.ffi.FfiWidgetSnapshotOptions
import com.bayaan.core.ffi.studioQcfSurahNameChar
import com.bayaan.nativeapp.analytics.AnalyticsHttpTransport
import com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.data.sync.CatalogSyncService
import com.bayaan.nativeapp.ui.reciters.ReciterPortraitAssets
import com.bayaan.nativeapp.ui.uploads.UserUpload
import com.bayaan.nativeapp.ui.uploads.userRecitationsDir
import com.bayaan.nativeapp.widget.adhkar.AdhkarSessionActions
import com.bayaan.nativeapp.widget.adhkar.adhkarLinkPath
import com.bayaan.nativeapp.widget.adhkar.featuredDhikr
import com.bayaan.nativeapp.widget.bayaannow.BayaanNowTrackEndWorker
import com.bayaan.nativeapp.widget.tasbeeh.TasbeehActions
import expo.modules.bayaanwidgets.adhkar.AdhkarReceiver
import expo.modules.bayaanwidgets.ayahoftheday.AyahOfTheDayReceiver
import expo.modules.bayaanwidgets.bayaannow.BayaanNowReceiver
import expo.modules.bayaanwidgets.bedtime.BedtimeReceiver
import expo.modules.bayaanwidgets.continuelistening.ContinueListeningReceiver
import expo.modules.bayaanwidgets.continuereading.ContinueReadingReceiver
import expo.modules.bayaanwidgets.libraryshelf.LibraryShelfReceiver
import expo.modules.bayaanwidgets.pinnedreciter.PinnedReciterReceiver
import expo.modules.bayaanwidgets.quicksurah.QuickSurahReceiver
import expo.modules.bayaanwidgets.recentlyplayed.RecentlyPlayedReceiver
import expo.modules.bayaanwidgets.spotlight.ReciterSpotlightReceiver
import expo.modules.bayaanwidgets.tasbeeh.TasbeehReceiver
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.xmlpull.v1.XmlPullParser
import java.io.File
import java.io.FileOutputStream
import java.util.TimeZone
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

/**
 * Live host-JNI + Robolectric test suite covering all 12 Android Jetpack Glance AppWidgets,
 * all 5 `APPWIDGET_CONFIGURE` config stores (`config.<appWidgetId>`), real staged-font
 * [ArabicBitmap] / [RingBitmap] / [WidgetGlyphBitmaps] rendering, Rust `buildWidgetSnapshot`
 * & `buildWidgetSnapshotWithOptions`, `drainPendingWidgetTasbeeh` round-trip reconciliation,
 * interactive Adhkar session reduction, [WidgetCommandActivity], [OverrideExpiryWorker],
 * [BayaanNowTrackEndWorker], [MidnightReceiver], [ContextClockReceiver], and strict absence
 * of Khatmah or legacy non-Glance widget classes.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class)
class BayaanWidgetsRustJniRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var context: Context

    // Fixed Friday 2026-12-11 08:30 UTC (morning Adhkar window, weekday = 6 = Friday).
    private val morningFridayMs = 1_796_977_800_000L
    private val utcTz: TimeZone = TimeZone.getTimeZone("UTC")

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        context.getSharedPreferences(WidgetStorage.PREFS_NAME, Context.MODE_PRIVATE).edit().clear().commit()
        WidgetEngineLocator.setEngineProviderForTesting(null)
        WidgetCommandDispatcherRegistry.setDispatcherForTesting(null)
        WidgetEngineGateway.clearCaches()
        ArabicBitmap.clearCache()
        WidgetGlyphBitmaps.clearCache()
        WorkManagerTestInitHelper.initializeTestWorkManager(context)
    }

    @After
    fun tearDown() {
        WidgetEngineLocator.setEngineProviderForTesting(null)
        WidgetCommandDispatcherRegistry.setDispatcherForTesting(null)
        ArtworkStore.setClientForTest(null)
        WidgetEngineGateway.clearCaches()
        ArabicBitmap.clearCache()
        WidgetGlyphBitmaps.clearCache()
    }

    @Test
    fun rustWidgetSnapshotCoversAll12GlanceAnd5ConfigurableWidgets() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_snapshot_all12"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }

            val time = WidgetClock.localTimeContext(morningFridayMs, utcTz)
            assertEquals("2026-12-11", time.localYmd)
            assertEquals(8.toUByte(), time.localHour)
            assertEquals(6.toUByte(), time.localWeekday) // Friday = 6 (1=Sun..7=Sat)

            val coverage = engine.widgetValidateSnapshotCoverage(time)
            assertTrue("Expected complete Rust widget coverage, errors=${coverage.errors}", coverage.isComplete)
            assertTrue(coverage.errors.isEmpty())
            assertEquals(12, coverage.androidGlanceWidgetsCovered.size)
            assertEquals(5, coverage.configurableWidgetsCovered.size)
            assertEquals(
                BayaanWidgetSyncManager.ALL_ANDROID_WIDGET_KINDS.toSet(),
                coverage.androidGlanceWidgetsCovered.toSet(),
            )

            val baseSnapshot = engine.buildWidgetSnapshot(time)
            assertEquals(12, baseSnapshot.coveredAndroidGlanceWidgets.size)
            assertEquals(5, baseSnapshot.configurableWidgets.size)
            assertTrue(baseSnapshot.snapshotJson.isNotBlank())
            assertTrue(baseSnapshot.contentJson.isNotBlank())
            assertTrue(baseSnapshot.catalogJson.isNotBlank())
            assertNotNull(baseSnapshot.bundle)

            val optsSnapshot = engine.buildWidgetSnapshotWithOptions(
                time,
                FfiWidgetSnapshotOptions(
                    cachedSurahArtworkIds = listOf(1u, 18u, 36u, 67u),
                    cachedReciterArtworkIds = emptyList(),
                    configuredPlaySurahControlId = null,
                    adhkarFeatureEnabled = true,
                    bedtimeFeatureEnabled = true,
                    lastReadOpeningTextOverride = null,
                ),
            )
            assertEquals(12, optsSnapshot.coveredAndroidGlanceWidgets.size)
            val refreshed = WidgetEngineGateway.refreshSnapshotFromEngine(
                context = context,
                engine = engine,
                nowMs = morningFridayMs,
                tz = utcTz,
            )
            assertNotNull(refreshed)

            // Verify every Rust-generated document decoded cleanly through WidgetStorage
            val decodedSnap = WidgetStorage.readSnapshot(context)
            val decodedContent = WidgetStorage.readContent(context)
            val decodedCatalog = WidgetStorage.readCatalog(context)
            val decodedSituational = WidgetStorage.readSituational(context)
            assertNotNull(decodedSnap)
            assertNotNull(decodedContent)
            assertNotNull(decodedCatalog)
            assertNotNull(decodedSituational)
            assertNotNull("Ayah of the Day must be populated by Rust", decodedSituational?.ayahOfTheDay)
            assertTrue("Ayah of the Day Arabic text must be non-blank", decodedSituational!!.ayahOfTheDay!!.arabic.isNotBlank())
            assertNotNull("Spotlight Reciter must be populated by Rust", decodedSituational.spotlightReciter)
            assertEquals(FfiWidgetAdhkarPeriodKind.MORNING, decodedSituational.adhkarPeriod)

            // Morning & Evening Adhkar caches populated from Rust
            val morningAdhkar = WidgetEngineGateway.adhkarPeriodData(context, FfiWidgetAdhkarPeriodKind.MORNING, engine)
            val eveningAdhkar = WidgetEngineGateway.adhkarPeriodData(context, FfiWidgetAdhkarPeriodKind.EVENING, engine)
            assertNotNull(morningAdhkar)
            assertNotNull(eveningAdhkar)
            assertTrue("Morning adhkar items should be non-empty", morningAdhkar!!.items.isNotEmpty())
            assertTrue("Evening adhkar items should be non-empty", eveningAdhkar!!.items.isNotEmpty())

            // Every Android FfiWidgetKind resolves to a real GlanceAppWidget; iOS accessories return null.
            for (kind in BayaanWidgetSyncManager.ALL_ANDROID_WIDGET_KINDS) {
                assertNotNull("Missing GlanceAppWidget for $kind", BayaanWidgetSyncManager.widgetForKind(kind))
            }
            assertNull(BayaanWidgetSyncManager.widgetForKind(FfiWidgetKind.LISTENING_ACCESSORY))
            assertNull(BayaanWidgetSyncManager.widgetForKind(FfiWidgetKind.VERSE_OF_THE_DAY_ACCESSORY))
        }
    }

    @Test
    fun allFiveWidgetConfigsRoundTripAndSurviveRustPrefsClassification() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_configs_all5"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }

            // 1. QuickSurahConfig (defaults + custom)
            val defaultQuick = WidgetConfigJson.decodeQuickSurah(null)
            assertEquals(listOf(18, 36, 67, 56), defaultQuick.surahIds)
            assertNull(defaultQuick.reciterId)
            val customQuick = QuickSurahConfig(surahIds = listOf(1, 2, 18, 112), reciterId = "alafasy")
            WidgetStorage.writeConfig(context, 101, WidgetConfigJson.encode(customQuick))
            assertEquals(customQuick, WidgetConfigJson.decodeQuickSurah(WidgetStorage.readConfigJson(context, 101)))

            // 2. PinnedReciterConfig (default + custom + projection)
            assertNull(WidgetConfigJson.decodePinnedReciter(null).reciterId)
            val customPinned = PinnedReciterConfig(reciterId = "alafasy")
            WidgetStorage.writeConfig(context, 102, WidgetConfigJson.encode(customPinned))
            assertEquals(customPinned, WidgetConfigJson.decodePinnedReciter(WidgetStorage.readConfigJson(context, 102)))

            // 3. TasbeehConfig (default "91" + custom)
            assertEquals("91", WidgetConfigJson.decodeTasbeeh(null).dhikrId)
            val customTasbeeh = TasbeehConfig(dhikrId = "92")
            WidgetStorage.writeConfig(context, 103, WidgetConfigJson.encode(customTasbeeh))
            assertEquals(customTasbeeh, WidgetConfigJson.decodeTasbeeh(WidgetStorage.readConfigJson(context, 103)))

            // 4. LibraryShelfConfig (default "downloads" + custom playlist)
            assertEquals("downloads", WidgetConfigJson.decodeLibraryShelf(null).sourceId)
            val customShelf = LibraryShelfConfig(sourceId = "playlist:fav-morning")
            WidgetStorage.writeConfig(context, 104, WidgetConfigJson.encode(customShelf))
            assertEquals(customShelf, WidgetConfigJson.decodeLibraryShelf(WidgetStorage.readConfigJson(context, 104)))

            // 5. BedtimeConfig (defaults 67 / 30 / null + custom with rain)
            val defaultBedtime = WidgetConfigJson.decodeBedtime(null)
            assertEquals(BedtimeConfig(67, null, 30, null), defaultBedtime)
            val customBedtime = BedtimeConfig(surahId = 32, reciterId = "alafasy", minutes = 45, ambient = "rain")
            WidgetStorage.writeConfig(context, 105, WidgetConfigJson.encode(customBedtime))
            assertEquals(customBedtime, WidgetConfigJson.decodeBedtime(WidgetStorage.readConfigJson(context, 105)))

            // Also seed drainable queues so Rust classifyWidgetPrefsKeys separates them cleanly
            WidgetStorage.writePendingTasbeehJson(context, """[{"dhikrId":"91","count":1,"day":"2026-12-11"}]""")
            WidgetStorage.writeAdhkarSessionJson(context, """{"period":"morning","day":"2026-12-11","index":0,"remaining":1,"completed":false}""")
            WidgetStorage.addPendingEvent(context, JSONObject().put("name", "adhkar_session_completed"))

            val classification = WidgetEngineGateway.classifyPrefsKeys(context, engine = engine)
            assertNotNull(classification)
            for (id in 101..105) {
                assertTrue(
                    "Expected config.$id to be preserved by Rust key classifier",
                    "config.$id" in classification!!.preservedConfigKeys,
                )
            }
            assertTrue("pendingTasbeeh" in classification!!.drainableKeys)
            assertTrue("adhkarSession" in classification.drainableKeys)
            assertFalse("pendingEvents" in classification.drainableKeys)

            // Verify deleteConfigs removes only deleted widget IDs
            WidgetStorage.deleteConfigs(context, intArrayOf(102, 104))
            assertNotNull(WidgetStorage.readConfigJson(context, 101))
            assertNull(WidgetStorage.readConfigJson(context, 102))
            assertNotNull(WidgetStorage.readConfigJson(context, 103))
            assertNull(WidgetStorage.readConfigJson(context, 104))
            assertNotNull(WidgetStorage.readConfigJson(context, 105))
        }
    }

    @Test
    fun arabicBitmapAndVectorRenderersProduceNonEmptyPixelsWithStagedFonts() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_arabic_bitmap"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)

            val snap = WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz)
            val ayahArabic = snap?.bundle?.situational?.ayahOfTheDay?.ayah?.arabic
                ?.takeIf { it.isNotBlank() }
                ?: "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ"

            // 1. Quran Ayah via real staged DigitalKhattFont.otf
            assertNotNull(
                "Real DigitalKhattFont typeface must load from staged fonts",
                ArabicBitmap.loadTypeface(context, ArabicBitmap.QURAN_FONT),
            )
            val quranBmp = ArabicBitmap.render(
                context = context,
                text = ayahArabic,
                fontAsset = ArabicBitmap.QURAN_FONT,
                widthPx = 640,
                maxHeightPx = 320,
                maxTextPx = 56f,
                minTextPx = 22f,
                color = Color.WHITE,
                center = true,
                maxLines = 4,
                wholeLines = true,
            )
            assertNotNull("ArabicBitmap must render non-null Quran bitmap", quranBmp)
            assertEquals(Bitmap.Config.ARGB_8888, quranBmp!!.config)
            assertTrue(quranBmp.width == 640 && quranBmp.height in 1..320)
            val quranInkPixels = countVisiblePixels(quranBmp)
            assertTrue("Expected visible Quran calligraphy ink pixels (>200), got $quranInkPixels", quranInkPixels > 200)

            // 2. Dhikr Arabic via real staged ScheherazadeNew-Regular.ttf
            assertNotNull(
                "Real ScheherazadeNew typeface must load from staged fonts",
                ArabicBitmap.loadTypeface(context, ArabicBitmap.DHIKR_FONT),
            )
            val dhikrBmp = ArabicBitmap.render(
                context = context,
                text = "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ",
                fontAsset = ArabicBitmap.DHIKR_FONT,
                widthPx = 480,
                maxHeightPx = 180,
                maxTextPx = 48f,
                minTextPx = 20f,
                color = Color.BLACK,
                center = true,
                maxLines = 3,
            )
            assertNotNull("ArabicBitmap must render non-null Dhikr bitmap", dhikrBmp)
            val dhikrInkPixels = countVisiblePixels(dhikrBmp!!)
            assertTrue("Expected visible Dhikr ink pixels (>150), got $dhikrInkPixels", dhikrInkPixels > 150)

            // 3. Surah QCF Calligraphy glyph via Rust studioQcfSurahNameChar(18u)
            val qcfGlyph = studioQcfSurahNameChar(18u)
            assertNotNull("Rust studioQcfSurahNameChar(18u) should return a glyph", qcfGlyph)
            val surahBmp = ArabicBitmap.render(
                context = context,
                text = qcfGlyph!!,
                fontAsset = ArabicBitmap.SURAH_QCF_FONT,
                widthPx = 360,
                maxHeightPx = 120,
                maxTextPx = 64f,
                minTextPx = 24f,
                color = Color.WHITE,
                center = true,
                maxLines = 1,
            )
            assertNotNull("ArabicBitmap must render non-null Surah QCF bitmap", surahBmp)
            assertTrue("Expected visible QCF calligraphy pixels (>50)", countVisiblePixels(surahBmp!!) > 50)

            // 4. RingBitmap progress arc & 33-bead misbaha
            val arcBmp = RingBitmap.render(120, 8f, 0.65f, 0xFF007D69.toInt(), 0x33000000)
            val beadsBmp = RingBitmap.beads(180, 33, 17, 0xFF007D69.toInt(), 0x26000000)
            assertTrue(countVisiblePixels(arcBmp) > 200)
            assertTrue(countVisiblePixels(beadsBmp) > 200)

            // 5. WidgetGlyphBitmaps programmatic vector & scrim assets
            val glyphBitmaps = listOf(
                WidgetGlyphBitmaps.bayaanMark(context, 24),
                WidgetGlyphBitmaps.play(context, 24, Color.WHITE),
                WidgetGlyphBitmaps.pause(context, 24, Color.WHITE),
                WidgetGlyphBitmaps.prev(context, 24, Color.WHITE),
                WidgetGlyphBitmaps.next(context, 24, Color.WHITE),
                WidgetGlyphBitmaps.reset(context, 24, Color.WHITE),
                WidgetGlyphBitmaps.sun(context, 24, 0xFF7B3F00.toInt()),
                WidgetGlyphBitmaps.moon(context, 24, Color.WHITE),
                WidgetGlyphBitmaps.checkCircle(context, 24, 0xFF007D69.toInt()),
                WidgetGlyphBitmaps.scrim(context),
                WidgetGlyphBitmaps.scrimInk(context),
                WidgetGlyphBitmaps.keyline(context, 48, 12),
            )
            glyphBitmaps.forEach { bmp ->
                assertTrue("Glyph bitmap must contain visible pixels", countVisiblePixels(bmp) > 10)
            }
        }
    }

    @Test
    fun tasbeehIncrementAndResetRoundTripThroughRustDrainPendingWidgetTasbeeh() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_tasbeeh_roundtrip"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }

            val dhikrId = WidgetConfigJson.DEFAULT_DHIKR_ID // "91"
            val todayYmd = WidgetClock.localDayKey(morningFridayMs, utcTz)

            // Initial Rust snapshot should start at 0
            val initialSnap = WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz)
            assertNotNull(initialSnap)
            val initialEntry = WidgetStorage.readSnapshot(context)?.tasbeeh?.get(dhikrId)
            val initialCount = WidgetEngineGateway.tasbeehDisplayCount(
                context = context,
                snapshotEntry = initialEntry,
                pendingJson = WidgetStorage.readPendingTasbeehJson(context),
                dhikrId = dhikrId,
                todayYmd = todayYmd,
                engine = engine,
            )
            assertEquals(0, initialCount)

            // Record 3 optimistic taps via Rust widgetAppendPendingTasbeeh
            repeat(3) {
                WidgetEngineGateway.appendPendingTasbeeh(
                    context = context,
                    dhikrId = dhikrId,
                    todayYmd = todayYmd,
                    reset = false,
                    engine = engine,
                )
            }
            val pendingAfterTaps = WidgetStorage.readPendingTasbeehJson(context)
            assertEquals(
                3,
                WidgetEngineGateway.tasbeehDisplayCount(
                    context = context,
                    snapshotEntry = initialEntry,
                    pendingJson = pendingAfterTaps,
                    dhikrId = dhikrId,
                    todayYmd = todayYmd,
                    engine = engine,
                ),
            )

            // Drain atomically into Rust UserDb via drainPendingWidgetTasbeehDetailed
            val report = BayaanWidgetSyncManager.drainPendingTasbeehIntoEngine(
                context = context,
                engine = engine,
                nowMs = morningFridayMs,
                tz = utcTz,
            )
            assertNotNull(report)
            assertEquals(3u, report!!.appliedIncrements)
            assertEquals(0u, report.resetsApplied)
            assertEquals("[]", WidgetStorage.readPendingTasbeehJson(context))

            // Verify persisted Rust UserDb state now builds snapshot with count = 3
            val postDrainSnap = WidgetStorage.readSnapshot(context)
            assertNotNull(postDrainSnap)
            assertEquals(3, postDrainSnap!!.tasbeeh[dhikrId]?.count)

            // Record a reset tap and drain via drainPendingWidgetTasbeeh
            TasbeehActions.record(context, dhikrId, reset = true, nowMs = morningFridayMs)
            // Note TasbeehActions uses local default tz; reconcile using same default tz to prove end-to-end
            val appliedOnReset = WidgetEngineGateway.drainPendingTasbeeh(
                context = context,
                engine = engine,
                nowMs = morningFridayMs,
                tz = TimeZone.getDefault(),
            )
            assertTrue("Expected drainPendingWidgetTasbeeh to execute cleanly", appliedOnReset >= 0)
            WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, TimeZone.getDefault())
            assertEquals(0, WidgetStorage.readSnapshot(context)?.tasbeeh?.get(dhikrId)?.count ?: 0)
        }
    }

    @Test
    fun adhkarInteractiveSessionReducesViaRustAndEmitsCompletionEvent() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_adhkar_session"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }

            val afterCount = AdhkarSessionActions.apply(
                context = context,
                action = FfiWidgetAdhkarSessionAction.COUNT,
                nowMs = morningFridayMs,
            )
            assertNotNull(afterCount)
            assertEquals(FfiWidgetAdhkarPeriodKind.MORNING, afterCount!!.period)

            val afterNext = AdhkarSessionActions.apply(
                context = context,
                action = FfiWidgetAdhkarSessionAction.NEXT,
                nowMs = morningFridayMs + 1_000L,
            )
            assertNotNull(afterNext)
            assertTrue("NEXT should advance item index", afterNext!!.index >= 1u)

            val afterRestart = AdhkarSessionActions.apply(
                context = context,
                action = FfiWidgetAdhkarSessionAction.RESTART,
                nowMs = morningFridayMs + 2_000L,
            )
            assertNotNull(afterRestart)
            assertEquals(0u, afterRestart!!.index)
            assertFalse(afterRestart.completed)

            // Drive a minimal 2-item morning session to completion via Rust widgetAdhkarSessionReduce
            val step1 = WidgetEngineGateway.reduceAdhkarSession(
                context = context,
                current = null,
                action = FfiWidgetAdhkarSessionAction.COUNT,
                period = FfiWidgetAdhkarPeriodKind.MORNING,
                sessionDay = "2026-12-11",
                itemTargets = listOf(1, 1),
                nowMs = morningFridayMs,
                engine = engine,
            )
            assertNotNull(step1)
            assertEquals(1u, step1!!.state.index)
            assertNull(step1.completion)

            val step2 = WidgetEngineGateway.reduceAdhkarSession(
                context = context,
                current = step1.state,
                action = FfiWidgetAdhkarSessionAction.COUNT,
                period = FfiWidgetAdhkarPeriodKind.MORNING,
                sessionDay = "2026-12-11",
                itemTargets = listOf(1, 1),
                nowMs = morningFridayMs + 5_000L,
                engine = engine,
            )
            assertNotNull(step2)
            assertTrue(step2!!.state.completed)
            assertNotNull("Final tap must emit Rust completion payload", step2.completion)

            val completion = step2.completion!!
            WidgetStorage.addPendingEvent(
                context,
                JSONObject()
                    .put("name", "adhkar_session_completed")
                    .put(
                        "props",
                        JSONObject()
                            .put("category", completion.category)
                            .put("duration_ms", completion.durationMs)
                            .put("dhikr_count", completion.dhikrCount.toInt()),
                    )
                    .put("completedAtMs", completion.completedAtMs),
            )
            val drainedEvents = BayaanWidgetSyncManager.drainPendingEvents(context, engine)
            assertEquals(1, drainedEvents.size)
            assertEquals("adhkar_session_completed", drainedEvents[0].name)
            assertTrue(BayaanWidgetSyncManager.drainPendingEvents(context, engine).isEmpty())
        }
    }

    @Test
    fun widgetCommandActivityRustCommandsOverrideExpiryAndWorkers() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_commands_workers"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }

            // 1. Verify Rust parses all 7 widget command types accurately
            val c1 = WidgetEngineGateway.parseWidgetCommand(context, """{"type":"setPlayback","playing":true}""", engine)
            val c2 = WidgetEngineGateway.parseWidgetCommand(context, """{"type":"playTrack","surahId":18,"reciterId":"alafasy","ayah":10}""", engine)
            val c3 = WidgetEngineGateway.parseWidgetCommand(context, """{"type":"playReciter","reciterId":"alafasy"}""", engine)
            val c4 = WidgetEngineGateway.parseWidgetCommand(context, """{"type":"playPlaylist","playlistId":"downloads","itemId":"item-1"}""", engine)
            val c5 = WidgetEngineGateway.parseWidgetCommand(context, """{"type":"startBedtime","surahId":67,"sleepMinutes":30,"ambient":"rain"}""", engine)
            val c6 = WidgetEngineGateway.parseWidgetCommand(context, """{"type":"playAdhkar","superId":"morning-adhkar","dhikrId":"1"}""", engine)
            val c7 = WidgetEngineGateway.parseWidgetCommand(context, """{"type":"setAdhkarPlayback","playing":false}""", engine)

            assertEquals(FfiWidgetCommand.SetPlayback(true), c1)
            assertTrue(c2 is FfiWidgetCommand.PlayTrack && c2.surahId == 18.toUShort() && c2.ayah == 10.toUShort())
            assertEquals(FfiWidgetCommand.PlayReciter("alafasy"), c3)
            assertEquals(FfiWidgetCommand.PlayPlaylist("downloads", "item-1"), c4)
            assertTrue(
                c5 is FfiWidgetCommand.StartBedtime &&
                    c5.surahId == 67.toUShort() &&
                    c5.sleepMinutes == 30u &&
                    c5.ambient == FfiWidgetAmbientSound.RAIN,
            )
            assertEquals(FfiWidgetCommand.PlayAdhkar("morning-adhkar", "1"), c6)
            assertEquals(FfiWidgetCommand.SetAdhkarPlayback(false), c7)

            // 2. Verify Rust planWidgetCommandDrain drops stale (>60s) commands and preserves fresh ones
            val now = 2_000_000L
            val queueJson = JSONArray()
                .put(JSONObject().put("command", JSONObject().put("type", "setPlayback").put("playing", true)).put("enqueuedAt", now - 90_000L))
                .put(JSONObject().put("command", JSONObject().put("type", "playTrack").put("surahId", 36)).put("enqueuedAt", now - 5_000L))
                .toString()
            val plan = WidgetEngineGateway.planCommandDrain(context, queueJson, nowMs = now, engine = engine)
            assertNotNull(plan)
            assertEquals(1u, plan!!.staleDropped)
            assertEquals(1, plan.commands.size)
            assertTrue(plan.commands[0] is FfiWidgetCommand.PlayTrack)

            // 3. Verify 60s PlaybackOverrideState effective math & track-end cutoff
            val track = WidgetTrack(18, "Al-Kahf", "alafasy", "Mishary", null, null, false)
            val np = WidgetNowPlaying(track, isPlaying = false, positionSec = 10.0, durationSec = 100.0, rate = 1.0)
            val freshOverride = PlaybackOverride(isPlaying = true, at = 10_000L)
            val effFresh = PlaybackOverrideState.effective(np, generatedAt = 5_000L, override = freshOverride, nowMs = 20_000L)
            assertTrue(effFresh.isPlaying)
            assertEquals(80.0, effFresh.remainingWallSec, 0.01)
            val effExpired = PlaybackOverrideState.effective(np, generatedAt = 5_000L, override = freshOverride, nowMs = 80_000L)
            assertFalse(effExpired.isPlaying)

            // 4. Launch WidgetCommandActivity under Robolectric with injected dispatcher
            val captured = AtomicReference<FfiWidgetCommand?>(null)
            WidgetCommandDispatcherRegistry.setDispatcherForTesting { _, cmd, _ ->
                captured.set(cmd)
                true
            }
            val cmdIntent = WidgetCommandActivity.intent(
                context,
                JSONObject().put("type", "setPlayback").put("playing", true),
            )
            val controller = Robolectric.buildActivity(WidgetCommandActivity::class.java, cmdIntent).create()
            val deadlineMs = System.currentTimeMillis() + 5_000L
            while (!controller.get().isFinishing && System.currentTimeMillis() < deadlineMs) {
                Shadows.shadowOf(android.os.Looper.getMainLooper()).idle()
                Thread.sleep(15L)
            }
            Shadows.shadowOf(android.os.Looper.getMainLooper()).idle()
            assertEquals(FfiWidgetCommand.SetPlayback(true), captured.get())
            assertNotNull(
                "SetPlayback must write optimistic PlaybackOverride",
                PlaybackOverrideState.decodeOverride(WidgetStorage.readPlaybackOverrideJson(context)),
            )
            assertTrue("WidgetCommandActivity should finish after dispatching", controller.get().isFinishing)

            // 5. Execute OverrideExpiryWorker & BayaanNowTrackEndWorker
            val overrideWorker = TestListenableWorkerBuilder<OverrideExpiryWorker>(context).build()
            assertEquals(ListenableWorker.Result.success(), overrideWorker.doWork())

            val trackEndWorker = TestListenableWorkerBuilder<BayaanNowTrackEndWorker>(context).build()
            assertEquals(ListenableWorker.Result.success(), trackEndWorker.doWork())
        }
    }

    @Test
    fun midnightAndContextClockReceiversSchedulePermissionFreeAlarmsAndHijriClock() {
        val nextMidnight = WidgetClock.nextLocalMidnightMs(morningFridayMs, utcTz)
        assertTrue(nextMidnight > morningFridayMs)
        assertEquals("2026-12-12", WidgetClock.localDayKey(nextMidnight, utcTz))
        assertEquals(0, WidgetClock.localHour(nextMidnight, utcTz))

        val nextBoundary = WidgetClock.nextContextBoundaryMs(morningFridayMs, utcTz)
        assertEquals(11, WidgetClock.localHour(nextBoundary, utcTz)) // 08:30 -> next boundary 11:00

        val hijri = WidgetClock.hijriDate(morningFridayMs, utcTz)
        assertTrue("Expected realistic Umm al-Qura Hijri year >= 1445, got ${hijri.year}", hijri.year >= 1445)
        assertTrue("Hijri month must be 1..12", hijri.month in 1..12)
        assertTrue("Hijri day must be 1..30", hijri.day in 1..30)

        val alarmManager = context.getSystemService(AlarmManager::class.java)
        assertNotNull(alarmManager)
        val shadowAlarm = Shadows.shadowOf(alarmManager)

        // R2-MAJOR-3: ContextClockReceiver.schedule & MidnightReceiver.schedule MUST NEVER
        // invoke synchronous BayaanEngine/SQLite snapshot builds on the Main thread.
        WidgetEngineLocator.setEngineProviderForTesting {
            throw AssertionError("Clock alarm scheduling must never touch BayaanEngine / SQLite on the Main thread")
        }
        try {
            MidnightReceiver.schedule(context, morningFridayMs, utcTz)
            ContextClockReceiver.schedule(context, morningFridayMs, utcTz)
            BayaanWidgetSyncManager.scheduleClocksIfNeeded(context, morningFridayMs, utcTz)
        } finally {
            WidgetEngineLocator.setEngineProviderForTesting(null)
        }
        assertTrue(
            "Expected both Midnight and ContextClock inexact RTC alarms scheduled",
            shadowAlarm.scheduledAlarms.size >= 2,
        )
        assertTrue(shadowAlarm.scheduledAlarms.all { it.type == AlarmManager.RTC })

        // Verify WidgetClock.nextContextBoundaryMs matches Rust nextBoundaryMinutes across all 24 hours.
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_clock_24h_parity"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val midnightStartMs = 1_796_947_200_000L // 2026-12-11 00:00:00 UTC
            for (hour in 0..23) {
                val sampleMs = midnightStartMs + hour * 3_600_000L + 15 * 60_000L
                val rustNextMin = engine.buildWidgetSnapshot(WidgetClock.localTimeContext(sampleMs, utcTz))
                    .bundle?.situational?.bayaanNow?.nextBoundaryMinutes?.toInt()
                assertNotNull("Expected Rust nextBoundaryMinutes for hour $hour", rustNextMin)
                val pureBoundaryMs = WidgetClock.nextContextBoundaryMs(sampleMs, utcTz)
                val rustBoundaryMs = WidgetClock.nextContextBoundaryMs(sampleMs, utcTz, rustNextMin)
                assertEquals(
                    "Pure CONTEXT_BOUNDARY_HOURS must match Rust nextBoundaryMinutes at hour $hour",
                    rustBoundaryMs,
                    pureBoundaryMs,
                )
            }
        }
    }

    @Test
    fun allTwelveWidgetsReceiversAndXmlMetadataHaveZeroKhatmahAndZeroLegacyRemnants() {
        // 1. All 12 Glance receivers & 5 config activities present
        val expectedReceivers = listOf(
            ContinueListeningReceiver::class.java,
            ContinueReadingReceiver::class.java,
            QuickSurahReceiver::class.java,
            PinnedReciterReceiver::class.java,
            AyahOfTheDayReceiver::class.java,
            TasbeehReceiver::class.java,
            RecentlyPlayedReceiver::class.java,
            LibraryShelfReceiver::class.java,
            BedtimeReceiver::class.java,
            ReciterSpotlightReceiver::class.java,
            AdhkarReceiver::class.java,
            BayaanNowReceiver::class.java,
        )
        assertEquals(12, BayaanWidgetSyncManager.ALL_WIDGET_RECEIVERS.size)
        assertEquals(expectedReceivers.toSet(), BayaanWidgetSyncManager.ALL_WIDGET_RECEIVERS.toSet())
        assertEquals(5, BayaanWidgetSyncManager.ALL_CONFIG_ACTIVITIES.size)

        for (receiverClass in expectedReceivers) {
            val receiver = receiverClass.getDeclaredConstructor().newInstance() as GlanceAppWidgetReceiver
            assertNotNull("Receiver ${receiverClass.simpleName} must supply a GlanceAppWidget", receiver.glanceAppWidget)
        }

        // 2. All 12 res/xml/widget_*_info.xml metadata resources parse cleanly with exact parity attributes
        val configurableByXml = mapOf(
            "widget_quick_surah_info" to "com.bayaan.nativeapp.widget.quicksurah.QuickSurahConfigActivity",
            "widget_pinned_reciter_info" to "com.bayaan.nativeapp.widget.pinnedreciter.PinnedReciterConfigActivity",
            "widget_tasbeeh_info" to "com.bayaan.nativeapp.widget.tasbeeh.TasbeehConfigActivity",
            "widget_library_shelf_info" to "com.bayaan.nativeapp.widget.libraryshelf.LibraryShelfConfigActivity",
            "widget_bedtime_info" to "com.bayaan.nativeapp.widget.bedtime.BedtimeConfigActivity",
        )
        val allXmlNames = listOf(
            "widget_continue_listening_info",
            "widget_continue_reading_info",
            "widget_quick_surah_info",
            "widget_pinned_reciter_info",
            "widget_ayah_of_the_day_info",
            "widget_tasbeeh_info",
            "widget_recently_played_info",
            "widget_library_shelf_info",
            "widget_bedtime_info",
            "widget_reciter_spotlight_info",
            "widget_adhkar_info",
            "widget_bayaan_now_info",
        )
        val androidNs = "http://schemas.android.com/apk/res/android"
        var configuredCount = 0
        for (xmlName in allXmlNames) {
            val resId = context.resources.getIdentifier(xmlName, "xml", context.packageName)
            assertTrue("Expected res/xml/$xmlName.xml resource to exist", resId != 0)
            val parser = context.resources.getXml(resId)
            var foundRoot = false
            while (parser.eventType != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType == XmlPullParser.START_TAG && parser.name == "appwidget-provider") {
                    foundRoot = true
                    assertEquals(
                        "updatePeriodMillis must be 0 for $xmlName",
                        0,
                        parser.getAttributeIntValue(androidNs, "updatePeriodMillis", -1),
                    )
                    val configure = parser.getAttributeValue(androidNs, "configure")
                    val expectedConfigure = configurableByXml[xmlName]
                    assertEquals("Unexpected configure attribute for $xmlName", expectedConfigure, configure)
                    if (expectedConfigure != null) configuredCount++
                }
                parser.next()
            }
            assertTrue("Missing <appwidget-provider> root in $xmlName", foundRoot)
            parser.close()
        }
        assertEquals(5, configuredCount)

        // 3. Zero deleted legacy XMLs & zero Khatmah or legacy non-Glance widget classes
        for (forbiddenXml in listOf("widget_daily_verse_info", "widget_quick_adhkar_info", "widget_khatmah_info")) {
            val resId = context.resources.getIdentifier(forbiddenXml, "xml", context.packageName)
            assertEquals("Legacy/forbidden XML $forbiddenXml must not exist", 0, resId)
        }
        val forbiddenClasses = listOf(
            "com.bayaan.nativeapp.widget.AyahCatalog",
            "com.bayaan.nativeapp.widget.DailyVerseWidgetProvider",
            "com.bayaan.nativeapp.widget.DayMath",
            "com.bayaan.nativeapp.widget.WidgetLogic",
            "com.bayaan.nativeapp.widget.BayaanWidgetProvider",
            "com.bayaan.nativeapp.widget.KhatmahContinueReadingWidgetProvider",
            "com.bayaan.nativeapp.widget.QuickAdhkarWidgetProvider",
            "com.bayaan.nativeapp.widget.WidgetStateStore",
            "com.bayaan.nativeapp.widget.WidgetUpdateReceiver",
            "com.bayaan.nativeapp.widget.WidgetUpdateScheduler",
        )
        for (fqcn in forbiddenClasses) {
            try {
                Class.forName(fqcn)
                fail("Legacy/forbidden widget class must be deleted: $fqcn")
            } catch (_: ClassNotFoundException) {
                // Expected
            }
        }
    }

    // @ai-start
    @Test
    fun widgetProvidersKeepTheClassNamesPlacedWidgetsWereSavedWith() {
        val shippedNames = setOf(
            "expo.modules.bayaanwidgets.continuelistening.ContinueListeningReceiver",
            "expo.modules.bayaanwidgets.continuereading.ContinueReadingReceiver",
            "expo.modules.bayaanwidgets.quicksurah.QuickSurahReceiver",
            "expo.modules.bayaanwidgets.pinnedreciter.PinnedReciterReceiver",
            "expo.modules.bayaanwidgets.ayahoftheday.AyahOfTheDayReceiver",
            "expo.modules.bayaanwidgets.tasbeeh.TasbeehReceiver",
            "expo.modules.bayaanwidgets.recentlyplayed.RecentlyPlayedReceiver",
            "expo.modules.bayaanwidgets.libraryshelf.LibraryShelfReceiver",
            "expo.modules.bayaanwidgets.bedtime.BedtimeReceiver",
            "expo.modules.bayaanwidgets.spotlight.ReciterSpotlightReceiver",
            "expo.modules.bayaanwidgets.adhkar.AdhkarReceiver",
            "expo.modules.bayaanwidgets.bayaannow.BayaanNowReceiver",
        )
        assertEquals(shippedNames, BayaanWidgetSyncManager.ALL_WIDGET_RECEIVERS.map { it.name }.toSet())
        // Alarms look their widgets up by the same components.
        val clockReceivers = MidnightReceiver.PROVIDERS + ContextClockReceiver.TARGETS.map { it.receiver }
        assertTrue(shippedNames.containsAll(clockReceivers.map { it.name }))

        val registered = context.packageManager.queryBroadcastReceivers(
            Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).setPackage(context.packageName),
            0,
        )
        assertEquals(shippedNames, registered.map { it.activityInfo.name }.toSet())
    }

    @Test
    fun snapshotTracksGetTheirSurahCardWithoutAnotherWidgetAskingForIt() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_snapshot_artwork"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            WidgetStorage.artworkDir(context).listFiles()?.forEach { it.delete() }
            WidgetStorage.clearArtworkRequests(context)
            val track = JSONObject()
                .put("surahId", 2)
                .put("surahName", "Al-Baqarah")
                .put("reciterId", "reciter-a")
                .put("reciterName", "Reciter A")
                .put("isUserUpload", false)
            val upload = JSONObject(track.toString()).put("surahId", 5).put("isUserUpload", true)
            WidgetStorage.writeSnapshot(
                context,
                JSONObject()
                    .put("version", WidgetWireModels.SCHEMA_VERSION)
                    .put("generatedAt", 1_000L)
                    .put("theme", "system")
                    .put(
                        "nowPlaying",
                        JSONObject()
                            .put("track", track)
                            .put("isPlaying", true)
                            .put("positionSec", 0.0)
                            .put("durationSec", 100.0)
                            .put("rate", 1.0),
                    )
                    .put("upNext", JSONArray())
                    .put("recent", JSONArray().put(upload))
                    .put("defaultReciter", JSONObject.NULL)
                    .put("reciterRecents", JSONObject())
                    .put("lastRead", JSONObject.NULL)
                    .put("tasbeeh", JSONObject())
                    .toString(),
            )

            BayaanWidgetSyncManager.requestSnapshotArtwork(context, session.nativeEngine.engine)

            val requests = JSONObject(WidgetStorage.readArtworkRequestsJson(context))
            val surahIds = requests.getJSONArray("surahIds").let { ids -> (0 until ids.length()).map { ids.getInt(it) } }
            assertEquals(listOf(1, 2, 18, 36, 56, 67), surahIds)
            assertEquals("reciter-a", requests.getJSONArray("reciterIds").getString(0))
        }
    }
    // @ai-end

    @Test
    fun dhikrTextSanitizerStripsEditorialNotesAndLiveCatalogHasCleanArabic() {
        assertEquals(
            "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ",
            WidgetDhikrText.tasbeehDisplayText("(سُبْحَانَ اللَّهِ وَبِحَمْدِهِ) [مئة مرة]."),
        )
        assertEquals(
            "أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ",
            WidgetDhikrText.tasbeehDisplayText("«أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ» (ثَلاثَ مَرَّاتٍ)"),
        )
        assertEquals(
            "Glory is to Allah and praise is to Him.",
            WidgetDhikrText.tasbeehTranslation("  Glory is to Allah and praise is to Him. (100 times)  "),
        )
        assertNull(WidgetDhikrText.tasbeehTranslation("   "))

        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_dhikr_clean"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz)
            val catalog = WidgetStorage.readCatalog(context)
            assertNotNull(catalog)
            assertTrue("Expected populated Tasbeeh catalog", catalog!!.adhkar.isNotEmpty())
            catalog.adhkar.forEach { dhikr ->
                assertFalse("Tasbeeh dhikr must not contain '(' or ')': ${dhikr.arabic}", dhikr.arabic.contains('(') || dhikr.arabic.contains(')'))
                assertFalse("Tasbeeh dhikr must not contain '[' or ']': ${dhikr.arabic}", dhikr.arabic.contains('[') || dhikr.arabic.contains(']'))
                assertTrue("Tasbeeh dhikr must remain non-blank", dhikr.arabic.isNotBlank())
            }
        }
    }

    // @ai-start
    @Test
    fun adhkarCardsHaveTheirTextAndTheSmallWidgetRotatesTheFeaturedOnes() {
        assertEquals(
            "قُلْ هُوَ اللَّهُ أَحَدٌ قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ",
            WidgetDhikrText.sessionDhikrText("(قُلْ هُوَ اللَّهُ أَحَدٌ) (قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ)."),
        )
        assertEquals("ا ب", WidgetDhikrText.cleanDhikrArabic("(ا) (ب)"))

        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_adhkar_cards"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            for (period in FfiWidgetAdhkarPeriodKind.entries) {
                val data = WidgetEngineGateway.adhkarPeriodData(context, period, engine)!!
                for (item in data.items) {
                    assertTrue("Dhikr ${item.id} has no text", item.mediumText.isNotBlank() && item.largeText.isNotBlank())
                }
                assertFalse("Dhikr 84 fits the large card", data.items.first { it.id == "84" }.largeCut)
                assertTrue(data.featuredIds.isNotEmpty())
                assertEquals(data, WidgetEngineGateway.storedAdhkarPeriodData(context, period))

                // 23:30 and 00:30 in Riyadh are the same day in UTC.
                val riyadh = TimeZone.getTimeZone("Asia/Riyadh")
                val lateEveningMs = WidgetClock.nextLocalMidnightMs(morningFridayMs, riyadh) - 30L * 60_000L
                val picks = (0L..data.featuredIds.size).map {
                    featuredDhikr(data, lateEveningMs + it * 86_400_000L, riyadh).id
                }
                assertEquals(data.featuredIds.toSet(), picks.toSet())
                assertEquals(picks[1], featuredDhikr(data, lateEveningMs + 60L * 60_000L, riyadh).id)
            }
        }
    }

    @Test
    fun simultaneousTasbeehTapsAreAllCounted() {
        val taps = List(4) {
            Thread {
                repeat(50) { WidgetEngineGateway.appendPendingTasbeeh(context, "91", "2026-12-11", reset = false, engine = null) }
            }
        }
        taps.forEach { it.start() }
        taps.forEach { it.join() }
        assertEquals(
            200,
            WidgetEngineGateway.tasbeehDisplayCount(
                context = context,
                snapshotEntry = null,
                pendingJson = WidgetStorage.readPendingTasbeehJson(context),
                dhikrId = "91",
                todayYmd = "2026-12-11",
                engine = null,
            ),
        )
    }

    @Test
    fun tapsOfAFailedDrainAreKeptTogetherWithNewerOnes() {
        val day = "2026-12-11"
        fun tap() = WidgetEngineGateway.appendPendingTasbeeh(context, "91", day, reset = false, engine = null)
        fun count() = WidgetEngineGateway.tasbeehDisplayCount(
            context = context,
            snapshotEntry = null,
            pendingJson = WidgetStorage.readPendingTasbeehJson(context),
            dhikrId = "91",
            todayYmd = day,
            engine = null,
        )
        repeat(3) { tap() }
        val failed = WidgetStorage.takePendingTasbeeh(context)!!
        tap()
        WidgetStorage.restorePendingTasbeeh(context, failed)
        assertEquals(4, count())

        val failedAgain = WidgetStorage.takePendingTasbeeh(context)!!
        WidgetStorage.restorePendingTasbeeh(context, failedAgain)
        assertEquals(4, count())
    }

    @Test
    fun glanceSessionsRebuildOnlyStaleDataAndNotOnTheirOwnThread() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_stale_refresh"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val rebuildThread = AtomicReference<Thread?>(null)
            WidgetEngineLocator.setEngineProviderForTesting {
                rebuildThread.set(Thread.currentThread())
                engine
            }

            WidgetEngineGateway.refreshSnapshotIfStale(context, morningFridayMs)
            assertNotNull(WidgetStorage.readSnapshot(context))
            assertNotNull(rebuildThread.get())
            assertFalse(rebuildThread.get() === Thread.currentThread())

            rebuildThread.set(null)
            WidgetEngineGateway.refreshSnapshotIfStale(context, morningFridayMs + 5_000L)
            assertNull("A snapshot written by the sync is used as it is", rebuildThread.get())

            WidgetEngineGateway.refreshSnapshotIfStale(context, morningFridayMs + 600_000L)
            assertNotNull(rebuildThread.get())
        }
    }

    @Test
    fun adhkarSessionsFinishedInTheOldAppAreTakenOnce() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_migrated_events"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val key = "widgets.drained_pending_events"
            engine.setPreference(
                key,
                """[{"name":"adhkar_session_completed","props":{"category":"morning-adhkar"},"completedAtMs":5}]""",
                1L,
            )
            assertEquals(
                listOf("adhkar_session_completed"),
                BayaanWidgetSyncManager.takeMigratedEvents(context, engine).map { it.name },
            )
            assertTrue(BayaanWidgetSyncManager.takeMigratedEvents(context, engine).isEmpty())
            assertEquals("[]", engine.getPreference(key))
        }
    }

    @Test
    fun overlappingSyncsTakeAMigratedEventOnce() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_migrated_events_race"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            repeat(20) {
                engine.setPreference(
                    "widgets.drained_pending_events",
                    """[{"name":"adhkar_session_completed","props":{},"completedAtMs":5}]""",
                    1L,
                )
                val taken = AtomicInteger()
                val start = CountDownLatch(1)
                val syncs = List(4) {
                    Thread {
                        start.await()
                        taken.addAndGet(BayaanWidgetSyncManager.takeMigratedEvents(context, engine).size)
                    }
                }
                syncs.forEach { it.start() }
                start.countDown()
                syncs.forEach { it.join() }
                assertEquals(1, taken.get())
            }
        }
    }

    @Test
    fun finishedAdhkarSessionsWaitUntilTheConsentIsKnown() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_events_consent"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val sent = CopyOnWriteArrayList<String>()
            val event = """{"name":"adhkar_session_completed","props":{"category":"%s"},"completedAtMs":5}"""
            WidgetStorage.addPendingEvent(context, JSONObject(event.format("queued-one")))
            engine.setPreference("widgets.drained_pending_events", "[${event.format("migrated-one")}]", 1L)

            BayaanAnalyticsCoordinator(
                engineProvider = { engine },
                buildAnalyticsEnabled = true,
                environment = "production",
                postHogApiKey = "phc_test",
                transport = AnalyticsHttpTransport { _, _, _, body ->
                    sent += String(body, Charsets.UTF_8)
                    200
                },
                ioDispatcher = Dispatchers.Unconfined,
                enablePeriodicPostHogFlush = false,
            ).use { analytics ->
                BayaanWidgetSyncManager.reportPendingEvents(context, analytics, engine)
                assertTrue("[]" != engine.getPreference("widgets.drained_pending_events"))

                analytics.onConsentChanged(true)
                BayaanWidgetSyncManager.reportPendingEvents(context, analytics, engine)
                analytics.flush()
            }
            val body = sent.joinToString()
            assertTrue(body, "queued-one" in body && "migrated-one" in body)
            assertEquals("[]", engine.getPreference("widgets.drained_pending_events"))
            assertEquals("[]", WidgetStorage.takePendingEvents(context))
        }
    }

    @Test
    fun adhkarWidgetOpensTheListAtTheDhikrOnItsCard() {
        fun item(id: String) = WidgetSessionDhikrItem(
            id = id,
            arabic = "",
            translation = null,
            repeatCount = 1,
            audioFile = null,
            mediumText = "",
            mediumCut = false,
            largeText = "",
            largeCut = false,
        )
        val data = WidgetAdhkarPeriodView(
            period = FfiWidgetAdhkarPeriodKind.MORNING,
            superId = "morning-adhkar",
            title = "",
            arabicTitle = "",
            items = listOf(item("75"), item("76"), item("77")),
            featuredIds = emptyList(),
        )
        fun link(index: Int, completed: Boolean = false) = adhkarLinkPath(
            data,
            FfiWidgetAdhkarSessionState(
                period = FfiWidgetAdhkarPeriodKind.MORNING,
                day = "2026-12-11",
                index = index.toUInt(),
                remaining = 1u,
                completed = completed,
                startedAtMs = 1L,
            ),
        )
        assertEquals("adhkar/morning-adhkar", link(0))
        assertEquals("adhkar/morning-adhkar?dhikr=76", link(1))
        assertEquals("adhkar/morning-adhkar", link(2, completed = true))
        assertEquals("adhkar/morning-adhkar", link(3))
    }

    @Test
    fun pinnedReciterOfTheOldAppStaysUntilTheLiveCatalogueIsDownloaded() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_carried_reciters"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val config = PinnedReciterConfig(reciterId = "api-only")
            WidgetStorage.writeConfig(context, 102, WidgetConfigJson.encode(config))
            val oldCatalog = """{"version":1,"reciters":[
                {"id":"api-only","name":"New Reciter","artworkFile":"reciter-api-only.jpg"},
                {"id":"not-chosen","name":"Other Reciter","artworkFile":"reciter-not-chosen.jpg"}
            ],"adhkar":[]}"""
            WidgetStorage.writeCatalog(context, oldCatalog)

            fun refreshedState(): PinnedReciterViewState {
                assertNotNull(WidgetEngineGateway.refreshSnapshotFromEngine(context, engine, morningFridayMs, utcTz))
                return WidgetWireModels.projectPinnedReciter(
                    config = config,
                    catalog = WidgetStorage.readCatalog(context),
                    snapshot = WidgetStorage.readSnapshot(context),
                )
            }

            repeat(2) {
                val state = refreshedState()
                assertEquals("New Reciter", (state as? PinnedReciterViewState.Ready)?.name)
            }
            val reciterIds = WidgetStorage.readCatalog(context)!!.reciters.map { it.id }
            assertEquals(1, reciterIds.count { it == "api-only" })
            assertFalse("not-chosen" in reciterIds)
            assertTrue(reciterIds.size > 1)

            val liveCatalogue = CatalogSyncService.cacheFile(context)
            liveCatalogue.writeText("[]")
            try {
                assertEquals(PinnedReciterViewState.Unavailable, refreshedState())
            } finally {
                liveCatalogue.delete()
            }

            // The killswitch deletes the live catalogue: what this app wrote from it is not kept.
            WidgetStorage.writeCatalog(context, oldCatalog)
            assertEquals(PinnedReciterViewState.Unavailable, refreshedState())
        }
    }
    // @ai-end

    @Test
    fun artworkStoreEnforcesHttpsAndPathSafetyAndSyncManagerDrainsArtworkRequests() {
        val sampleFile = File(tempFolder.newFolder("artwork_src"), "sample.png")
        val srcBmp = Bitmap.createBitmap(400, 400, Bitmap.Config.ARGB_8888).apply {
            eraseColor(Color.rgb(29, 100, 97))
        }
        FileOutputStream(sampleFile).use { out ->
            srcBmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        }
        val sampleFileUri = android.net.Uri.fromFile(sampleFile).toString()

        // 1. Cleartext HTTP, SSL downgrade redirects, & unsupported schemes strictly rejected (`R2-MINOR-2`)
        assertFalse(
            "ArtworkStore must disable followSslRedirects to prevent HTTPS->HTTP downgrade",
            ArtworkStore.resolveClient(context).followSslRedirects,
        )
        assertFalse(ArtworkStore.cache(context, "http://cdn.thebayaan.com/assets/car/surah/18.png", "surah-18.jpg"))
        assertFalse(ArtworkStore.cache(context, "ftp://cdn.thebayaan.com/18.png", "surah-18.jpg"))
        assertFalse(ArtworkStore.cache(context, "javascript:alert(1)", "surah-18.jpg"))

        val pngBytes = sampleFile.readBytes()
        ArtworkStore.setClientForTest(
            OkHttpClient.Builder()
                .addInterceptor {
                    Response.Builder()
                        .request(Request.Builder().url("http://insecure.example.com/downgraded.png").build())
                        .protocol(Protocol.HTTP_1_1)
                        .code(200)
                        .message("OK")
                        .body(pngBytes.toResponseBody(null))
                        .build()
                }
                .build(),
        )
        try {
            assertFalse(
                "ArtworkStore must reject any response whose final request URL downgraded to http://",
                ArtworkStore.cache(context, "https://cdn.thebayaan.com/18.png", "downgraded.jpg"),
            )
            assertFalse(File(WidgetStorage.artworkDir(context), "downgraded.jpg").exists())
        } finally {
            ArtworkStore.setClientForTest(null)
        }

        // 2. Directory traversal & invalid filenames strictly rejected
        listOf("", "   ", "../evil.jpg", "sub/file.jpg", "sub\\file.jpg", "bad\u0000name.jpg").forEach { badName ->
            assertFalse("Must reject unsafe filename '$badName'", ArtworkStore.cache(context, sampleFileUri, badName))
        }

        // 3. Valid file:// caches cleanly as 300x300 JPEG inside artworkDir and drainArtworkRequests prunes satisfied IDs
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_artwork_drain"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            WidgetEngineLocator.setEngineProviderForTesting { engine }
            BayaanWidgetSyncManager.clearArtworkBackoffForTest()
            WidgetStorage.artworkDir(context).listFiles()?.forEach { it.delete() }
            WidgetStorage.clearArtworkRequests(context)

            val reciterId = engine.searchReciters(null, null, null, false).first().id
            WidgetStorage.recordArtworkRequests(
                context = context,
                surahIds = listOf(18),
                reciterIds = listOf(reciterId),
            )
            assertTrue(WidgetStorage.readArtworkRequestsJson(context).contains("18"))

            val newlyCached = BayaanWidgetSyncManager.drainArtworkRequests(
                context = context,
                engine = engine,
                surahUrlProvider = { sampleFileUri },
                reciterUrlProvider = { sampleFileUri },
            )
            assertEquals("Expected both surah-18 and reciter artwork to be cached", 2, newlyCached)

            val (cachedSurahs, cachedReciters) = WidgetStorage.scanCachedArtwork(context)
            assertTrue("Expected surah 18 cached on disk", 18.toUShort() in cachedSurahs)
            assertTrue("Expected reciter cached on disk", reciterId in cachedReciters)
            assertEquals("Satisfied artwork requests must be pruned", "{}", WidgetStorage.readArtworkRequestsJson(context))

            // Verify domain -> widget kind mapping for runtime observer
            assertEquals(
                BayaanWidgetSyncManager.ALL_ANDROID_WIDGET_KINDS,
                BayaanWidgetSyncManager.mapDomainsToWidgetKinds(listOf(FfiUserDataDomain.SETTINGS)),
            )
            assertTrue(
                FfiWidgetKind.LIBRARY_SHELF in BayaanWidgetSyncManager.mapDomainsToWidgetKinds(
                    listOf(FfiUserDataDomain.UPLOADS, FfiUserDataDomain.PLAYLISTS),
                ),
            )
            assertTrue(
                FfiWidgetKind.TASBEEH in BayaanWidgetSyncManager.mapDomainsToWidgetKinds(
                    listOf(FfiUserDataDomain.ADHKAR),
                ),
            )
        }
    }

    // @ai-start
    @Test
    fun reciterWithoutACatalogueImageGetsTheBundledPortrait() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_bundled_portrait"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            BayaanWidgetSyncManager.clearArtworkBackoffForTest()
            WidgetStorage.artworkDir(context).listFiles()?.forEach { it.delete() }
            WidgetStorage.clearArtworkRequests(context)

            val reciter = engine.searchReciters(null, null, null, false).first { it.imageUrl.isNullOrBlank() }
            val portraits = File(context.filesDir, "bayaan_data/reciter-images").apply { mkdirs() }
            val key = ReciterPortraitAssets.normalizeReciterImageKey(reciter.name)
            FileOutputStream(File(portraits, "$key.png")).use { out ->
                Bitmap.createBitmap(40, 60, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, out)
            }
            ReciterPortraitAssets.clearCache()
            try {
                WidgetStorage.recordArtworkRequests(context, surahIds = emptyList(), reciterIds = listOf(reciter.id))

                assertEquals(1, BayaanWidgetSyncManager.drainArtworkRequests(context, engine))

                val cached = File(WidgetStorage.artworkDir(context), engine.widgetReciterArtworkFilename(reciter.id))
                val bitmap = requireNotNull(BitmapFactory.decodeFile(cached.absolutePath))
                assertEquals(300, bitmap.width)
                assertEquals(300, bitmap.height)
                assertEquals("{}", WidgetStorage.readArtworkRequestsJson(context))
            } finally {
                ReciterPortraitAssets.clearCache()
            }
        }
    }
    // @ai-end

    @Test
    fun widgetCommandActivityResolvesUploadedTracksInLovedAndCustomPlaylists() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("widget_cmd_uploads"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            // R2-MAJOR-4: Seed canonical relative basename (including spaces) under
            // `<filesDir>/user-recitations/` matching production UploadImporter persistence.
            val canonicalDir = userRecitationsDir(context.applicationContext.filesDir).apply { mkdirs() }
            val canonicalFilename = "my al mulk recording.mp3"
            val audioFile = File(canonicalDir, canonicalFilename).apply {
                writeBytes(ByteArray(512) { 0x44 })
            }
            val uploadId = "up-widget-67"
            try {
                engine.upsertUserUpload(
                    FfiUserUpload(
                        id = uploadId,
                        localPath = canonicalFilename,
                        originalFilename = canonicalFilename,
                        title = "My Al-Mulk Recording",
                        reciterId = null,
                        customReciterId = null,
                        surahNumber = 67u,
                        startVerse = null,
                        endVerse = null,
                        durationMs = 120_000uL,
                        uploadType = null,
                        category = null,
                        rewayah = "Hafs",
                        style = null,
                        recordingType = null,
                        isPersonal = true,
                        createdAtMs = 1_700_000_001L,
                        updatedAtMs = 1_700_000_001L,
                    ),
                )
                // Love the upload and also place it inside a custom playlist
                engine.toggleFavoriteSurah(67u, null, null, uploadId, 1_700_000_002L)
                engine.createPlaylist(
                    FfiUserPlaylist(
                        id = "pl-uploads",
                        name = "My Recordings",
                        description = null,
                        color = "#1F9D6B",
                        createdAtMs = 1_700_000_003L,
                        updatedAtMs = 1_700_000_003L,
                        itemCount = 1u,
                    ),
                )
                engine.addPlaylistTrack(
                    FfiPlaylistTrack(
                        id = "pt-up-1",
                        playlistId = "pl-uploads",
                        surahNumber = 67u,
                        reciterId = "upload",
                        rewayatId = null,
                        userRecitationId = uploadId,
                        orderIndex = 0u,
                        addedAtMs = 1_700_000_004L,
                    ),
                )

                val expectedUri = Uri.fromFile(audioFile).toString()
                val (lovedTracks, _) = NativeBayaanWidgetCommandDispatcher.resolvePlaylistTracks(
                    context = context,
                    playlistId = "loved",
                    itemId = null,
                    repository = null,
                    engine = engine,
                )
                assertEquals(1, lovedTracks.size)
                assertEquals(UserUpload.trackIdFor(uploadId), lovedTracks.first().id)
                assertEquals(audioFile.absolutePath, lovedTracks.first().localPath)
                assertEquals(expectedUri, lovedTracks.first().url)
                assertTrue(
                    "Resolved loved upload AudioTrack.url must point to the actual file on disk",
                    File(requireNotNull(Uri.parse(lovedTracks.first().url).path)).isFile,
                )
                assertEquals("My Al-Mulk Recording", lovedTracks.first().title)
                // @ai-start
                assertEquals(engine.translate("content:uploads.unknownReciter"), lovedTracks.first().artist)

                engine.upsertCustomReciter(
                    FfiCustomReciter(id = "custom-1", name = "Grandfather", imageUri = null, createdAtMs = 1L),
                )
                val stored = engine.listUserUploads().single { it.id == uploadId }
                engine.upsertUserUpload(
                    stored.copy(customReciterId = "custom-1", uploadType = FfiUserUploadType.SURAH),
                )
                val (tagged, _) = NativeBayaanWidgetCommandDispatcher.resolvePlaylistTracks(
                    context = context,
                    playlistId = "loved",
                    itemId = null,
                    repository = null,
                    engine = engine,
                )
                assertEquals("Grandfather", tagged.single().artist)
                assertEquals(engine.surah(67u)?.name, tagged.single().title)
                // @ai-end

                val (playlistTracks, startIdx) = NativeBayaanWidgetCommandDispatcher.resolvePlaylistTracks(
                    context = context,
                    playlistId = "pl-uploads",
                    itemId = "pt-up-1",
                    repository = null,
                    engine = engine,
                )
                assertEquals(1, playlistTracks.size)
                assertEquals(0, startIdx)
                assertEquals(UserUpload.trackIdFor(uploadId), playlistTracks.first().id)
                assertEquals(audioFile.absolutePath, playlistTracks.first().localPath)
                assertEquals(expectedUri, playlistTracks.first().url)
                assertTrue(
                    "Resolved playlist upload AudioTrack.url must point to the actual file on disk",
                    File(requireNotNull(Uri.parse(playlistTracks.first().url).path)).isFile,
                )
            } finally {
                audioFile.delete()
            }
        }
    }

    private fun countVisiblePixels(bitmap: Bitmap): Int {
        val pixels = IntArray(bitmap.width * bitmap.height)
        bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
        var visible = 0
        for (px in pixels) {
            if (Color.alpha(px) > 16) visible++
        }
        return visible
    }
}
