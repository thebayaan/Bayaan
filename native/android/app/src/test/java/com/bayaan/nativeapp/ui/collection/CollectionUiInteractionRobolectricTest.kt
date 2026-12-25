package com.bayaan.nativeapp.ui.collection

import android.app.Application
// @ai-start
import android.graphics.Bitmap
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.reciters.LocalPlaylistPickerDispatcher
import com.bayaan.nativeapp.ui.reciters.ReciterPortraitAssets
// @ai-end
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.onAllNodesWithTag
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.uploads.UserUpload
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.robolectric.Shadows
import org.robolectric.shadows.ShadowNetworkCapabilities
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertLeftPositionInRootIsEqualTo
import androidx.compose.ui.test.assertWidthIsEqualTo
import androidx.compose.ui.test.click
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.appSettingsPatch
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
import com.bayaan.nativeapp.ui.navigation.LocalCollectionSinglePane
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
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            // Compose tests resume background work on its own thread.
            LocalPlaylistPickerDispatcher provides Dispatchers.Unconfined,
        ) {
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
            // @ai-start
            // Tap the Warsh bookmark card: Hafs 2:255 is Warsh 2:253-254, and is labelled so.
            assertEquals(0, countOf("2:255"))
            composeRule.onNodeWithText("2:253\u2013254").performClick()
            // @ai-end
            composeRule.waitForIdle()

            assertEquals(listOf(VerseKey(2, 255)), openedVerses)
            assertFalse("Opening a bookmark must use verse anchor, not page-only fallback", pageFallbackCalled)
            assertEquals(
                "Opening a Warsh bookmark must switch persisted Rust rewayah to WARSH",
                FfiRewayahId.WARSH,
                session.nativeEngine.engine.getAppSettings().rewayah,
            )
            // @ai-start
            assertTrue(ShadowToast.getTextOfLatestToast().contains("Opening in"))
            // @ai-end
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
            composeRule.onNodeWithText("1. Al-Fatihah").assertIsDisplayed()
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

    @Test
    fun savedVerseOfTheActiveRewayahOpensWithoutAToast() {
        withHarness("ui_bookmark_same_rewayah") { session, controller, i18n, fontProvider ->
            runBlocking { controller.addFlatBookmark(2, 255) }
            ShadowToast.reset()
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Bookmarks)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("2:255").performClick()
            composeRule.waitForIdle()
            assertEquals(0, ShadowToast.shownToastCount())
        }
    }

    @Test
    fun savedVerseWithoutANumberInItsRewayahShowsItsHafsReference() {
        withHarness("ui_hafs_reference") { session, controller, i18n, fontProvider ->
            runBlocking {
                controller.addFlatBookmark(1, 1, rewayahId = FfiRewayahId.WARSH)
                controller.addFlatBookmark(1, 7, rewayahId = FfiRewayahId.WARSH)
            }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Bookmarks)
                }
            }
            composeRule.waitForIdle()
            assertEquals(1, countOf("Hafs 1:1"))
            assertEquals(1, countOf("1:6–7"))
        }
    }

    @Composable
    private fun NotesOnly(state: CollectionUiState, onUpdateNote: suspend (String, String) -> Boolean = { _, _ -> true }) {
        NotesScreen(
            state = state,
            showBack = true,
            onBack = {},
            onOpenVerse = {},
            onCreateNote = { _, _, _, _ -> true },
            onUpdateNote = onUpdateNote,
            onDeleteNote = {},
        )
    }

    @Test
    fun openedNoteShowsItsVerseAndFocusesTheField() {
        withHarness("ui_note_verse") { session, controller, i18n, fontProvider ->
            runBlocking { controller.addMultiVerseNote(1, 1, 1, "mercy") }
            val note = controller.uiState.value.notes.single()
            val state = controller.uiState.value
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) { NotesOnly(state) }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("mercy").performClick()
            composeRule.waitForIdle()

            assertEquals("On the card and in the editor", 2, countOf(note.arabicPreview))
            composeRule.onNode(hasSetTextAction()).assertIsFocused()
        }
    }

    @Test
    @Config(qualifiers = "w360dp-h380dp-xhdpi")
    fun saveButtonStaysVisibleInASmallWindow() {
        withHarness("ui_note_small") { session, controller, i18n, fontProvider ->
            val state = controller.uiState.value
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) { NotesOnly(state) }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Write your note here...")
                .performTextInput((1..8).joinToString("\n") { "line $it" })
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Save Note").assertIsDisplayed().assertHeightIsAtLeast(40.dp)
        }
    }

    private fun assertEditorAfterUpdate(testName: String, saved: Boolean) {
        withHarness(testName) { session, controller, i18n, fontProvider ->
            runBlocking { controller.addMultiVerseNote(1, 1, 1, "old") }
            ShadowToast.reset()
            val state = controller.uiState.value
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    NotesOnly(state, onUpdateNote = { _, _ -> saved })
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("old").performClick()
            composeRule.waitForIdle()
            composeRule.onNode(hasSetTextAction()).performTextReplacement("new text")
            composeRule.onNodeWithText("Update Note").performClick()
            composeRule.waitForIdle()
            assertEquals(if (saved) 0 else 1, countOf("new text"))
            assertEquals(if (saved) null else "Something went wrong", ShadowToast.getTextOfLatestToast())
        }
    }

    @Test
    fun editorStaysOpenWhenTheNoteIsNotSaved() = assertEditorAfterUpdate("ui_note_unsaved", saved = false)

    @Test
    fun editorClosesWhenTheNoteIsSaved() = assertEditorAfterUpdate("ui_note_saved", saved = true)

    @Test
    fun warshNoteEditorOffersWarshVerses() {
        withHarness("ui_note_warsh") { session, controller, i18n, fontProvider ->
            session.nativeEngine.engine.updateAppSettings(appSettingsPatch(rewayah = FfiRewayahId.WARSH))
            runBlocking { controller.refreshAll() }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Notes)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodesWithText("· Warsh", substring = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("Write your note here...").performTextInput("x")
            composeRule.onNodeWithText("Save Note").performClick()
            composeRule.waitForIdle()

            val note = controller.uiState.value.notes.single()
            assertEquals(FfiRewayahId.WARSH, note.rewayahId)
            assertEquals("1:2", note.verseKey)
            assertEquals(1, countOf("1:1"))
        }
    }

    @Test
    fun emptyBookmarksShowTheTitleOnceAndNoCount() {
        withHarness("ui_empty_bookmarks") { session, _, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    BookmarksScreen(
                        state = CollectionUiState(isLoading = false),
                        showBack = true,
                        onBack = {},
                        onOpenVerse = {},
                        onOpenPage = {},
                        onRemoveBookmark = {},
                        onChangeHighlightColor = { _, _ -> },
                        onRemoveHighlight = {},
                    )
                }
            }
            composeRule.waitForIdle()
            assertEquals(1, countOf("Bookmarks"))
            assertEquals(0, countOf("0 bookmarks"))
            composeRule.onNodeWithText("No bookmarks yet").assertIsDisplayed()
        }
    }

    @Test
    fun emptyNotesShowTheTitleOnceAndKeepAddNote() {
        withHarness("ui_empty_notes") { session, _, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) { NotesOnly(CollectionUiState(isLoading = false)) }
            }
            composeRule.waitForIdle()
            assertEquals(1, countOf("Notes"))
            assertEquals(0, countOf("0 notes"))
            composeRule.onNodeWithText("No notes yet").assertIsDisplayed()
            composeRule.onNodeWithText("Add Note").assertIsDisplayed()
            val barBottom = composeRule.onNodeWithText("Notes").getUnclippedBoundsInRoot().bottom
            assertTrue(composeRule.onNodeWithText("Add Note").getUnclippedBoundsInRoot().top > barBottom)
        }
    }

    @Test
    @Config(qualifiers = "w800dp-h1280dp-xhdpi")
    fun tabletSheetClosesOnATapOutsideTheCardOnly() {
        withHarness("ui_tablet_sheet_outside") { session, _, i18n, fontProvider ->
            var dismissed = 0
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionAdaptiveSheet(onDismiss = { dismissed++ }, title = "Card") {}
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Card").performTouchInput { click() }
            composeRule.waitForIdle()
            assertEquals(0, dismissed)
            composeRule.onAllNodes(isRoot()).onLast().performTouchInput { click(Offset(5f, height - 5f)) }
            composeRule.waitForIdle()
            assertEquals(1, dismissed)
        }
    }
    // @ai-end

    // @ai-start
    private class RecordingPlayerBridge(
        private val delegate: InMemoryPlayerBridge = InMemoryPlayerBridge(),
    ) : PlayerBridge by delegate {
        val commands = mutableListOf<AudioCommand>()

        override fun dispatch(command: AudioCommand) {
            commands += command
        }

        val queues: List<Pair<List<Int?>, Int>>
            get() = commands.filterIsInstance<AudioCommand.LoadQueue>()
                .map { load -> load.tracks.map { it.surah } to load.startIndex }
    }

    /** Newest first: a row of a reciter who left the catalogue above surahs 18 and 36. */
    private fun playlistWithAGoneReciter(controller: RustCollectionController): String = runBlocking {
        val reciter = controller.uiState.value.catalogReciters.first { r ->
            r.rewayat.any { 18u.toUShort() in it.surahList && 36u.toUShort() in it.surahList }
        }
        val playlist = controller.createPlaylist("Mixed", "#6366F1")!!
        controller.addTrackToPlaylist(playlist.id, 36, reciter.id, null)
        controller.addTrackToPlaylist(playlist.id, 18, reciter.id, null)
        controller.addTrackToPlaylist(playlist.id, 1, "gone-reciter", null)
        playlist.id
    }

    @Composable
    private fun PlayerScreen(
        session: StagedRustSession,
        controller: RustCollectionController,
        bridge: PlayerBridge,
        destination: CollectionDestination,
    ) {
        CollectionScreen(
            repository = session.repository,
            onOpenVerse = {},
            onOpenPage = {},
            playerBridge = bridge,
            collectionController = controller,
            engineProvider = { session.nativeEngine.engine },
            documentsDir = session.documentsDir,
            initialDestination = destination,
        )
    }

    @Test
    fun tappingAPlaylistRowPlaysThatSurahWhenARowAboveCannotPlay() {
        withHarness("ui_playlist_queue") { session, controller, i18n, fontProvider ->
            val playlistId = playlistWithAGoneReciter(controller)
            val bridge = RecordingPlayerBridge()
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    PlayerScreen(session, controller, bridge, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            assertTrue(countOf("gone-reciter") == 0)

            composeRule.onNodeWithText("Unknown Reciter").performClick()
            composeRule.waitForIdle()
            assertTrue(bridge.commands.isEmpty())

            composeRule.onNodeWithText("18. Al-Kahf").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf<Pair<List<Int?>, Int>>(listOf<Int?>(18, 36) to 0), bridge.queues)

            bridge.commands.clear()
            composeRule.onNodeWithText("36. Ya-Sin").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf<Pair<List<Int?>, Int>>(listOf<Int?>(18, 36) to 1), bridge.queues)

            bridge.commands.clear()
            composeRule.onNodeWithContentDescription("Play").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf<Pair<List<Int?>, Int>>(listOf<Int?>(18, 36) to 0), bridge.queues)
        }
    }

    @Test
    fun rowOfAGoneReciterOffersNoDownload() {
        withHarness("ui_playlist_gone_download") { session, controller, i18n, fontProvider ->
            val playlist = runBlocking {
                controller.createPlaylist("Gone", "#6366F1")!!.also {
                    controller.addTrackToPlaylist(it.id, 1, "gone-reciter", null)
                }
            }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.PlaylistDetail(playlist.id))
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Unknown Reciter").performTouchInput { longClick() }
            composeRule.waitForIdle()

            assertEquals(1, countOf("Remove from Playlist"))
            assertEquals(0, countOf("Download"))
            assertEquals(0, countOf("Go to Reciter"))
        }
    }

    @Test
    fun lovedListLeavesOutGoneRecitersAndPlaysTheTappedRow() {
        withHarness("ui_loved_gone") { session, controller, i18n, fontProvider ->
            runBlocking {
                val reciter = controller.uiState.value.catalogReciters.first { r ->
                    r.rewayat.any { 18u.toUShort() in it.surahList }
                }
                controller.toggleLovedRecitation(18, reciter.id, null)
                controller.toggleLovedRecitation(1, "gone-reciter", null)
                controller.toggleLovedRecitation(2, reciter.id, null, "deleted-upload")
            }
            val bridge = RecordingPlayerBridge()
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    PlayerScreen(session, controller, bridge, CollectionDestination.Loved)
                }
            }
            composeRule.waitForIdle()
            assertEquals(0, countOf("1. Al-Fatihah"))
            assertTrue(countOf("2 surahs") > 0)

            composeRule.onNodeWithText("18. Al-Kahf").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf<Pair<List<Int?>, Int>>(listOf<Int?>(18) to 0), bridge.queues)

            bridge.commands.clear()
            composeRule.onNodeWithContentDescription("Play").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf<Pair<List<Int?>, Int>>(listOf<Int?>(18) to 0), bridge.queues)
        }
    }

    @Test
    fun addSurahSheetHidesSurahsThePickedReciterNeverRecorded() {
        withHarness("ui_add_surah_recorded") { session, controller, i18n, fontProvider ->
            val playlist = runBlocking { controller.createPlaylist("Partial", "#6366F1")!! }
            val state = controller.uiState.value
            val preselected = state.catalogReciters.first()
            val recorded = surahsRecordedBy(state.surahs, preselected)
            val missing = state.surahs.first { it !in recorded && it.id.toInt() > 20 }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.PlaylistDetail(playlist.id))
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Surah").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Search surahs...").performTextInput(missing.id.toString())
            composeRule.waitForIdle()

            assertEquals(0, countOf(missing.name))
        }
    }
    // @ai-end

    // @ai-start
    private class CountingScheduler : DownloadWorkScheduler {
        val enqueued = mutableListOf<String>()

        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) {
            enqueued += spec.taskId
        }

        override fun cancel(taskId: String) = Unit
    }

    private fun executorFor(session: StagedRustSession, scheduler: DownloadWorkScheduler) = BayaanDownloadExecutor(
        engineProvider = { session.nativeEngine.engine },
        documentsDir = session.documentsDir,
        cachesDir = File(session.documentsDir, "test-cache").apply { mkdirs() },
        scheduler = scheduler,
        okHttpClient = OkHttpClient(),
        engineEvents = session.nativeEngine.engineEvents,
        ioDispatcher = Dispatchers.Unconfined,
    )

    private fun goOnline() {
        val manager = ApplicationProvider.getApplicationContext<Context>()
            .getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val capabilities = ShadowNetworkCapabilities.newInstance()
        Shadows.shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        Shadows.shadowOf(capabilities).addCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        Shadows.shadowOf(capabilities).addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
        Shadows.shadowOf(manager).setNetworkCapabilities(manager.activeNetwork, capabilities)
    }

    private fun RustCollectionController.playlistOf(name: String, surahs: IntRange): Pair<String, String> =
        runBlocking {
            val reciter = uiState.value.catalogReciters.first { r ->
                r.rewayat.any { stream -> surahs.all { it.toUShort() in stream.surahList } }
            }
            val rewayat = reciter.rewayat.first { stream -> surahs.all { it.toUShort() in stream.surahList } }
            val playlist = createPlaylist(name, "#6366F1")!!
            surahs.forEach { addTrackToPlaylist(playlist.id, it, reciter.id, rewayat.id) }
            playlist.id to reciter.id
        }

    private fun openPlaylistMenu(name: String) {
        composeRule.onNodeWithContentDescription("More options for $name").performClick()
        composeRule.waitForIdle()
    }

    private fun upload(id: String, surah: Int?, fileName: String) = FfiUserUpload(
        id = id,
        localPath = "$id.mp3",
        originalFilename = fileName,
        title = null,
        reciterId = null,
        customReciterId = null,
        surahNumber = surah?.toUShort(),
        startVerse = null,
        endVerse = null,
        durationMs = 1_000uL,
        uploadType = surah?.let { FfiUserUploadType.SURAH },
        category = null,
        rewayah = null,
        style = null,
        recordingType = null,
        isPersonal = true,
        createdAtMs = 1L,
        updatedAtMs = 1L,
    )

    private val nowPlayingRows =
        SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Now Playing")

    @Test
    fun uploadRowsAreNumberedOnlyWhenFiledAsASurah() {
        withHarness("ui_upload_rows") { session, controller, i18n, fontProvider ->
            val playlist = runBlocking { controller.createPlaylist("Mine", "#6366F1")!! }
            runBlocking {
                listOf(upload("filed", 2, "rec_0032.m4a"), upload("plain", null, "rec_0033.m4a")).forEach {
                    session.nativeEngine.engine.upsertUserUpload(it)
                    controller.addTrackToPlaylist(playlist.id, it.surahNumber?.toInt() ?: 1, "upload", null, it.id)
                }
            }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.PlaylistDetail(playlist.id))
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("2. Al-Baqarah").assertIsDisplayed()
            composeRule.onNodeWithText("rec_0033").assertIsDisplayed()
        }
    }

    @Test
    fun leavingCollectionDuringAPlaylistDownloadStillQueuesEverySurah() {
        withHarness("ui_download_leave") { session, controller, i18n, fontProvider ->
            val scheduler = CountingScheduler()
            val executor = executorFor(session, scheduler)
            val dispatcher = StandardTestDispatcher()
            val slow = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                downloadExecutor = executor,
                ioDispatcher = dispatcher,
            )
            val (playlistId, _) = controller.playlistOf("Ten", 1..10)
            var shown by mutableStateOf(true)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    if (shown) Screen(session, slow, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            settle(dispatcher)
            openPlaylistMenu("Ten")
            composeRule.onNodeWithText("Download Playlist").performClick()
            composeRule.waitForIdle()
            assertEquals(0, scheduler.enqueued.size)

            shown = false
            composeRule.waitForIdle()
            settle(dispatcher)

            assertEquals(10, scheduler.enqueued.size)
            slow.close()
            executor.close()
        }
    }

    @Test
    fun aPlaylistDownloadShowsItsProgressAndReportsFailure() {
        withHarness("ui_download_feedback") { session, controller, i18n, fontProvider ->
            goOnline()
            val scheduler = CountingScheduler()
            val executor = executorFor(session, scheduler)
            val downloading = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                downloadExecutor = executor,
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val (playlistId, _) = controller.playlistOf("One", 1..1)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, downloading, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            openPlaylistMenu("One")
            composeRule.onNodeWithText("Download Playlist").performClick()
            composeRule.waitForIdle()
            assertEquals("Downloading playlist...", ShadowToast.getTextOfLatestToast())
            openPlaylistMenu("One")
            composeRule.onNodeWithText("0 of 1 item").assertIsDisplayed().assertIsNotEnabled()

            executor.onWorkerFailed(scheduler.enqueued.single(), "http_error", "HTTP 422", 422)
            composeRule.waitForIdle()

            assertTrue(ShadowToast.getTextOfLatestToast().startsWith("Download Failed\n"))
            assertEquals(0, countOf("0 of 1 item"))
            downloading.close()
            executor.close()
        }
    }

    @Test
    fun downloadingASurahAgainResumesItsPausedTask() {
        withHarness("ui_download_resume") { session, controller, i18n, fontProvider ->
            goOnline()
            val scheduler = CountingScheduler()
            val executor = executorFor(session, scheduler)
            val downloading = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                downloadExecutor = executor,
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val (playlistId, _) = controller.playlistOf("Paused", 1..1)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, downloading, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            fun downloadRow() {
                composeRule.onNodeWithText("1. Al-Fatihah").performTouchInput { longClick() }
                composeRule.waitForIdle()
                composeRule.onNodeWithText("Download").performClick()
                composeRule.waitForIdle()
            }
            downloadRow()
            executor.pause(scheduler.enqueued.single())
            composeRule.waitForIdle()

            downloadRow()

            assertEquals(2, scheduler.enqueued.size)
            assertEquals(DownloadState.PENDING, executor.tasks.value.values.single().state)
            downloading.close()
            executor.close()
        }
    }

    @Test
    fun downloadMessagesFollowTheOutcome() {
        withHarness("ui_download_messages") { session, _, i18n, fontProvider ->
            lateinit var strings: BayaanStrings
            composeRule.setContent { TestShell(session, i18n, fontProvider) { strings = LocalBayaanStrings.current } }
            composeRule.waitForIdle()
            fun title(downloaded: Int, failed: Int, cancelled: Int, kind: CollectionDownloadKind) = messageFor(
                DownloadBatchOutcome.Finished(downloaded, failed, cancelled),
                kind,
                "Al-Kahf",
                offline = false,
                strings = strings,
            )?.title
            val playlist = CollectionDownloadKind.PLAYLIST
            val loved = CollectionDownloadKind.LOVED
            val single = CollectionDownloadKind.SINGLE
            assertEquals("Download Complete", title(2, 0, 0, playlist))
            assertEquals("Download Incomplete", title(1, 1, 0, playlist))
            assertEquals("Download Failed", title(0, 2, 0, playlist))
            assertEquals("Download Complete", title(2, 0, 0, loved))
            assertEquals("Download Finished", title(1, 1, 0, loved))
            assertEquals("Download Error", title(0, 1, 0, loved))
            assertEquals("Couldn't download Al-Kahf", title(0, 1, 0, single))
            assertNull(title(1, 0, 0, single))
            assertNull(title(0, 0, 2, playlist))
            assertNull(title(1, 0, 1, loved))
        }
    }

    private fun failedTask() = ActiveSurahDownloadTask(
        taskId = "surah:r:w:018", title = "Al-Kahf", subtitle = "Reciter", reciterId = "r", surahNumber = 18,
        state = DownloadState.FAILED, bytesDone = 0L, bytesTotal = null,
        errorMessage = "exhausted 3 attempts (network_io)",
    )

    private fun assertCardText(testName: String, language: LanguageCode, task: ActiveSurahDownloadTask, offline: Boolean, text: String) {
        withHarness(testName, language) { session, _, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = language) {
                    ActiveDownloadTaskCard(task = task, onPause = {}, onResume = {}, onCancel = {}, isOffline = offline)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText(text, substring = true).assertIsDisplayed()
            assertEquals(0, composeRule.onAllNodesWithText("network_io", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun aFailedDownloadShowsAHintNotTheEngineError() = assertCardText(
        "ui_failed_card", LanguageCode.EN, failedTask(), false, "Check your internet connection and try again.",
    )

    @Test
    fun aFailedDownloadShowsTheHintInArabic() {
        withHarness("ui_failed_card_ar", LanguageCode.AR) { session, _, i18n, fontProvider ->
            lateinit var hint: String
            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = LanguageCode.AR) {
                    hint = LocalBayaanStrings.current.get("sheets:options.downloadFailedHint")
                    ActiveDownloadTaskCard(task = failedTask(), onPause = {}, onResume = {}, onCancel = {})
                }
            }
            composeRule.waitForIdle()
            assertFalse(hint.startsWith("Check"))
            composeRule.onNodeWithText(hint, substring = true).assertIsDisplayed()
            assertEquals(0, composeRule.onAllNodesWithText("network_io", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun aWaitingDownloadSaysOfflineWithoutANetwork() = assertCardText(
        "ui_offline_card", LanguageCode.EN, failedTask().copy(state = DownloadState.PENDING), true, "You're offline",
    )

    @Test
    fun onlyThePlayingRowIsMarked() {
        withHarness("ui_now_playing") { session, controller, i18n, fontProvider ->
            val (playlistId, reciterId) = controller.playlistOf("Playing", 1..3)
            runBlocking {
                session.nativeEngine.engine.upsertUserUpload(upload("mine", null, "my take.m4a"))
                controller.addTrackToPlaylist(playlistId, 1, "upload", null, "mine")
            }
            val playing = AudioTrack(
                id = "x", source = AudioSourceKind.MAIN, title = "", subtitle = "", artist = "",
                url = "https://x", surah = 2, reciterId = reciterId,
            )
            var bridge by mutableStateOf<PlayerBridge>(
                InMemoryPlayerBridge(PlayerUiState(currentTrack = playing, status = PlaybackStatus.PLAYING)),
            )
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    PlayerScreen(session, controller, bridge, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()

            composeRule.onNode(nowPlayingRows).assertTextContains("2. Al-Baqarah")
            assertEquals(1, composeRule.onAllNodesWithTag("collection_now_playing", useUnmergedTree = true).fetchSemanticsNodes().size)

            bridge = InMemoryPlayerBridge(
                PlayerUiState(currentTrack = playing.copy(id = UserUpload.trackIdFor("mine"))),
            )
            composeRule.waitForIdle()
            composeRule.onNode(nowPlayingRows).assertTextContains("my take")
        }
    }

    @Test
    fun aRowMenuShowsTheRunningDownload() {
        withHarness("ui_row_progress") { session, controller, i18n, fontProvider ->
            val (playlistId, reciterId) = controller.playlistOf("Busy", 1..1)
            val tracks = runBlocking { controller.loadPlaylistTracks(playlistId) }
            val task = failedTask().copy(
                reciterId = reciterId,
                surahNumber = 1,
                state = DownloadState.DOWNLOADING,
                bytesDone = 40L,
                bytesTotal = 100L,
                errorMessage = null,
            )
            val state = controller.uiState.value.copy(activeDownloads = listOf(task))
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    PlaylistDetailScreen(
                        playlistId = playlistId, state = state, tracks = tracks, showBack = true, onBack = {},
                        onPlayTracks = { _, _ -> }, onShuffleTracks = {}, onQueueTrack = {},
                        onAddTrack = { _, _, _ -> }, onRemoveTrack = {}, onReorderTracks = {},
                        onDownloadTrack = {}, onDownloadPlaylist = {}, onUpdatePlaylist = { _, _ -> },
                        onDeletePlaylist = {}, onOpenReciter = {},
                    )
                }
            }
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodesWithTag("track_download_progress", useUnmergedTree = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("1. Al-Fatihah").performTouchInput { longClick() }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Downloading 40%").assertIsNotEnabled()
            assertEquals(0, countOf("Download"))
        }
    }

    @Test
    fun aPlaylistRowMenuOffersLoveCollectionShareAndAboutTheSurah() {
        withHarness("ui_row_menu") { session, controller, i18n, fontProvider ->
            val (playlistId, _) = controller.playlistOf("Menu", 18..18)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            fun openRow() {
                composeRule.onNodeWithText("18. Al-Kahf").performTouchInput { longClick() }
                composeRule.waitForIdle()
            }
            openRow()
            listOf(
                "Play Now", "Add to Loved", "Download", "Add to Queue", "Add to Collection", "Share",
                "Go to Reciter", "Learn About Surah", "Remove from Playlist",
            ).forEach { assertEquals(it, 1, countOf(it)) }

            composeRule.onNodeWithText("Add to Loved").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf(18), controller.uiState.value.lovedTracks.map { it.surahNumber })

            openRow()
            assertEquals(1, countOf("Remove from Loved"))
            composeRule.onNodeWithText("Add to Collection").performClick()
            // The sheet reads the playlists off the main thread.
            composeRule.waitUntil(20_000) { countOf("Your Playlists") == 1 }
        }
    }

    @Test
    fun aLovedRowMenuRemovesFromLovedOnce() {
        withHarness("ui_loved_menu") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first { r ->
                r.rewayat.any { 18u.toUShort() in it.surahList }
            }
            runBlocking { controller.toggleLovedRecitation(18, reciter.id, null) }
            val style = controller.uiState.value.lovedTracks.single()
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Loved)
                }
            }
            composeRule.waitForIdle()
            assertNotNull(style.styleKey)
            assertEquals(1, composeRule.onAllNodesWithText("${style.rewayahDisplayName} \u2022 ", substring = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("18. Al-Kahf").performTouchInput { longClick() }
            composeRule.waitForIdle()
            listOf("Add to Collection", "Share", "Learn About Surah", "Remove from Loved")
                .forEach { assertEquals(it, 1, countOf(it)) }

            composeRule.onNodeWithText("Remove from Loved").performClick()
            composeRule.waitForIdle()
            assertTrue(controller.uiState.value.lovedTracks.isEmpty())
        }
    }

    @Test
    fun aDownloadedRowMenuHasNoShareAndNoDownload() {
        withHarness("ui_downloaded_menu") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
            File(session.documentsDir, "a.mp3").writeBytes(ByteArray(16) { 1 })
            session.nativeEngine.engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciter.id, reciter.rewayat.first().id, 1u, "a.mp3", 16uL, 1L),
            )
            runBlocking { controller.refreshAll() }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.ReciterDownloads(reciter.id))
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("1. Al-Fatihah").performTouchInput { longClick() }
            composeRule.waitForIdle()

            listOf("Add to Loved", "Add to Queue", "Add to Collection", "Learn About Surah", "Remove Download")
                .forEach { assertEquals(it, 1, countOf(it)) }
            assertEquals(0, countOf("Share"))
            assertEquals(0, countOf("Download"))
        }
    }

    @Test
    fun aTickedReciterIsSavedAtOnce() {
        withHarness("ui_fav_picker") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.FavoriteReciters)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Reciters").performClick()
            composeRule.waitForIdle()
            val reciter = controller.uiState.value.catalogReciters.first()
            val row = hasText(reciter.name) and isToggleable()
            fun saved() = session.nativeEngine.engine.listFavoriteReciters().map { it.reciterId }

            composeRule.onNode(row).assertIsOff().performClick()
            composeRule.waitForIdle()
            composeRule.onNode(row).assertIsOn()
            assertEquals(listOf(reciter.id), saved())

            composeRule.onNode(row).performClick()
            composeRule.waitForIdle()
            composeRule.onNode(row).assertIsOff()
            assertEquals(emptyList<String>(), saved())
        }
    }

    @Test
    @Config(qualifiers = "w360dp-h480dp-xhdpi")
    fun theFavouritePickerKeepsDoneOnAShortScreen() {
        withHarness("ui_fav_short") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.FavoriteReciters)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Reciters").performClick()
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Done").assertIsDisplayed().assertHeightIsAtLeast(40.dp)
        }
    }

    @Test
    fun aNoteOnADistantVerseIsTypedNotStepped() {
        withHarness("ui_note_range") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Notes)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("note_surah_picker").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Search surahs...").performTextInput("Baqar")
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Al-Baqarah").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("From 1").performTextInput("255")
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("To 255").assertExists()
            composeRule.onNodeWithText("Write your note here...").performTextInput("Kursi")
            composeRule.onNodeWithText("Save Note").performClick()
            composeRule.waitForIdle()

            assertEquals(listOf("2:255"), controller.uiState.value.notes.single().verseKeys)
        }
    }

    @Test
    fun holdingPlusKeepsStepping() {
        withHarness("ui_note_hold") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Notes)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()
            val plus = composeRule.onAllNodesWithText("+").onFirst()

            composeRule.mainClock.autoAdvance = false
            plus.performTouchInput { down(center) }
            composeRule.mainClock.advanceTimeBy(1_200)
            plus.performTouchInput { up() }
            composeRule.mainClock.autoAdvance = true
            composeRule.waitForIdle()
            // Al-Fatihah has 7 verses; the hold runs From to its end.
            composeRule.onNodeWithContentDescription("From 7").assertExists()

            // The hold ended on a disabled button. The next click, here one without a press as
            // TalkBack sends it, is a step of its own.
            composeRule.onAllNodesWithText("−").onFirst().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("From 6").assertExists()
            plus.performSemanticsAction(SemanticsActions.OnClick)
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("From 7").assertExists()
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun theHeroOptionsMenuFollowsThePageDirection() {
        withHarness("ui_hero_rtl") { session, _, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                        CollectionHeroHeader(
                            title = "Set",
                            subtitle = "",
                            icon = {},
                            showPlaybackActions = true,
                            onPlayAll = {},
                            optionsActions = listOf(
                                CollectionOptionAction(label = "Alpha", icon = BayaanIcon.Trash, onClick = {}),
                            ),
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("More options for Set").performClick()
            composeRule.waitForIdle()

            val row = composeRule.onNodeWithText("Alpha").fetchSemanticsNode().boundsInRoot
            val label = composeRule.onNodeWithText("Alpha", useUnmergedTree = true).fetchSemanticsNode().boundsInRoot
            // Right to left, the icon sits to the right of the label.
            assertTrue("$label in $row", label.left - row.left < row.right - label.right)
        }
    }

    @Test
    fun aBundledPortraitIsDecodedOffTheMainThread() {
        withHarness("ui_portrait") { session, _, i18n, fontProvider ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val dir = File(context.filesDir, "bayaan_data/reciter-images").apply { mkdirs() }
            File(dir, "zz-test-reciter.png").outputStream().use {
                Bitmap.createBitmap(8, 8, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, it)
            }
            ReciterPortraitAssets.clearCache()
            fun shown() = composeRule
                .onAllNodesWithTag("collection_local_portrait", useUnmergedTree = true)
                .fetchSemanticsNodes().size

            // Indexing takes this lock: a load during composition (this thread) would get it, one off main waits.
            synchronized(ReciterPortraitAssets) {
                composeRule.setContent {
                    TestShell(session, i18n, fontProvider) {
                        CollectionReciterImage(imageUrl = null, contentDescription = "Zz Test Reciter", size = 40.dp)
                    }
                }
                composeRule.waitForIdle()
                assertEquals(0, shown())
            }

            composeRule.waitUntil(5_000) {
                composeRule.waitForIdle()
                shown() == 1
            }
        }
    }

    @Test
    fun aRowDraggedPastTheTopOfAScrolledPlaylistIsMovedThereAndSaved() {
        withHarness("ui_drag_up") { session, controller, i18n, fontProvider ->
            val (playlistId, _) = controller.playlistOf("Long", 1..20)
            fun saved() = runBlocking { controller.loadPlaylistTracks(playlistId) }
            val before = saved()
            val dragged = before[13]
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            // Two rows above the items: the hero and the Add bar.
            composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(2 + 10)
            composeRule.waitForIdle()
            val handle = composeRule.onNodeWithTag("playlist_drag_handle_${dragged.id}", useUnmergedTree = true)
            val start = handle.fetchSemanticsNode().boundsInRoot.center.y

            handle.performTouchInput {
                down(center)
                moveBy(Offset(0f, -40f))
                // Up to the top bar.
                moveBy(Offset(0f, 40f - start + 100f))
            }
            composeRule.waitForIdle()
            handle.performTouchInput { up() }
            composeRule.waitForIdle()

            val expected = listOf(dragged.id) + before.map { it.id }.filter { it != dragged.id }
            composeRule.waitUntil(5_000) {
                composeRule.waitForIdle()
                saved().map { it.id } == expected
            }
        }
    }

    @Test
    fun surahSearchInTheAddSurahSheetUnderstandsCommonSpellings() {
        withHarness("ui_add_surah_search") { session, controller, i18n, fontProvider ->
            val surahs = controller.uiState.value.surahs
            mapOf(
                "al mulk" to 67, "al baqarah" to 2, "yasin" to 36, "jumuah" to 62,
                "\u0627\u0644\u0627\u062e\u0644\u0627\u0635" to 112, "\u0666\u0667" to 67,
            ).forEach { (query, surah) ->
                val first = runBlocking { controller.rankSurahs(query, surahs) }.firstOrNull()
                assertEquals(query, surah, first?.id?.toInt())
            }

            val (playlistId, _) = controller.playlistOf("Search", 1..1)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add Surah").performClick()
            composeRule.waitForIdle()
            // The sheet starts on the first reciter, who may not have recorded every surah.
            val wanted = surahsRecordedBy(surahs, controller.uiState.value.catalogReciters.first())
                .last { '-' in it.name }
            val typed = wanted.name.lowercase().replace('-', ' ')
            composeRule.onNodeWithText("Search surahs...").performTextInput(typed)
            composeRule.waitUntil(5_000) { countOf(wanted.name) == 1 }
            composeRule.onNode(hasText(typed) and hasSetTextAction()).performTextReplacement("qqqqzz")
            composeRule.waitUntil(5_000) { countOf("No results found") == 1 }
        }
    }

    @Test
    fun searchingFavouritesFromDownTheListShowsTheFocusedField() {
        withHarness("ui_fav_search") { session, controller, i18n, fontProvider ->
            runBlocking {
                controller.uiState.value.catalogReciters.take(15).forEach { controller.toggleFavoriteReciter(it.id) }
            }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.FavoriteReciters)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNode(hasScrollToIndexAction()).performScrollToIndex(10)
            composeRule.waitForIdle()

            composeRule.onNodeWithContentDescription("Search").performClick()
            composeRule.waitForIdle()

            composeRule.onNode(hasSetTextAction()).assertIsDisplayed().assertIsFocused()
        }
    }
    // @ai-end

    // @ai-start
    @Test
    @Config(qualifiers = "w1280dp-h800dp-xxhdpi")
    fun aPushedPlaylistShowsNoSectionListOnAWideTablet() {
        withHarness("ui_single_pane") { session, controller, i18n, fontProvider ->
            val playlist = runBlocking { controller.createPlaylist("Pushed", "#6366F1")!! }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CompositionLocalProvider(LocalCollectionSinglePane provides true) {
                        Screen(session, controller, CollectionDestination.PlaylistDetail(playlist.id))
                    }
                }
            }
            composeRule.waitForIdle()

            assertTrue(countOf("Pushed") > 0)
            assertEquals(0, countOf("Bookmarks"))
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun thePinnedTitleFadesByDpNotByPixels() {
        // Density 3: 80 dp is 240 px and 120 dp is 360 px.
        assertEquals(0f, collectionTitleAlpha(0, 120, 3f), 0f)
        assertEquals(0f, collectionTitleAlpha(0, 240, 3f), 0f)
        assertEquals(0.5f, collectionTitleAlpha(0, 300, 3f), 0.001f)
        assertEquals(1f, collectionTitleAlpha(0, 360, 3f), 0f)
        assertEquals(1f, collectionTitleAlpha(1, 0, 3f), 0f)
    }

    @Test
    fun anOptionsButtonIsNamedAfterItsRow() {
        withHarness("ui_options_label") { session, controller, i18n, fontProvider ->
            runBlocking { controller.addFlatBookmark(2, 255) }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Bookmarks)
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithContentDescription("More options for Al-Baqarah").performClick()
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Remove Bookmark").assertExists()
        }
    }

    private fun downloadFirstSurah(session: StagedRustSession, controller: RustCollectionController): String {
        val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
        File(session.documentsDir, "row.mp3").writeBytes(ByteArray(16) { 1 })
        session.nativeEngine.engine.upsertDownloadedSurah(
            FfiDownloadedSurah(reciter.id, reciter.rewayat.first().id, 1u, "row.mp3", 16uL, 1L),
        )
        runBlocking { controller.refreshAll() }
        return reciter.id
    }

    @Test
    fun aReciterDownloadRowShowsTheMeaningAndTheBadge() {
        withHarness("ui_reciter_row_meaning") { session, controller, i18n, fontProvider ->
            val reciterId = downloadFirstSurah(session, controller)
            val meaning = controller.uiState.value.surahs.first { it.id.toInt() == 1 }.translatedNameEnglish
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.ReciterDownloads(reciterId))
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("1. Al-Fatihah").assertTextContains(meaning)
            composeRule.onNodeWithTag("reciter_download_badge", useUnmergedTree = true).assertExists()
        }
    }

    @Test
    fun aReciterDownloadRowShowsTheVerseCountAndTheGlyphInArabic() {
        withHarness("ui_reciter_row_arabic", LanguageCode.AR) { session, controller, i18n, fontProvider ->
            val reciterId = downloadFirstSurah(session, controller)
            lateinit var verses: String
            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = LanguageCode.AR) {
                    val strings = LocalBayaanStrings.current
                    verses = strings.plural("home:surahItem.verses", 7L, mapOf("count" to strings.formatNumber(7)))
                    Screen(session, controller, CollectionDestination.ReciterDownloads(reciterId))
                }
            }
            composeRule.waitForIdle()

            assertEquals(1, composeRule.onAllNodesWithText(verses, useUnmergedTree = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithTag("reciter_download_glyph", useUnmergedTree = true).assertExists()
        }
    }

    @Test
    fun emptyDownloadsShowNoLargeHeader() {
        withHarness("ui_downloads_no_hero") { session, controller, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Downloads)
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("No downloads yet").assertIsDisplayed()
            assertEquals(1, countOf("Downloads"))
            assertEquals(0, composeRule.onAllNodesWithText("downloaded", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun aReciterWithNoDownloadsShowsNoLargeHeader() {
        withHarness("ui_reciter_no_hero") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first()
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.ReciterDownloads(reciter.id))
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("No downloads for this reciter").assertIsDisplayed()
            assertEquals(1, countOf(reciter.name))
            assertEquals(0, composeRule.onAllNodesWithText("downloaded", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun aNewNoteShowsTheVerseItIsAbout() {
        withHarness("ui_new_note_verse") { session, controller, i18n, fontProvider ->
            val first = runBlocking { controller.newNotePreview(1, 1, 1) }
            val second = runBlocking { controller.newNotePreview(1, 2, 2) }
            assertTrue(first.isNotBlank() && second.isNotBlank() && first != second)
            assertEquals("$first $second", runBlocking { controller.newNotePreview(1, 1, 2) })
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.Notes)
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Add Note").performClick()
            composeRule.waitForIdle()

            composeRule.onNodeWithText(first).assertExists()
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun aLongPlaylistNameIsCutNotRefused() {
        fun typed(text: String, cursor: Int = text.length) = TextFieldValue(text, TextRange(cursor))
        fun limited(current: String, edited: TextFieldValue) = limitPlaylistName(typed(current), edited).text
        val fifty = "a".repeat(50)
        assertEquals(fifty, limited("", typed(fifty + "bcdefghij")))
        // Only the inserted text is cut: what follows the cursor stays, and the cursor before it.
        val head = "x".repeat(40)
        val middle = limitPlaylistName(typed(head + "end.!", 40), typed(head + "p".repeat(20) + "end.!", 60))
        assertEquals(typed(head + "p".repeat(5) + "end.!", 45), middle)
        assertEquals(fifty, limited(fifty, typed(fifty + "b")))
        // A paste over the whole name keeps nothing of it, though both end alike.
        val pasted = "n".repeat(45) + "Recitations"
        assertEquals(pasted.take(50), limited("Night Recitations", typed(pasted)))
        // A name that is already too long can still be shortened, and takes nothing more.
        assertEquals("a".repeat(59), limited("a".repeat(60), typed("a".repeat(59))))
        assertEquals("a".repeat(60), limited("a".repeat(60), typed("a".repeat(61))))
        // An emoji is never cut in half.
        assertEquals("a".repeat(49), limited("", typed("a".repeat(49) + "\uD83D\uDE00")))
    }

    @Test
    fun theCreateSheetTakesAPastedNameAndNamesItsColors() {
        withHarness("ui_create_sheet") { session, _, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CreateEditPlaylistSheet(
                        editingPlaylist = null,
                        initialColorHex = CANONICAL_PLAYLIST_COLORS.first(),
                        onDismiss = {},
                        onSave = { _, _ -> },
                    )
                }
            }
            composeRule.waitForIdle()

            composeRule.onNode(hasSetTextAction()).performTextInput("n".repeat(60))
            composeRule.waitForIdle()
            composeRule.onNodeWithText("50/50").assertExists()

            composeRule.onNodeWithContentDescription("Indigo").assertIsSelected()
            composeRule.onNodeWithContentDescription("Emerald").assertIsNotSelected().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Emerald").assertIsSelected()
            composeRule.onNodeWithContentDescription("Indigo").assertIsNotSelected()
        }
    }
    // @ai-end
}
