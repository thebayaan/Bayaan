package com.bayaan.nativeapp.ui.collection

import android.app.Application
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onRoot
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
// @ai-start
import com.bayaan.nativeapp.ui.reciters.LocalReciterSyncImageLoad
// @ai-end
import com.bayaan.nativeapp.ui.reciters.ReciterPortraitAssets
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot suite for
 * Android A7A Collection, rendering real Rust `BayaanEngine` data with genuine bundled `Manrope`,
 * `IBMPlexSansArabic`, `surah_names.ttf`, and Quran reading fonts (`DigitalKhattFont` /
 * `UthmanicHafs1Ver18`), live Rust `bayaan-i18n` EN/AR bundles, and Material 3 light/dark themes:
 *
 * 1. `collection_hub_phone_light.png`
 * 2. `collection_hub_phone_dark.png`
 * 3. `collection_hub_phone_rtl_ar.png`
 * 4. `collection_hub_tablet_light.png` (`TabletCollectionHome` tinted tile grid + Playlists shelf)
 * 5. `collection_playlists_light.png`
 * 6. `collection_playlists_dark.png`
 * 7. `collection_playlists_rtl_ar.png`
 * 8. `collection_downloads_light.png` (Reciter group + single track + active transfer, NO storage bar)
 * 9. `collection_downloads_dark.png`
 * 10. `collection_downloads_rtl_ar.png`
 * 11. `collection_bookmarks_light.png` (Ornate flat bookmark verse cards with real Quran calligraphy)
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class CollectionVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotFilePath(name: String): String =
        "build/outputs/roborazzi/$name"

    private object NoOpWorkScheduler : DownloadWorkScheduler {
        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) = Unit

        override fun cancel(taskId: String) = Unit
    }

    private fun stageReciterImagesIntoContext(context: Context, assetsDir: File) {
        ReciterPortraitAssets.clearCache()
        val src = File(assetsDir, "reciter-images")
        if (!src.isDirectory) return
        val dst = File(context.filesDir, "bayaan_data/reciter-images").apply { mkdirs() }
        src.listFiles()?.forEach { file ->
            if (file.isFile && file.length() > 0L) {
                val target = File(dst, file.name)
                if (!target.isFile || target.length() != file.length()) {
                    file.copyTo(target, overwrite = true)
                }
            }
        }
    }

    private fun withSeededCollectionHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (
            session: StagedRustSession,
            controller: RustCollectionController,
            i18n: BayaanLocalizationController,
            fontProvider: LocaleFontProvider,
        ) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        val root = tempFolder.newFolder(testName)
        val cachesDir = File(root, "cache").apply { mkdirs() }

        StagedRustTestHarness.openHydratedSession(
            tempRoot = root,
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            stageReciterImagesIntoContext(context, session.assetsDir)
            if (language != LanguageCode.EN) {
                runBlocking {
                    session.repository.updatePreferences { it.copy(language = language) }
                }
            }
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            val executor = BayaanDownloadExecutor(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                cachesDir = cachesDir,
                scheduler = NoOpWorkScheduler,
                okHttpClient = OkHttpClient(),
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            )
            var now = 1_700_000_000_000L
            val controller = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                downloadExecutor = executor,
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
                clockMs = { now += 1_000L; now },
            )
            try {
                runBlocking {
                    controller.setArabicLocale(language == LanguageCode.AR)
                    seedRealisticCollectionData(session, controller, language == LanguageCode.AR)
                    controller.refreshAll()
                }
                block(session, controller, i18n, fontProvider)
            } finally {
                controller.close()
                executor.close()
            }
        }
    }

    private suspend fun seedRealisticCollectionData(
        session: StagedRustSession,
        controller: RustCollectionController,
        isArabic: Boolean,
    ) {
        controller.refreshAll()
        val engine = session.nativeEngine.engine
        val eligibleCatalog = controller.uiState.value.catalogReciters
            .filter { r -> r.rewayat.any { it.surahList.size >= 3 && it.serverUrl.isNotBlank() } }
        val catalog = if (isArabic) {
            val arabicNamed = eligibleCatalog.filter { r ->
                val resolved = runCatching { engine.reciterDisplayName(r.id, true) }.getOrNull().orEmpty()
                resolved.any { ch -> ch in '\u0600'..'\u06FF' }
            }
            arabicNamed.ifEmpty { eligibleCatalog }
        } else {
            eligibleCatalog
        }
        val r1 = catalog.getOrNull(0)
        val r2 = catalog.getOrNull(1)
        val rw1 = r1?.rewayat?.firstOrNull { it.surahList.size >= 3 && it.serverUrl.isNotBlank() }
        val rw2 = r2?.rewayat?.firstOrNull { it.surahList.size >= 2 && it.serverUrl.isNotBlank() }

        // Flat bookmarks (Hafs + Warsh)
        controller.addFlatBookmark(1, 1, pageNumber = 1, rewayahId = FfiRewayahId.HAFS)
        controller.addFlatBookmark(2, 255, pageNumber = 42, rewayahId = FfiRewayahId.WARSH)

        // 5-color highlights
        controller.upsertHighlight(1, 2, FfiHighlightColor.YELLOW, pageNumber = 1)
        controller.upsertHighlight(2, 286, FfiHighlightColor.GREEN, pageNumber = 49)
        controller.upsertHighlight(18, 10, FfiHighlightColor.BLUE, pageNumber = 294)

        // Multi-verse reflection note
        controller.addMultiVerseNote(
            surahNumber = 2,
            startAyah = 255,
            endAyah = 257,
            content = if (isArabic) {
                "تأملات في آية الكرسي وعظمة التوحيد"
            } else {
                "Reflections on Ayat al-Kursi and the light of guidance"
            },
        )

        // Playlists + tracks
        val p1 = controller.createPlaylist(
            name = if (isArabic) "تلاوات الفجر" else "Morning Recitations",
            colorHex = "#6366F1",
        )
        val p2 = controller.createPlaylist(
            name = if (isArabic) "سورة الكهف والجمعة" else "Friday Jumu'ah",
            colorHex = "#10B981",
        )
        val p3 = controller.createPlaylist(
            name = if (isArabic) "السكينة قبل النوم" else "Night Tranquility",
            colorHex = "#F59E0B",
        )

        if (r1 != null && rw1 != null) {
            controller.toggleFavoriteReciter(r1.id, rw1.id)
            controller.toggleLovedRecitation(1, r1.id, rw1.id)
            controller.toggleLovedRecitation(36, r1.id, rw1.id)

            if (p1 != null) {
                controller.addTrackToPlaylist(p1.id, 1, r1.id, rw1.id)
                controller.addTrackToPlaylist(p1.id, 36, r1.id, rw1.id)
            }
            if (p2 != null) {
                controller.addTrackToPlaylist(p2.id, 18, r1.id, rw1.id)
            }
            if (p3 != null) {
                controller.addTrackToPlaylist(p3.id, 67, r1.id, rw1.id)
            }

            // Two downloads for r1 -> Rust groups them into a ReciterGroup row.
            val engine = session.nativeEngine.engine
            val s1 = rw1.surahList[0].toInt()
            val s2 = rw1.surahList[1].toInt()
            val rel1 = "downloads/${r1.id}_${rw1.id}_${s1.toString().padStart(3, '0')}.mp3"
            val rel2 = "downloads/${r1.id}_${rw1.id}_${s2.toString().padStart(3, '0')}.mp3"
            File(session.documentsDir, rel1).apply { parentFile?.mkdirs(); writeBytes(ByteArray(3_200_000) { 1 }) }
            File(session.documentsDir, rel2).apply { parentFile?.mkdirs(); writeBytes(ByteArray(4_800_000) { 2 }) }
            engine.upsertDownloadedSurah(
                FfiDownloadedSurah(r1.id, rw1.id, s1.toUShort(), rel1, 3_200_000uL, 1_700_000_010_000L),
            )
            engine.upsertDownloadedSurah(
                FfiDownloadedSurah(r1.id, rw1.id, s2.toUShort(), rel2, 4_800_000uL, 1_700_000_020_000L),
            )
        }

        if (r2 != null && rw2 != null) {
            controller.toggleFavoriteReciter(r2.id, rw2.id)
            val sB = rw2.surahList[0].toInt()
            val relB = "downloads/${r2.id}_${rw2.id}_${sB.toString().padStart(3, '0')}.mp3"
            File(session.documentsDir, relB).apply { parentFile?.mkdirs(); writeBytes(ByteArray(2_100_000) { 3 }) }
            session.nativeEngine.engine.upsertDownloadedSurah(
                FfiDownloadedSurah(r2.id, rw2.id, sB.toUShort(), relB, 2_100_000uL, 1_700_000_030_000L),
            )
        }
    }

    @Composable
    private fun SnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        // @ai-start
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            LocalReciterSyncImageLoad provides true,
        ) {
            // @ai-end
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(
                    readingTheme = themeSpec,
                    language = language,
                    themeCatalog = catalog,
                ) {
                    content()
                }
            }
        }
    }

    private fun sampleActiveTransfer(isArabic: Boolean): ActiveSurahDownloadTask =
        ActiveSurahDownloadTask(
            taskId = "surah:alafasy:hafs:18",
            title = if (isArabic) "الكهف" else "Al-Kahf",
            subtitle = if (isArabic) "مشاري راشد العفاسي" else "Mishary Rashid Alafasy",
            reciterId = "alafasy",
            surahNumber = 18,
            state = DownloadState.DOWNLOADING,
            bytesDone = 4_200_000L,
            bytesTotal = 10_000_000L,
            errorMessage = null,
        )

    // ── 1. Collection Hub — Phone Light ──────────────────────────────────────

    @Test
    fun collectionHubPhoneLight() {
        withSeededCollectionHarness("snap_hub_phone_light", LanguageCode.EN) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Hub,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_hub_phone_light.png"))
        }
    }

    // ── 2. Collection Hub — Phone Dark ───────────────────────────────────────

    @Test
    fun collectionHubPhoneDark() {
        withSeededCollectionHarness("snap_hub_phone_dark", LanguageCode.EN) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Hub,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_hub_phone_dark.png"))
        }
    }

    // ── 3. Collection Hub — Phone Arabic RTL ─────────────────────────────────

    @Test
    fun collectionHubPhoneRtlArabic() {
        withSeededCollectionHarness("snap_hub_phone_rtl", LanguageCode.AR) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.AR) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Hub,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_hub_phone_rtl_ar.png"))
        }
    }

    // ── 4. Collection Hub — Tablet Adaptive Grid & Playlists Shelf ───────────

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun collectionHubTabletLight() {
        withSeededCollectionHarness("snap_hub_tablet_light", LanguageCode.EN) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Hub,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_hub_tablet_light.png"))
        }
    }

    // ── 5. Playlists — Light ─────────────────────────────────────────────────

    @Test
    fun collectionPlaylistsLight() {
        withSeededCollectionHarness("snap_playlists_light", LanguageCode.EN) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Playlists,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_playlists_light.png"))
        }
    }

    // ── 6. Playlists — Dark ──────────────────────────────────────────────────

    @Test
    fun collectionPlaylistsDark() {
        withSeededCollectionHarness("snap_playlists_dark", LanguageCode.EN) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Playlists,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_playlists_dark.png"))
        }
    }

    // ── 7. Playlists — Arabic RTL ────────────────────────────────────────────

    @Test
    fun collectionPlaylistsRtlArabic() {
        withSeededCollectionHarness("snap_playlists_rtl", LanguageCode.AR) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.AR) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Playlists,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_playlists_rtl_ar.png"))
        }
    }

    // ── 8. Downloads — Light (Grouped Reciter + Single Track + Active Transfer, NO Storage Bar) ─

    @Test
    fun collectionDownloadsLight() {
        withSeededCollectionHarness("snap_downloads_light", LanguageCode.EN) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val stateWithActive = controller.uiState.value.copy(
                activeDownloads = listOf(sampleActiveTransfer(isArabic = false)),
            )
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    DownloadsScreen(
                        state = stateWithActive,
                        showBack = true,
                        onBack = {},
                        onPlayAll = {},
                        onShuffleAll = {},
                        onPlayReciterAll = {},
                        onPlaySingleDownload = {},
                        onQueueDownload = {},
                        onOpenReciterDownloads = {},
                        onOpenReciter = {},
                        onPauseTask = {},
                        onResumeTask = {},
                        onCancelTask = {},
                        onDeleteSingleDownload = {},
                        onDeleteReciterDownloads = {},
                        onDeleteAllDownloads = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_downloads_light.png"))
        }
    }

    // ── 9. Downloads — Dark ──────────────────────────────────────────────────

    @Test
    fun collectionDownloadsDark() {
        withSeededCollectionHarness("snap_downloads_dark", LanguageCode.EN) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            val stateWithActive = controller.uiState.value.copy(
                activeDownloads = listOf(sampleActiveTransfer(isArabic = false)),
            )
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    DownloadsScreen(
                        state = stateWithActive,
                        showBack = true,
                        onBack = {},
                        onPlayAll = {},
                        onShuffleAll = {},
                        onPlayReciterAll = {},
                        onPlaySingleDownload = {},
                        onQueueDownload = {},
                        onOpenReciterDownloads = {},
                        onOpenReciter = {},
                        onPauseTask = {},
                        onResumeTask = {},
                        onCancelTask = {},
                        onDeleteSingleDownload = {},
                        onDeleteReciterDownloads = {},
                        onDeleteAllDownloads = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_downloads_dark.png"))
        }
    }

    // ── 10. Downloads — Arabic RTL ───────────────────────────────────────────

    @Test
    fun collectionDownloadsRtlArabic() {
        withSeededCollectionHarness("snap_downloads_rtl", LanguageCode.AR) { session, controller, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val stateWithActive = controller.uiState.value.copy(
                activeDownloads = listOf(sampleActiveTransfer(isArabic = true)),
            )
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.AR) {
                    DownloadsScreen(
                        state = stateWithActive,
                        showBack = true,
                        onBack = {},
                        onPlayAll = {},
                        onShuffleAll = {},
                        onPlayReciterAll = {},
                        onPlaySingleDownload = {},
                        onQueueDownload = {},
                        onOpenReciterDownloads = {},
                        onOpenReciter = {},
                        onPauseTask = {},
                        onResumeTask = {},
                        onCancelTask = {},
                        onDeleteSingleDownload = {},
                        onDeleteReciterDownloads = {},
                        onDeleteAllDownloads = {},
                    )
                }
            }
            composeRule.waitForIdle()
            assertEquals(
                "Downloads screen must never show uninterpolated {{value}}",
                0,
                composeRule.onAllNodesWithText("{{value}}", substring = true).fetchSemanticsNodes().size,
            )
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_downloads_rtl_ar.png"))
        }
    }

    // ── 11. Flat Bookmarks — Light (Real Bundled Quran Calligraphy + SurahNames Glyph) ─

    @Test
    fun collectionBookmarksLight() {
        withSeededCollectionHarness("snap_bookmarks_light", LanguageCode.EN) { session, controller, i18n, fontProvider ->
            val warshBm = controller.uiState.value.bookmarks.firstOrNull { it.rewayahId == FfiRewayahId.WARSH }
            assertTrue(
                "Warsh bookmark preview must end with its verse's number",
                warshBm != null && Regex(".*\u06DD[\u0660-\u0669]+").matches(warshBm.arabicPreview),
            )
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Bookmarks,
                    )
                }
            }
            composeRule.waitForIdle()
            assertFalse(
                "Bookmarks screen must not render Highlights segment pill by default",
                composeRule.onAllNodesWithText("Highlight (", substring = true).fetchSemanticsNodes().isNotEmpty(),
            )
            composeRule.onRoot().captureRoboImage(snapshotFilePath("collection_bookmarks_light.png"))
        }
    }
}
