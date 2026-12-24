package com.bayaan.nativeapp.ui.collection

import android.app.Application
import android.content.Context
import android.content.res.Configuration
import android.net.Uri
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertLeftPositionInRootIsEqualTo
import androidx.compose.ui.test.assertWidthIsEqualTo
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.navigation.LocalCollectionDestinationObserver
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowToast

/**
 * Live-JNI Robolectric Compose UI interaction suite covering A7A Collection flows:
 * - Phone Hub 7 categories (no standalone "Collection" heading) + Add to Collection sheet
 * - Bookmarks click preserving verse anchor + switching saved rewayah (Warsh) in Rust settings
 * - Highlights 5-color swatch filter & All reset
 * - Notes creation via VerseNoteEditorSheet persisted to Rust UserDb
 * - PlaylistDetail Add Track reciter search beyond first 8 reciters + Delete without notFound flash
 * - Downloads active transfer Pause / Resume / Cancel clicks + zero storage bar / zero `{{value}}`
 * - Tablet `TabletCollectionHome` category grid & Playlists shelf tap
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class CollectionUiInteractionRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createComposeRule()

    private class NoopWorkScheduler : DownloadWorkScheduler {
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

    private fun withHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (StagedRustSession, RustCollectionController, BayaanLocalizationController, LocaleFontProvider) -> Unit,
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
                scheduler = NoopWorkScheduler(),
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
                    controller.refreshAll()
                }
                block(session, controller, i18n, fontProvider)
            } finally {
                controller.close()
                executor.close()
            }
        }
    }

    @Composable
    private fun TestShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        theme: ReadingThemeSpec = session.repository.getReadingThemeCatalog().defaultLight,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(readingTheme = theme, language = language, themeCatalog = catalog) {
                    content()
                }
            }
        }
    }

    @Test
    fun phoneHubNavigatesCategoriesWithoutRedundantHeaderAndOpensAddSheet() {
        withHarness("ui_phone_hub") { session, controller, i18n, fontProvider ->
            var uploadsOpened = false
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        onOpenUploads = { uploadsOpened = true },
                        collectionController = controller,
                        initialDestination = CollectionDestination.Hub,
                    )
                }
            }
            composeRule.waitForIdle()

            // Phone Hub must NOT show a standalone "Collection" heading (A7A-V03)
            assertEquals(
                "Phone Hub must not render standalone 'Collection' header",
                0,
                composeRule.onAllNodesWithText("Collection").fetchSemanticsNodes().size,
            )
            composeRule.onNodeWithText("Add to Collection").assertIsDisplayed()
            composeRule.onNodeWithText("Playlists").assertIsDisplayed()
            composeRule.onNodeWithText("Reciters").assertIsDisplayed()
            composeRule.onNodeWithText("Downloads").assertIsDisplayed()
            composeRule.onNodeWithText("Loved").assertIsDisplayed()
            composeRule.onNodeWithText("Bookmarks").assertIsDisplayed()
            composeRule.onNodeWithText("Notes").assertIsDisplayed()
            composeRule.onNodeWithText("Uploads").assertIsDisplayed()

            // Tap Uploads -> invokes onOpenUploads
            composeRule.onNodeWithText("Uploads").performClick()
            composeRule.waitForIdle()
            assertTrue("Tapping Uploads category must invoke onOpenUploads", uploadsOpened)

            // Tap Bookmarks -> pushes Bookmarks detail screen
            composeRule.onNodeWithText("Bookmarks").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("No bookmarks yet").assertIsDisplayed()
        }
    }

    @Test
    fun tappingWarshBookmarkSwitchesRewayahAndPreservesVerseAnchor() {
        withHarness("ui_bookmark_rewayah") { session, controller, i18n, fontProvider ->
            runBlocking {
                controller.addFlatBookmark(2, 255, pageNumber = 42, rewayahId = FfiRewayahId.WARSH)
            }
            val openedVerses = mutableListOf<VerseKey>()
            var pageFallbackCalled = false

            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = { openedVerses.add(it) },
                        onOpenPage = { pageFallbackCalled = true },
                        collectionController = controller,
                        initialDestination = CollectionDestination.Bookmarks,
                    )
                }
            }
            composeRule.waitForIdle()

            // Flat Bookmarks screen has no Highlights segment pill (A7A-V05)
            assertEquals(
                0,
                composeRule.onAllNodesWithText("Highlight (", substring = true).fetchSemanticsNodes().size,
            )
            // Tap the Warsh 2:255 bookmark card
            composeRule.onNodeWithText("2:255").performClick()
            composeRule.waitForIdle()

            assertEquals(listOf(VerseKey(2, 255)), openedVerses)
            assertFalse("Opening a bookmark must use verse anchor, not page-only fallback", pageFallbackCalled)
            assertEquals(
                "Opening a Warsh bookmark must switch persisted Rust rewayah to WARSH",
                FfiRewayahId.WARSH,
                session.nativeEngine.engine.getAppSettings().rewayah,
            )
        }
    }

    @Test
    fun notesScreenCreatesMultiVerseNotePersistedInRustUserDb() {
        withHarness("ui_notes_create") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Notes,
                    )
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Write your note here...").performTextInput("Deep reflection on Al-Fatihah")
            composeRule.onNodeWithText("Save Note").performClick()
            composeRule.waitForIdle()

            assertEquals(1, controller.uiState.value.notes.size)
            assertEquals("Deep reflection on Al-Fatihah", controller.uiState.value.notes.single().content)
            composeRule.onNodeWithText("Deep reflection on Al-Fatihah").assertIsDisplayed()
        }
    }

    @Test
    fun playlistDetailAllowsSearchingAllRecitersBeyondFirstEightAndDeletesCleanly() {
        withHarness("ui_playlist_add_and_delete") { session, controller, i18n, fontProvider ->
            val created = runBlocking { controller.createPlaylist("Focus Recitations", "#6366F1")!! }
            val catalog = controller.uiState.value.catalogReciters
            assertTrue("Catalog must contain > 8 reciters", catalog.size > 8)
            val deepReciter = catalog.last()

            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.PlaylistDetail(created.id),
                    )
                }
            }
            composeRule.waitForIdle()

            // Tap "+ Add Surah" and search for a reciter beyond index 8 (R1-MAJOR-5)
            composeRule.onNodeWithText("Add Surah").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Search reciters...").performTextInput(deepReciter.name)
            composeRule.waitForIdle()

            composeRule.onNode(hasText(deepReciter.name) and !hasSetTextAction()).performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Al-Fatihah").performClick()
            composeRule.waitForIdle()

            val persistedTracks = runBlocking { controller.loadPlaylistTracks(created.id) }
            assertEquals(1, persistedTracks.size)
            assertEquals(deepReciter.id, persistedTracks.single().reciterId)
            assertEquals(1, persistedTracks.single().surahNumber)

            // Delete the playlist via header options -> Confirm Delete and verify zero `notFound` flash
            composeRule.onNodeWithContentDescription("More options for Focus Recitations").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Delete Playlist").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Delete").performClick()
            composeRule.waitForIdle()

            assertEquals(
                "Deleting playlist from PlaylistDetail must not flash notFound state",
                0,
                composeRule.onAllNodesWithText("This playlist no longer exists").fetchSemanticsNodes().size,
            )
            assertTrue(
                "Deleted playlist must be removed from Rust UserDb",
                controller.uiState.value.playlists.none { it.id == created.id },
            )
        }
    }

    @Test
    fun highlightsScreenFiltersByFiveColorSwatchesAndResetsToAll() {
        withHarness("ui_highlights_filter") { session, controller, i18n, fontProvider ->
            runBlocking {
                controller.upsertHighlight(1, 1, FfiHighlightColor.YELLOW, pageNumber = 1)
                controller.upsertHighlight(1, 2, FfiHighlightColor.GREEN, pageNumber = 1)
                controller.upsertHighlight(112, 1, FfiHighlightColor.BLUE, pageNumber = 604)
            }
            val greenSwatchId = controller.uiState.value.highlightPalette
                .first { it.color == FfiHighlightColor.GREEN }.id

            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionScreen(
                        repository = session.repository,
                        onOpenVerse = {},
                        onOpenPage = {},
                        collectionController = controller,
                        initialDestination = CollectionDestination.Highlights,
                    )
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("1:1").assertIsDisplayed()
            composeRule.onNodeWithText("1:2").assertIsDisplayed()
            composeRule.onNodeWithText("112:1").assertIsDisplayed()

            // Tap Green swatch -> only 1:2 remains visible
            composeRule.onNodeWithContentDescription(greenSwatchId).performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("1:2").assertIsDisplayed()
            assertEquals(0, composeRule.onAllNodesWithText("1:1").fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText("112:1").fetchSemanticsNodes().size)

            // Tap All -> all 3 highlights return
            composeRule.onNodeWithText("All").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("1:1").assertIsDisplayed()
            composeRule.onNodeWithText("1:2").assertIsDisplayed()
            composeRule.onNodeWithText("112:1").assertIsDisplayed()
        }
    }

    @Test
    fun activeDownloadTaskCardDispatchesPauseResumeCancelWithoutStorageBar() {
        withHarness("ui_downloads_active_controls") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
            val rw = reciter.rewayat.first()
            val rel = "downloads/${reciter.id}_${rw.id}_001.mp3"
            File(session.documentsDir, rel).apply { parentFile?.mkdirs(); writeBytes(ByteArray(2_048) { 1 }) }
            session.nativeEngine.engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciter.id, rw.id, 1u, rel, 2_048uL, 1_700_000_005_000L),
            )
            runBlocking { controller.refreshAll() }

            val pausedIds = mutableListOf<String>()
            val resumedIds = mutableListOf<String>()
            val cancelledIds = mutableListOf<String>()
            val activeDownloading = ActiveSurahDownloadTask(
                taskId = "surah:alafasy:hafs:18",
                title = "Al-Kahf",
                subtitle = "Mishary Alafasy",
                reciterId = "alafasy",
                surahNumber = 18,
                state = DownloadState.DOWNLOADING,
                bytesDone = 4_000_000L,
                bytesTotal = 10_000_000L,
                errorMessage = null,
            )
            val activePaused = activeDownloading.copy(
                taskId = "surah:alafasy:hafs:36",
                title = "Ya-Sin",
                surahNumber = 36,
                state = DownloadState.PAUSED,
            )

            val downloadsState = controller.uiState.value.copy(
                activeDownloads = listOf(activeDownloading, activePaused),
            )
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    DownloadsScreen(
                        state = downloadsState,
                        showBack = true,
                        onBack = {},
                        onPlayAll = {},
                        onShuffleAll = {},
                        onPlayReciterAll = {},
                        onPlaySingleDownload = {},
                        onQueueDownload = {},
                        onOpenReciterDownloads = {},
                        onOpenReciter = {},
                        onPauseTask = { pausedIds.add(it) },
                        onResumeTask = { resumedIds.add(it) },
                        onCancelTask = { cancelledIds.add(it) },
                        onDeleteSingleDownload = {},
                        onDeleteReciterDownloads = {},
                        onDeleteAllDownloads = {},
                    )
                }
            }
            composeRule.waitForIdle()

            // Verify zero `{{value}}` placeholder, zero storage bar, canonical `•` separator,
            // and paused task uses noun label ("Download Stopped")
            assertEquals(0, composeRule.onAllNodesWithText("{{", substring = true).fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText("Storage", substring = true, ignoreCase = true).fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText("Other Apps", substring = true).fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText(" · ", substring = true).fetchSemanticsNodes().size)
            assertEquals(2, composeRule.onAllNodesWithText("Mishary Alafasy • ", substring = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("Mishary Alafasy • Downloading", substring = true).assertIsDisplayed()
            composeRule.onNodeWithText("Mishary Alafasy • Download Stopped", substring = true).assertIsDisplayed()

            composeRule.onNodeWithContentDescription("Pause").performClick()
            composeRule.onNodeWithContentDescription("Resume").performClick()
            composeRule.onAllNodesWithContentDescription("Cancel").onFirst().performClick()
            composeRule.waitForIdle()

            assertEquals(listOf("surah:alafasy:hafs:18"), pausedIds)
            assertEquals(listOf("surah:alafasy:hafs:36"), resumedIds)
            assertEquals(listOf("surah:alafasy:hafs:18"), cancelledIds)
        }
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xxhdpi")
    fun tabletCollectionHomeDisplaysGridAndPlaylistShelfInteractions() {
        withHarness("ui_tablet_home") { session, controller, i18n, fontProvider ->
            val playlist = runBlocking { controller.createPlaylist("Tablet Playlist", "#10B981")!! }
            var selectedPlaylistId: String? = null
            var selectedCategory: CollectionCategoryId? = null

            val tabletState = controller.uiState.value
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    val strings = com.bayaan.nativeapp.i18n.LocalBayaanStrings.current
                    val categories = buildCollectionCategories(tabletState, strings)
                    TabletCollectionHome(
                        categories = categories,
                        playlists = tabletState.playlists,
                        onAddClick = {},
                        onSelectCategory = { selectedCategory = it },
                        onSeeAllPlaylists = {},
                        onSelectPlaylist = { selectedPlaylistId = it },
                    )
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Collection").assertIsDisplayed()
            composeRule.onNodeWithText("Tablet Playlist").performClick()
            composeRule.onNodeWithText("Bookmarks").performClick()
            composeRule.waitForIdle()

            assertEquals(playlist.id, selectedPlaylistId)
            assertEquals(CollectionCategoryId.BOOKMARKS, selectedCategory)
        }
    }

    // @ai-start
    @Composable
    private fun Screen(
        session: StagedRustSession,
        controller: RustCollectionController,
        initialDestination: CollectionDestination = CollectionDestination.Hub,
        onOpenUploads: () -> Unit = {},
    ) {
        CollectionScreen(
            repository = session.repository,
            onOpenVerse = {},
            onOpenPage = {},
            onOpenUploads = onOpenUploads,
            collectionController = controller,
            engineProvider = { session.nativeEngine.engine },
            documentsDir = session.documentsDir,
            initialDestination = initialDestination,
        )
    }

    private fun countOf(text: String): Int =
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().size

    private fun categoryRow(label: String) = composeRule.onNode(hasText(label) and hasClickAction())

    @Test
    fun openSectionSurvivesStateRestoration() {
        withHarness("ui_restore_section") { session, controller, i18n, fontProvider ->
            val tester = StateRestorationTester(composeRule)
            tester.setContent { TestShell(session, i18n, fontProvider) { Screen(session, controller) } }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Reciters").performClick()
            composeRule.waitForIdle()
            assertTrue(countOf("Favorite Reciters") > 0)

            tester.emulateSavedInstanceStateRestore()
            composeRule.waitForIdle()

            assertTrue("Reciters must still be open", countOf("Favorite Reciters") > 0)
            assertEquals(0, countOf("Add to Collection"))
        }
    }

    @Test
    fun closedDeepLinkedPlaylistIsNotReopenedByStateRestoration() {
        withHarness("ui_restore_hub") { session, controller, i18n, fontProvider ->
            val created = runBlocking { controller.createPlaylist("Deep Linked", "#6366F1")!! }
            val tester = StateRestorationTester(composeRule)
            tester.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.PlaylistDetail(created.id))
                }
            }
            composeRule.waitForIdle()
            assertTrue(countOf("Deep Linked") > 0)
            composeRule.onNodeWithContentDescription("Back").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add to Collection").assertIsDisplayed()

            tester.emulateSavedInstanceStateRestore()
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Add to Collection").assertIsDisplayed()
        }
    }

    /** Leaves and re-enters the screen with a fresh, still loading controller, as the nav host does. */
    @Test
    fun listScrollSurvivesLeavingTheTabAndResetsWhenReopenedFromTheHub() {
        withHarness("ui_scroll_restore") { session, controller, i18n, fontProvider ->
            runBlocking {
                controller.setFavoriteRecitersBatch(controller.uiState.value.catalogReciters.take(30).map { it.id })
            }
            val dispatcher = StandardTestDispatcher()
            val second = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                ioDispatcher = dispatcher,
            )
            var active by mutableStateOf<RustCollectionController?>(controller)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    val holder = rememberSaveableStateHolder()
                    active?.let { current ->
                        holder.SaveableStateProvider("collection") { Screen(session, current) }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Reciters").performClick()
            composeRule.waitForIdle()
            composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(20)
            composeRule.waitForIdle()
            val name = controller.uiState.value.favoriteReciters[20].displayName
            val top = composeRule.onNodeWithText(name).getUnclippedBoundsInRoot().top

            active = null
            composeRule.waitForIdle()
            active = second
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Loading…").assertIsDisplayed()
            settle(dispatcher)

            assertEquals(top, composeRule.onNodeWithText(name).getUnclippedBoundsInRoot().top)

            composeRule.onNodeWithContentDescription("Back").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Reciters").performClick()
            composeRule.waitForIdle()
            assertEquals("A list reopened from the hub starts at the top", 0, countOf(name))
            second.close()
        }
    }

    private fun settle(dispatcher: kotlinx.coroutines.test.TestDispatcher) {
        repeat(5) {
            dispatcher.scheduler.advanceUntilIdle()
            composeRule.waitForIdle()
        }
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xxhdpi")
    fun tabletPlaylistShelfKeepsItsScrollAfterOpeningAPlaylist() {
        withHarness("ui_shelf_scroll") { session, controller, i18n, fontProvider ->
            runBlocking { repeat(15) { controller.createPlaylist("Shelf ${it + 1}", "#6366F1") } }
            val last = controller.uiState.value.playlists.last().name
            composeRule.setContent { TestShell(session, i18n, fontProvider) { Screen(session, controller) } }
            composeRule.waitForIdle()
            composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(14)
            composeRule.onNodeWithText(last).performClick()
            composeRule.waitForIdle()
            assertEquals(0, countOf("See All"))
            composeRule.onNodeWithContentDescription("Back").performClick()
            composeRule.waitForIdle()

            composeRule.onNodeWithText(last).assertIsDisplayed()
        }
    }

    @Test
    fun playlistOpenedWhileLoadingNeverShowsNotFoundOrEmptyText() {
        withHarness("ui_loading_gate") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first()
            val created = runBlocking {
                controller.createPlaylist("Slow Playlist", "#6366F1")!!.also {
                    controller.addTrackToPlaylist(it.id, 1, reciter.id)
                }
            }
            val dispatcher = StandardTestDispatcher()
            val slow = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                ioDispatcher = dispatcher,
            )
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, slow, CollectionDestination.PlaylistDetail(created.id))
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Loading…").assertIsDisplayed()
            assertEquals(0, countOf("This playlist no longer exists"))

            // First the state loads, then the tracks: the empty text must not show in between.
            var sawTracksLoading = false
            repeat(20) {
                dispatcher.scheduler.runCurrent()
                composeRule.waitForIdle()
                assertEquals(0, countOf("This playlist no longer exists"))
                assertEquals(0, countOf("No surahs in this playlist"))
                if (countOf("Slow Playlist") > 0 && countOf("Loading…") > 0) sawTracksLoading = true
            }

            assertTrue("The tracks load after the playlist", sawTracksLoading)
            assertEquals(0, countOf("Loading…"))
            assertTrue(countOf("Slow Playlist") > 0)
            composeRule.onNodeWithText("Add Surah").assertIsDisplayed()
            slow.close()
        }
    }

    @Test
    fun reciterDownloadsShowsItsRowsOnTheFirstFrame() {
        withHarness("ui_reciter_downloads_first_frame") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
            val rel = "downloads/first_frame_001.mp3"
            File(session.documentsDir, rel).apply { parentFile?.mkdirs(); writeBytes(ByteArray(2_048) { 1 }) }
            session.nativeEngine.engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciter.id, reciter.rewayat.first().id, 1u, rel, 2_048uL, 1_700_000_005_000L),
            )
            val dispatcher = StandardTestDispatcher()
            val slow = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                ioDispatcher = dispatcher,
            )
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, slow, CollectionDestination.ReciterDownloads(reciter.id))
                }
            }
            composeRule.waitForIdle()
            // Runs the state refresh only: the reciter query it triggers stays queued.
            dispatcher.scheduler.runCurrent()
            composeRule.waitForIdle()

            assertEquals(0, countOf("No downloads for this reciter"))
            composeRule.onNodeWithText("Al-Fatihah").assertIsDisplayed()
            slow.close()
        }
    }

    @Test
    @Config(qualifiers = "w1280dp-h1280dp-xhdpi")
    fun noteDraftSurvivesRotationIntoTwoPanes() {
        withHarness("ui_rotation_draft") { session, controller, i18n, fontProvider ->
            var landscape by mutableStateOf(false)
            composeRule.setContent {
                val configuration = Configuration(LocalConfiguration.current).apply {
                    screenWidthDp = if (landscape) 1280 else 800
                    screenHeightDp = if (landscape) 800 else 1280
                }
                CompositionLocalProvider(LocalConfiguration provides configuration) {
                    TestShell(session, i18n, fontProvider) {
                        Screen(session, controller, CollectionDestination.Notes)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Write your note here...").performTextInput("draft")
            assertEquals(0, countOf("Playlists"))

            landscape = true
            composeRule.waitForIdle()

            composeRule.onNodeWithText("draft").assertIsDisplayed()
            composeRule.onNodeWithText("Save Note").assertIsDisplayed()
            composeRule.onNodeWithText("Playlists").assertIsDisplayed()
        }
    }

    private class RecordingRegistry : ActivityResultRegistry(), ActivityResultRegistryOwner {
        val launched = mutableListOf<Pair<Int, ActivityResultContract<*, *>>>()
        override val activityResultRegistry: ActivityResultRegistry get() = this

        override fun <I, O> onLaunch(
            requestCode: Int,
            contract: ActivityResultContract<I, O>,
            input: I,
            options: androidx.core.app.ActivityOptionsCompat?,
        ) {
            launched += requestCode to contract
        }
    }

    @Test
    fun uploadRecitationOpensThePickerAndImportsTheFile() {
        withHarness("ui_upload_picker") { session, controller, i18n, fontProvider ->
            val registry = RecordingRegistry()
            var uploadsOpened = false
            composeRule.setContent {
                CompositionLocalProvider(LocalActivityResultRegistryOwner provides registry) {
                    TestShell(session, i18n, fontProvider) {
                        Screen(session, controller, onOpenUploads = { uploadsOpened = true })
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add to Collection").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Upload Recitation").performClick()
            composeRule.waitForIdle()

            assertFalse("Upload Recitation must not open the Uploads screen", uploadsOpened)
            val (requestCode, contract) = registry.launched.single()
            assertTrue(contract is ActivityResultContracts.OpenMultipleDocuments)

            val audio = File(tempFolder.newFolder("picked"), "my recitation.mp3").apply { writeBytes(ByteArray(4_096) { 1 }) }
            composeRule.runOnUiThread { registry.dispatchResult(requestCode, listOf(Uri.fromFile(audio))) }
            composeRule.waitUntil(10_000) { countOf("File Imported") == 1 }
            composeRule.onNodeWithText("my recitation.mp3").assertIsDisplayed()
            assertEquals(1, session.nativeEngine.engine.listUserUploads().size)
            composeRule.onNodeWithText("Done").performClick()
            composeRule.waitForIdle()
            assertEquals(0, countOf("File Imported"))
        }
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xxhdpi")
    fun subScreenColumnIsCappedAndCentredOnTablets() {
        composeRule.setContent { WrapperProbe() }
        composeRule.onNodeWithTag("probe").assertWidthIsEqualTo(720.dp).assertLeftPositionInRootIsEqualTo(280.dp)
    }

    @Test
    fun subScreenColumnFillsPhones() {
        composeRule.setContent { WrapperProbe() }
        composeRule.onNodeWithTag("probe").assertWidthIsEqualTo(411.dp).assertLeftPositionInRootIsEqualTo(0.dp)
    }

    @Composable
    private fun WrapperProbe() {
        CollectionMaxWidthWrapper { Box(Modifier.fillMaxWidth().height(10.dp).testTag("probe")) }
    }

    private fun assertTrackRowInset(testName: String, expected: Dp) {
        withHarness(testName) { session, _, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionTrackRow(
                        surahNumber = 1,
                        title = "Al-Fatihah",
                        reciterName = "Reciter",
                        artworkUrl = null,
                        rewayahLabel = null,
                        isDownloaded = false,
                        optionsTitle = "",
                        optionsSubtitle = "",
                        optionsActions = emptyList(),
                        onClick = {},
                    )
                }
            }
            composeRule.onNode(hasText("Reciter") and hasClickAction()).assertLeftPositionInRootIsEqualTo(expected)
        }
    }

    @Test
    @Config(qualifiers = "w800dp-h1280dp-xhdpi")
    fun trackRowIsInsetFromThePaneEdgeOnTablets() = assertTrackRowInset("ui_row_tablet", 24.dp)

    @Test
    fun trackRowTouchesTheEdgeOnPhones() = assertTrackRowInset("ui_row_phone", 0.dp)

    @Test
    fun failedSavesAreReportedAndTheScreenKeepsWorking() {
        withHarness("ui_failed_save") { session, _, i18n, fontProvider ->
            var failing = false
            val flaky = RustCollectionController(
                engineProvider = { if (failing) error("disk full") else session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                ioDispatcher = Dispatchers.Unconfined,
            )
            composeRule.setContent { TestShell(session, i18n, fontProvider) { Screen(session, flaky) } }
            composeRule.waitForIdle()

            failing = true
            createPlaylistFromHub("Lost")
            assertEquals("Something went wrong", ShadowToast.getTextOfLatestToast())
            composeRule.onNodeWithText("Add to Collection").assertIsDisplayed()

            // The failure must not have cancelled the scope: the next save goes through.
            failing = false
            createPlaylistFromHub("Kept")
            assertEquals(listOf("Kept"), flaky.uiState.value.playlists.map { it.name })
            flaky.close()
        }
    }

    @Test
    fun failedFirstLoadEndsTheLoadingState() {
        withHarness("ui_failed_load") { session, _, i18n, fontProvider ->
            val broken = RustCollectionController(
                engineProvider = { error("engine closed") },
                documentsDir = session.documentsDir,
                ioDispatcher = Dispatchers.Unconfined,
            )
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) { Screen(session, broken, CollectionDestination.Notes) }
            }
            composeRule.waitForIdle()
            assertEquals(0, countOf("Loading…"))
            composeRule.onNodeWithText("No notes yet").assertIsDisplayed()
            broken.close()
        }
    }

    private fun createPlaylistFromHub(name: String) {
        composeRule.onNodeWithText("Add to Collection").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Create New Playlist").performClick()
        composeRule.waitForIdle()
        composeRule.onNode(hasSetTextAction()).performTextInput(name)
        composeRule.waitForIdle()
        composeRule.onNode(hasClickAction() and hasText("Create", substring = true) and !hasText("Playlist", substring = true))
            .performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun playlistCreatedFromAddToCollectionStaysOnTheHub() {
        withHarness("ui_quick_create") { session, controller, i18n, fontProvider ->
            composeRule.setContent { TestShell(session, i18n, fontProvider) { Screen(session, controller) } }
            composeRule.waitForIdle()
            createPlaylistFromHub("Quick")

            assertEquals(listOf("Quick"), controller.uiState.value.playlists.map { it.name })
            composeRule.onNodeWithText("Add to Collection").assertIsDisplayed()
            composeRule.onNodeWithText("1 item").assertIsDisplayed()
        }
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xxhdpi")
    fun openCategoryIsSelectedInTheTabletRail() {
        withHarness("ui_rail_selected") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Bookmarks)
                }
            }
            composeRule.waitForIdle()
            categoryRow("Bookmarks").assertIsSelected()
            categoryRow("Notes").assertIsNotSelected()
        }
    }

    /** The delete closes the playlist first, so it must not be tied to the closed destination. */
    @Test
    fun deletingAnOpenPlaylistFinishesAfterItsScreenHasClosed() {
        withHarness("ui_delete_open_playlist") { session, controller, i18n, fontProvider ->
            val created = runBlocking { controller.createPlaylist("Doomed", "#6366F1")!! }
            val dispatcher = StandardTestDispatcher()
            val slow = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                ioDispatcher = dispatcher,
            )
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, slow, CollectionDestination.PlaylistDetail(created.id))
                }
            }
            composeRule.waitForIdle()
            settle(dispatcher)
            composeRule.onNodeWithContentDescription("More options for Doomed").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Delete Playlist").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Delete").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add to Collection").assertIsDisplayed()
            settle(dispatcher)

            assertEquals(0, session.nativeEngine.engine.listPlaylists().size)
            assertEquals(0, slow.uiState.value.playlists.size)
            slow.close()
        }
    }

    @Test
    fun openDestinationIsReportedToTheNavHost() {
        withHarness("ui_destination_observer") { session, controller, i18n, fontProvider ->
            val seen = mutableListOf<CollectionDestination>()
            val observer: (CollectionDestination) -> Unit = { seen += it }
            composeRule.setContent {
                CompositionLocalProvider(LocalCollectionDestinationObserver provides observer) {
                    TestShell(session, i18n, fontProvider) {
                        Screen(session, controller, CollectionDestination.Notes)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Back").performClick()
            composeRule.waitForIdle()

            assertEquals(listOf(CollectionDestination.Notes, CollectionDestination.Hub), seen)
        }
    }

    @Test
    fun reciterDownloadsStayOpenWhenTheirQueryFails() {
        withHarness("ui_reciter_downloads_failure") { session, _, i18n, fontProvider ->
            var failing = false
            val flaky = RustCollectionController(
                engineProvider = { if (failing) error("engine closed") else session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val reciterId = runBlocking { flaky.refreshAll() }.catalogReciters.first().id
            failing = true
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, flaky, CollectionDestination.ReciterDownloads(reciterId))
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("No downloads for this reciter").assertIsDisplayed()
            flaky.close()
        }
    }
    // @ai-end
}
