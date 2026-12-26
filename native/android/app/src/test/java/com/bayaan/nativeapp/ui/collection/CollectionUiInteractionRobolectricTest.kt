package com.bayaan.nativeapp.ui.collection

import android.app.Application
import android.graphics.Bitmap
import com.bayaan.nativeapp.ui.reciters.ReciterPortraitAssets
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.onAllNodesWithTag
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import org.junit.Assert.assertNotNull
import android.content.Context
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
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
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.navigation.LocalCollectionDestinationObserver
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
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
class CollectionUiInteractionRobolectricTest : CollectionRobolectricTestBase() {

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
    fun highlightsScreenFiltersByFiveColorSwatchesAndResetsToAll() {
        withHarness("ui_highlights_filter") { session, controller, i18n, fontProvider ->
            runBlocking {
                controller.upsertHighlight(1, 1, FfiHighlightColor.YELLOW, pageNumber = 1)
                controller.upsertHighlight(1, 2, FfiHighlightColor.GREEN, pageNumber = 1)
                controller.upsertHighlight(112, 1, FfiHighlightColor.BLUE, pageNumber = 604)
            }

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
            composeRule.onNodeWithContentDescription("Green").performClick()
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

    @Test
    fun removingTheLastFavouriteClosesTheSearch() {
        withHarness("ui_fav_search_last") { session, controller, i18n, fontProvider ->
            val reciter = controller.uiState.value.catalogReciters.first()
            runBlocking { controller.toggleFavoriteReciter(reciter.id) }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.FavoriteReciters)
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Search").performClick()
            composeRule.waitForIdle()
            assertEquals(1, composeRule.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().size)

            composeRule.onNodeWithText(reciter.name).performTouchInput { longClick() }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Remove from Favorites").performClick()
            composeRule.waitUntil(10_000L) { countOf("No favorite reciters yet") == 1 }

            // The button that closes it is gone with the last reciter.
            composeRule.onNodeWithContentDescription("Search").assertDoesNotExist()
            assertEquals(0, composeRule.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().size)
        }
    }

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
    // @ai-end
}
