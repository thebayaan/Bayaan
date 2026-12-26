// @ai-generated
package com.bayaan.nativeapp.ui.collection

import android.app.Application
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.LayoutDirection
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.onAllNodesWithTag
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.ui.uploads.RustUploadsRepository
import com.bayaan.nativeapp.ui.uploads.UploadOrganizeDraft
import com.bayaan.nativeapp.ui.uploads.UploadType
import com.bayaan.nativeapp.ui.uploads.UserUpload
import com.bayaan.nativeapp.ui.uploads.userRecitationsDir
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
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
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.ui.navigation.LocalCollectionSinglePane
import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Playlists: making, filling, ordering and playing them. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class CollectionPlaylistsRobolectricTest : CollectionRobolectricTestBase() {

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
            composeRule.onNodeWithContentDescription("Search reciters...").performTextInput(deepReciter.name)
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
    fun aReciterWhoLeftTheCatalogueKeepsTheNameInThePlaylist() {
        withHarness("ui_playlist_gone_name") { session, controller, i18n, fontProvider ->
            val (kept, gone) = controller.uiState.value.catalogReciters
            val page = """{"data":[{"id":"${kept.id}","name":"${kept.name}","rewayat":[{"id":"${kept.rewayat[0].id}",""" +
                """"reciter_id":"${kept.id}","name":"Hafs A'n Assem","style":"murattal",""" +
                """"server":"https://cdn.test/kept","surah_total":1,"surah_list":[1]}]}],"meta":{"total_pages":1}}"""
            session.nativeEngine.engine.replaceRecitersFromApiPages(listOf(page))
            val playlist = runBlocking {
                controller.createPlaylist("Gone", "#6366F1")!!.also {
                    controller.addTrackToPlaylist(it.id, 1, gone.id, null)
                }
            }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    Screen(session, controller, CollectionDestination.PlaylistDetail(playlist.id))
                }
            }
            composeRule.waitForIdle()

            assertEquals(null, session.nativeEngine.engine.getReciter(gone.id))
            composeRule.onNodeWithText(gone.name).assertIsDisplayed()
            assertEquals(0, countOf("Unknown Reciter"))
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
            composeRule.onNodeWithContentDescription("Search surahs...").performTextInput(missing.id.toString())
            composeRule.waitForIdle()

            assertEquals(0, countOf(missing.name))
        }
    }

    private val nowPlayingRows =
        SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Now Playing")

    @Test
    fun anOpenPlaylistFollowsTheNewDetailsOfARecording() {
        withHarness("ui_recording_changed") { session, controller, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val (playlistId, _) = controller.playlistOf("Mine", 1..1)
            runBlocking {
                engine.upsertUserUpload(upload("mine", 2, "mine.mp3"))
                controller.addTrackToPlaylist(playlistId, 2, "upload", null, "mine")
            }
            File(userRecitationsDir(session.documentsDir).apply { mkdirs() }, "mine.mp3").writeBytes(ByteArray(256))
            val bridge = RecordingPlayerBridge()
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    PlayerScreen(session, controller, bridge, CollectionDestination.PlaylistDetail(playlistId))
                }
            }
            composeRule.waitUntil(10_000L) { countOf("2. Al-Baqarah") == 1 }

            // Edit Details in the full player, which opens above this page.
            RustUploadsRepository(engine, session.documentsDir)
                .organizeUpload("mine", UploadOrganizeDraft(uploadType = UploadType.SURAH, surahNumber = 114))
            composeRule.waitUntil(10_000L) {
                Snapshot.sendApplyNotifications()
                countOf("114. An-Nas") == 1
            }
            composeRule.onNodeWithText("114. An-Nas").performClick()
            composeRule.waitUntil(10_000L) { bridge.queues.isNotEmpty() }
            assertEquals(114, bridge.queues.single().first.first())
        }
    }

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
    fun theLastRowOfALongMenuCanBeReached() {
        withHarness("ui_long_menu") { session, _, i18n, fontProvider ->
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CollectionOptionsSheet(
                        title = "Al-Fatihah",
                        actions = (1..40).map { CollectionOptionAction(label = "Row $it", icon = BayaanIcon.Trash, onClick = {}) },
                        onDismiss = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Row 40").performScrollTo().assertIsDisplayed()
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
            composeRule.onNodeWithContentDescription("Search surahs...").performTextInput(typed)
            composeRule.waitUntil(5_000) { countOf(wanted.name) == 1 }
            composeRule.onNode(hasText(typed) and hasSetTextAction()).performTextReplacement("qqqqzz")
            composeRule.waitUntil(5_000) { countOf("No results found") == 1 }
        }
    }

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
            composeRule.onNodeWithText("50/50 characters").assertExists()

            composeRule.onNodeWithContentDescription("Indigo").assertIsSelected()
            composeRule.onNodeWithContentDescription("Emerald").assertIsNotSelected().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Emerald").assertIsSelected()
            composeRule.onNodeWithContentDescription("Indigo").assertIsNotSelected()
        }
    }
}
