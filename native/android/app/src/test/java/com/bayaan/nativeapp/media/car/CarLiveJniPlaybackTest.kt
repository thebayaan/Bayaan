// @ai-generated
package com.bayaan.nativeapp.media.car

import android.app.Application
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.SessionError
import androidx.media3.session.SessionResult
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiCarItem
import com.bayaan.core.ffi.FfiCarItemAction
import com.bayaan.core.ffi.FfiCarPlayRequest
import com.bayaan.core.ffi.FfiCarSnapshot
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.ui.uploads.UserUpload
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** What the car plays: tapped rows, voice requests, uploads and the custom commands, against the real Rust engine. */
@OptIn(ExperimentalCoroutinesApi::class)
@androidx.annotation.OptIn(UnstableApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class CarLiveJniPlaybackTest : CarLiveJniTestBase() {

    @Test
    fun carModeAyahLabelCustomCommandsAndPlayExecutionIntegrateWithRust() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_commands"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val transitions = mutableListOf<FfiUnifiedAudioTransition>()
            val store = CarSnapshotStore(
                engine = port,
                snapshotDir = tempFolder.newFolder("bayaan_car_cmd"),
                timeProvider = { fridayAfternoon },
                onAudioTransition = { transitions += it },
            )
            val bridge = InMemoryPlayerBridge(PlayerUiState(playbackRate = 1.0f, repeatMode = RepeatMode.OFF))
            val executor = CarPlaybackExecutor(
                engine = port,
                snapshotStore = store,
                playerBridgeProvider = { bridge },
            )
            val search = CarSearch(engine = port, timeProvider = { fridayAfternoon })
            val callback = CarMediaLibraryCallback(
                ownPackage = context.packageName,
                snapshotStore = store,
                carSearch = search,
                playbackExecutor = executor,
                playerBridgeProvider = { bridge },
                scope = backgroundScope,
                ioDispatcher = Dispatchers.Unconfined,
            )

            // 1. Connecting car enables Rust audioSetCarMode(true)
            store.setCarConnected(true)
            assertTrue(store.isCarConnected.value)
            assertTrue("Expected Rust audioSetCarMode(true) transition", transitions.any { it.carMode })

            // 2. Localized Car Ayah Label via Rust i18n key `player:car.ayahOf` (EN & AR)
            rawEngine.setLanguage(FfiLanguageCode.EN)
            val enLabel = store.updateCarAyahLabel(12, 110)
            assertEquals("Ayah 12 of 110", enLabel)

            rawEngine.setLanguage(FfiLanguageCode.AR)
            val arLabel = store.updateCarAyahLabel(12, 110)
            assertEquals("الآية ١٢ من ١١٠", arLabel)
            rawEngine.setLanguage(FfiLanguageCode.EN)

            // 3. Execute a Surah play request -> loads queue into PlayerBridge
            val snapshot = store.ensureLoaded()!!
            val reciter = snapshot.reciters.first()
            val rw = reciter.rewayat.first()
            assertTrue(executor.execute(FfiCarPlayRequest.Surah(reciter.id, rw.id, 18u, 30.0)))
            assertEquals(18, bridge.uiState.value.currentTrack?.surah)
            assertEquals(30_000L, bridge.uiState.value.positionMs)

            // 4. Custom command: bayaan.cycleRate cycles via Rust carNextPlaybackRate (1.0 -> 1.25 -> 1.5 -> 0.75 -> 1.0)
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_RATE).resultCode)
            assertEquals(1.25f, bridge.uiState.value.playbackRate, 0.001f)
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_RATE).resultCode)
            assertEquals(1.5f, bridge.uiState.value.playbackRate, 0.001f)
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_RATE).resultCode)
            assertEquals(0.75f, bridge.uiState.value.playbackRate, 0.001f)
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_RATE).resultCode)
            assertEquals(1.0f, bridge.uiState.value.playbackRate, 0.001f)

            // 5. Custom command: bayaan.toggleLove persists in real Rust UserDb
            assertFalse(executor.isCurrentTrackLoved())
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_TOGGLE_LOVE).resultCode)
            assertTrue(executor.isCurrentTrackLoved())

            // 6. Custom command: bayaan.cycleRepeat & unsupported command rejection
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_REPEAT).resultCode)
            assertEquals(RepeatMode.ALL, bridge.uiState.value.repeatMode)
            assertEquals(SessionError.ERROR_NOT_SUPPORTED, callback.executeCustomAction("bayaan.unknown").resultCode)

            // 7. Disconnecting car disables Rust audioSetCarMode(false)
            store.setCarConnected(false)
            assertFalse(store.isCarConnected.value)
            assertFalse("Expected final Rust carMode == false", transitions.last().carMode)

            store.close()
        }
    }

    @Test
    fun carArtworkForwardingPlayerRewritesRemoteArtworkToContentUriOnlyInCarMode() {
        val realExo = ExoPlayer.Builder(context).build()
        var carMode = false
        val remoteUrl = "https://cdn.thebayaan.com/reciters/alafasy.png"
        val currentArtwork = FfiCarArtwork.Url(remoteUrl)
        val observedMetadata = mutableListOf<MediaMetadata>()

        val decorator = CarArtworkForwardingPlayer(
            player = realExo,
            isCarModeActive = { carMode },
            nowPlayingArtworkProvider = { currentArtwork },
            isLightArtworkProvider = { false },
        )
        val listener = object : Player.Listener {
            override fun onMediaMetadataChanged(mediaMetadata: MediaMetadata) {
                observedMetadata += mediaMetadata
            }
        }
        decorator.addListener(listener)

        try {
            realExo.setMediaItem(
                MediaItem.Builder()
                    .setMediaId("surah:alafasy:hafs:18")
                    .setUri("https://cdn.thebayaan.com/audio/018.mp3")
                    .setMediaMetadata(
                        MediaMetadata.Builder()
                            .setTitle("Al-Kahf")
                            .setArtworkUri(Uri.parse(remoteUrl))
                            .build(),
                    )
                    .build(),
            )

            // Disconnected from Android Auto: remote HTTPS URI passes through untouched.
            assertEquals(remoteUrl, decorator.mediaMetadata.artworkUri?.toString())

            // Connected to Android Auto: remote HTTPS URI is rewritten to content://<pkg>.bayaancar.artwork/...
            carMode = true
            val rewrittenUri = decorator.mediaMetadata.artworkUri
            assertNotNull("Expected content:// artwork URI in car mode", rewrittenUri)
            assertEquals("content", rewrittenUri!!.scheme)
            assertTrue(rewrittenUri.authority!!.endsWith(CarArtworkProvider.AUTHORITY_SUFFIX))

            // Emitting notifyCarMetadataChanged pushes rewritten content:// metadata to Media3 listeners.
            observedMetadata.clear()
            decorator.notifyCarMetadataChanged()
            assertEquals(1, observedMetadata.size)
            assertEquals("content", observedMetadata.single().artworkUri?.scheme)

            // Disconnecting restores original metadata cleanly.
            carMode = false
            assertEquals(remoteUrl, decorator.mediaMetadata.artworkUri?.toString())
        } finally {
            decorator.removeListener(listener)
            realExo.release()
        }
    }

    @Test
    fun carPlaybackExecutorUsesCanonicalUploadIdAndLeavesUploadsOutOfLovedAndPlaylists() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_uploads_parity"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val reportedLoves = mutableListOf<Boolean>()
            val executor = CarPlaybackExecutor(
                engine = port,
                snapshotStore = store,
                playerBridgeProvider = { bridge },
                onLoveToggled = { _, _, isAdded -> reportedLoves += isAdded },
            )
            val uploadFile = File(tempFolder.newFolder("car_up_files"), "my_yasin.mp3").apply {
                writeBytes(ByteArray(512) { 0x66 })
            }
            val uploadId = "upload-car-36"
            rawEngine.upsertUserUpload(
                FfiUserUpload(
                    id = uploadId,
                    localPath = uploadFile.absolutePath,
                    originalFilename = "my_yasin.mp3",
                    title = "My Ya-Sin Recording",
                    reciterId = null,
                    customReciterId = null,
                    surahNumber = 36u,
                    startVerse = null,
                    endVerse = null,
                    durationMs = 95_000uL,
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

            // 1. playUploads loads canonical UserUpload.trackIdFor(id) ("upload-<id>")
            assertTrue(executor.execute(FfiCarPlayRequest.Uploads(startIndex = 0u)))
            assertEquals(UserUpload.trackIdFor(uploadId), bridge.uiState.value.currentTrack?.id)
            assertEquals(uploadFile.absolutePath, bridge.uiState.value.currentTrack?.localPath)

            // 2. toggleCurrentTrackLove & isCurrentTrackLoved support user uploads via userRecitationId
            assertFalse(executor.isCurrentTrackLoved())
            assertEquals(true, executor.toggleCurrentTrackLove())
            assertEquals(listOf(true), reportedLoves)
            assertTrue(executor.isCurrentTrackLoved())
            assertTrue(rawEngine.listFavoriteSurahs().any { it.userRecitationId == uploadId })

            // 3. The car's Loved list hides uploads, so a library of loved uploads has nothing to play
            assertFalse(executor.execute(FfiCarPlayRequest.Loved(shuffle = false, startIndex = 0u)))
            assertEquals(UserUpload.trackIdFor(uploadId), bridge.uiState.value.currentTrack?.id)

            // 4. The same rule applies to a playlist that holds only uploads
            rawEngine.createPlaylist(
                FfiUserPlaylist(
                    id = "pl-car-uploads",
                    name = "Car Uploads",
                    description = null,
                    color = "#22C55E",
                    createdAtMs = 1_700_000_010L,
                    updatedAtMs = 1_700_000_010L,
                    itemCount = 1u,
                ),
            )
            rawEngine.addPlaylistTrack(
                FfiPlaylistTrack(
                    id = "pt-car-up-1",
                    playlistId = "pl-car-uploads",
                    surahNumber = 36u,
                    reciterId = "upload",
                    rewayatId = null,
                    userRecitationId = uploadId,
                    orderIndex = 0u,
                    addedAtMs = 1_700_000_011L,
                ),
            )
            assertFalse(executor.execute(FfiCarPlayRequest.Playlist("pl-car-uploads", system = false, startIndex = 0u)))
            assertEquals(UserUpload.trackIdFor(uploadId), bridge.uiState.value.currentTrack?.id)

            // 5. Arabic localization of Android Auto 4 root tabs via CarBrowseTree.localizedTabTitle
            rawEngine.setLanguage(FfiLanguageCode.AR)
            val snap = store.refresh(fridayAfternoon)!!
            val arTabs = CarBrowseTree.children(
                parentId = CarBrowseTree.ROOT_ID,
                snapshot = snap,
                tabTitleResolver = { tab ->
                    CarBrowseTree.localizedTabTitle(tab, rawEngine::translate)
                },
            )
            assertEquals(listOf("الرئيسية", "مكتبتي", "القرّاء", "السور"), arTabs.map { it.mediaMetadata.title.toString() })
            rawEngine.setLanguage(FfiLanguageCode.EN)
            store.close()
        }
    }

    /** Every row the car shows in [listId], with the queue that tapping it starts. */
    private fun tapEveryRow(
        store: CarSnapshotStore,
        executor: CarPlaybackExecutor,
        bridge: InMemoryPlayerBridge,
        listId: String,
    ): List<Pair<FfiCarItem, PlayerUiState>> {
        val rows = store.latestSnapshot!!.lists.first { it.id == listId }.items
        return rows.map { row ->
            val request = (row.action as FfiCarItemAction.Play).request
            assertTrue("Expected ${row.id} to play", executor.execute(request))
            row to bridge.uiState.value
        }
    }

    private fun assertRowsPlayWhatTheySay(taps: List<Pair<FfiCarItem, PlayerUiState>>) {
        for ((row, state) in taps) {
            val track = state.currentTrack!!
            assertEquals(row.id, (row.artwork as FfiCarArtwork.Surah).surahId.toInt(), track.surah)
            assertEquals(row.id, row.subtitle, track.artist)
        }
    }

    @Test
    fun tappedLovedPlaylistAndDownloadRowsPlayTheirOwnSurah() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_row_alignment"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val (first, second) = port.carBuildSnapshot(fridayAfternoon).reciters
                .filter { r -> r.rewayat.first().surahIds.size == 114 }
                .take(2)
            val firstRw = first.rewayat.first().id
            val secondRw = second.rewayat.first().id
            rawEngine.upsertUserUpload(upload("row-upload", createdAtMs = 1L))

            rawEngine.toggleFavoriteSurah(18u, first.id, firstRw, null, 1_000L)
            rawEngine.toggleFavoriteSurah(36u, second.id, secondRw, null, 2_000L)
            rawEngine.toggleFavoriteSurah(36u, null, null, "row-upload", 3_000L)

            rawEngine.createPlaylist(
                FfiUserPlaylist(
                    id = "pl-mixed",
                    name = "Mixed",
                    description = null,
                    color = "#22C55E",
                    createdAtMs = 1L,
                    updatedAtMs = 1L,
                    itemCount = 0u,
                ),
            )
            fun addToPlaylist(id: String, surah: UShort, reciterId: String, rewayatId: String?, uploadId: String?, order: UInt) =
                rawEngine.addPlaylistTrack(
                    FfiPlaylistTrack(
                        id = id,
                        playlistId = "pl-mixed",
                        surahNumber = surah,
                        reciterId = reciterId,
                        rewayatId = rewayatId,
                        userRecitationId = uploadId,
                        orderIndex = order,
                        addedAtMs = 1L,
                    ),
                )
            addToPlaylist("i0", 36u, "upload", null, "row-upload", 0u)
            addToPlaylist("i1", 55u, first.id, firstRw, null, 1u)
            addToPlaylist("i2", 67u, second.id, secondRw, null, 2u)

            rawEngine.upsertDownloadedSurah(download(first.id, firstRw, 1u, 1_000L))
            rawEngine.upsertDownloadedSurah(download(second.id, secondRw, 2u, 2_000L))
            store.refresh()

            // The phone's library moves on while the car still shows the lists above.
            rawEngine.toggleFavoriteSurah(56u, first.id, firstRw, null, 4_000L)
            rawEngine.upsertDownloadedSurah(download(first.id, firstRw, 3u, 3_000L))

            val loved = tapEveryRow(store, executor, bridge, "loved")
            assertEquals(2, loved.size)
            assertRowsPlayWhatTheySay(loved)

            val playlist = tapEveryRow(store, executor, bridge, "playlist:pl-mixed")
            assertEquals(2, playlist.size)
            assertRowsPlayWhatTheySay(playlist)

            val downloads = tapEveryRow(store, executor, bridge, "downloads")
            assertEquals(2, downloads.size)
            assertRowsPlayWhatTheySay(downloads)
            for ((row, state) in downloads) {
                val surah = (row.artwork as FfiCarArtwork.Surah).surahId
                assertEquals("/tmp/$surah.mp3", state.currentTrack?.localPath)
            }

            // A spoken request names no row, so it plays the library as it is now.
            assertTrue(executor.execute(FfiCarPlayRequest.Loved(shuffle = null, startIndex = 0u), spoken = true))
            assertEquals(listOf<Int?>(56, 36, 18), bridge.uiState.value.queue.map { it.surah })
            store.close()
        }
    }

    @Test
    fun systemPlaylistRowsPlayInTheRewayahLastHeardOrTheFullestOne() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_system_rewayah"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciters = port.carBuildSnapshot(fridayAfternoon).reciters

            fun assertSystemPlaylistsPlayIn(reciterId: String, rewayatId: String): Int {
                val systemLists = store.refresh()!!.lists.filter { it.id.startsWith("system:") }
                for (list in systemLists) {
                    val taps = tapEveryRow(store, executor, bridge, list.id)
                    assertRowsPlayWhatTheySay(taps)
                    val shown = list.items.map { (it.artwork as FfiCarArtwork.Surah).surahId.toInt() }
                    for ((_, state) in taps) {
                        assertEquals(list.id, shown, state.queue.map { it.surah })
                        assertTrue(state.queue.all { it.reciterId == reciterId && it.rewayahId == rewayatId })
                    }
                }
                return systemLists.sumOf { it.items.size }
            }

            // A short first rewayah must not take over the surahs it happens to hold.
            val shortFirst = reciters.first { r ->
                r.rewayat.first().surahIds.size < 114 && r.rewayat.drop(1).any { it.surahIds.size == 114 }
            }
            val full = shortFirst.rewayat.first { it.surahIds.size == 114 }
            rawEngine.recordListeningHistory(heard(shortFirst.id, full.id, 1u, 1_000L), incrementPlays = true)
            val fullCount = assertSystemPlaylistsPlayIn(shortFirst.id, full.id)

            rawEngine.recordListeningHistory(heard(shortFirst.id, "gone-from-catalog", 2u, 2_000L), incrementPlays = true)
            assertSystemPlaylistsPlayIn(shortFirst.id, full.id)

            // A partial reciter: missing surahs are neither listed nor queued.
            val partial = reciters.first { r ->
                r.rewayat.size == 1 && 114.toUShort() in r.rewayat[0].surahIds && 18.toUShort() !in r.rewayat[0].surahIds
            }
            val partialRw = partial.rewayat[0]
            rawEngine.recordListeningHistory(
                heard(partial.id, partialRw.id, partialRw.surahIds.first(), 3_000L),
                incrementPlays = true,
            )
            val partialCount = assertSystemPlaylistsPlayIn(partial.id, partialRw.id)
            assertTrue(partialCount in 1 until fullCount)

            // Listening on after the lists were built does not change what they play.
            val twoFull = reciters.first { r -> r.rewayat.count { it.surahIds.size == 114 } >= 2 }
            val (shownRw, laterRw) = twoFull.rewayat.filter { it.surahIds.size == 114 }
            rawEngine.recordListeningHistory(heard(twoFull.id, shownRw.id, 1u, 4_000L), incrementPlays = true)
            val shownList = store.refresh()!!.lists.first { it.id.startsWith("system:") }
            rawEngine.recordListeningHistory(heard(twoFull.id, laterRw.id, 1u, 5_000L), incrementPlays = true)
            for ((_, state) in tapEveryRow(store, executor, bridge, shownList.id)) {
                assertTrue(state.queue.all { it.reciterId == twoFull.id && it.rewayahId == shownRw.id })
            }
            store.close()
        }
    }

    @Test
    fun uploadsPlayInTheCarAndResumeOnTheirOwn() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_upload_history"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            rawEngine.upsertCustomReciter(
                FfiCustomReciter(id = "custom-1", name = "Grandfather", imageUri = null, createdAtMs = 1L),
            )
            rawEngine.upsertUserUpload(upload("one", createdAtMs = 1L))
            rawEngine.upsertUserUpload(
                upload("two", createdAtMs = 2L).copy(
                    title = "taraweeh",
                    uploadType = FfiUserUploadType.SURAH,
                    customReciterId = "custom-1",
                ),
            )
            rawEngine.upsertUserUpload(upload("three", createdAtMs = 3L).copy(surahNumber = null))

            val rows = store.refresh()!!.lists.first { it.id == "uploads" }.items
            val index = rows.indexOfFirst { it.id == "upload:two" }
            assertTrue(executor.execute(FfiCarPlayRequest.Uploads(startIndex = index.toUInt())))
            val played = bridge.uiState.value
            assertEquals(3, played.queue.size)
            assertEquals(port.surah(36u)?.name, played.currentTrack?.title)
            assertEquals("Grandfather", played.currentTrack?.artist)
            assertEquals("three", played.queue.first { it.id == UserUpload.trackIdFor("three") }.title)
            // @ai-start
            assertEquals(
                port.translate("content:uploads.unknownReciter"),
                played.queue.first { it.id == UserUpload.trackIdFor("three") }.artist,
            )
            // @ai-end

            // The player writes this entry when it starts the track.
            rawEngine.recordListeningHistory(
                FfiListeningHistoryEntry(
                    id = UserUpload.trackIdFor("two"),
                    reciterId = "custom-1",
                    rewayatId = null,
                    surahNumber = 36u,
                    positionMs = 40_000uL,
                    durationMs = 0uL,
                    isUserUpload = true,
                    userRecitationId = "two",
                    titleOverride = played.currentTrack?.title,
                    artistOverride = "Grandfather",
                    playCount = 1u,
                    updatedAtMs = 1L,
                ),
                incrementPlays = true,
            )
            val jumpBackIn = store.refresh()!!.homeSections.flatMap { it.items }.map { it.id }
            assertTrue("recent:upload:two" in jumpBackIn)

            bridge.dispatch(AudioCommand.LoadQueue(source = AudioSourceKind.ADHKAR, tracks = listOf(dhikr)))
            assertTrue(executor.execute(FfiCarPlayRequest.Resume("two")))
            assertEquals(listOf(UserUpload.trackIdFor("two")), bridge.uiState.value.queue.map { it.id })
            assertEquals(40_000L, bridge.uiState.value.positionMs)
            store.close()
        }
    }

    @Test
    fun surpriseMeUsesTheHomeCardsPicks() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_random"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(
                engine = port,
                snapshotStore = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon }),
                playerBridgeProvider = { bridge },
                clockMs = { 1_234_567L },
            )
            assertTrue(executor.execute(FfiCarPlayRequest.Random))
            assertEquals(
                rawEngine.pickRandomRecitations(15u, 1_234_567L)
                    .map { Triple<String?, String?, Int?>(it.reciterId, it.rewayatId, it.surahId.toInt()) },
                bridge.uiState.value.queue.map { Triple(it.reciterId, it.rewayahId, it.surah) },
            )
        }
    }

    @Test
    fun surahRequestsNeverQueueARecordingThatDoesNotExist() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_missing_surah"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val port = UniFfiCarEnginePort(session.nativeEngine.engine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciters = port.carBuildSnapshot(fridayAfternoon).reciters

            // An unknown rewayah falls back to the fullest one, not to a short first one.
            val shortFirst = reciters.first { r ->
                r.rewayat.first().surahIds.size < 114 && r.rewayat.drop(1).any { it.surahIds.size == 114 }
            }
            val held = shortFirst.rewayat.first().surahIds.first()
            assertTrue(executor.execute(FfiCarPlayRequest.Surah(shortFirst.id, "gone-from-catalog", held, null)))
            assertEquals(
                shortFirst.rewayat.first { it.surahIds.size == 114 }.id,
                bridge.uiState.value.currentTrack?.rewayahId,
            )

            val partial = reciters.first { r -> r.rewayat.size == 1 && r.rewayat[0].surahIds.size < 114 }
            val missing = (1..114).map { it.toUShort() }.first { it !in partial.rewayat[0].surahIds }
            assertFalse(executor.execute(FfiCarPlayRequest.Surah(partial.id, partial.rewayat[0].id, missing, null)))
            store.close()
        }
    }

    @Test
    fun phoneControlsSkipTenSecondsAndTheCarKeepsItsOwnButtons() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_button_sets"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { harness ->
            harness.nativeEngine.engine.setLanguage(FfiLanguageCode.EN)
            val port = UniFfiCarEnginePort(harness.nativeEngine.engine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val callback = CarMediaLibraryCallback(
                ownPackage = context.packageName,
                snapshotStore = store,
                carSearch = CarSearch(engine = port, timeProvider = { fridayAfternoon }),
                playbackExecutor = executor,
                playerBridgeProvider = { bridge },
                scope = backgroundScope,
                ioDispatcher = Dispatchers.Unconfined,
                defaultDispatcher = Dispatchers.Unconfined,
                engineEventsProvider = { null },
            )
            val exo = ExoPlayer.Builder(context).build()
            val session = MediaLibrarySession.Builder(context, exo, callback).setId("car-buttons").build()
            fun buttons(): List<String?> {
                runCurrent()
                return session.mediaButtonPreferences.map { it.sessionCommand?.customAction }
            }
            val skip = listOf(CarSessionCommands.ACTION_SEEK_BACK, CarSessionCommands.ACTION_SEEK_FORWARD)
            try {
                callback.attachSession(session)
                assertTrue(buttons().isEmpty())

                bridge.dispatch(
                    AudioCommand.LoadQueue(
                        source = AudioSourceKind.MAIN,
                        tracks = listOf(dhikr.copy(source = AudioSourceKind.MAIN)),
                    ),
                )
                assertEquals(skip, buttons())
                assertEquals("Back 10 seconds", session.mediaButtonPreferences.first().displayName.toString())

                bridge.dispatch(AudioCommand.SeekTo(25_000L))
                callback.executeCustomAction(CarSessionCommands.ACTION_SEEK_BACK)
                assertEquals(15_000L, bridge.uiState.value.positionMs)
                callback.executeCustomAction(CarSessionCommands.ACTION_SEEK_FORWARD)
                assertEquals(25_000L, bridge.uiState.value.positionMs)

                store.setCarConnected(true)
                assertEquals(
                    listOf(
                        CarSessionCommands.ACTION_CYCLE_RATE,
                        CarSessionCommands.ACTION_CYCLE_REPEAT,
                        CarSessionCommands.ACTION_TOGGLE_LOVE,
                    ),
                    buttons(),
                )
                store.setCarConnected(false)
                assertEquals(skip, buttons())

                bridge.dispatch(AudioCommand.LoadQueue(source = AudioSourceKind.ADHKAR, tracks = listOf(dhikr)))
                assertTrue("Adhkar has no 10-second skips", buttons().isEmpty())
            } finally {
                callback.detachSession()
                session.release()
                exo.release()
                store.close()
            }
        }
    }

    @Test
    fun systemPlaylistsPlayInTheRewayahTheSnapshotNames() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_named_rewayah"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val live = UniFfiCarEnginePort(rawEngine)
            var named: String? = null
            val port = object : CarEnginePort by live {
                override fun carBuildSnapshot(time: FfiLocalTimeContext): FfiCarSnapshot {
                    val built = live.carBuildSnapshot(time)
                    return named?.let { built.copy(topRewayatId = it) } ?: built
                }
            }
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciter = live.carBuildSnapshot(fridayAfternoon).reciters
                .first { r -> r.rewayat.count { it.surahIds.size == 114 } >= 2 }
            val (heardRw, namedRw) = reciter.rewayat.filter { it.surahIds.size == 114 }
            rawEngine.recordListeningHistory(heard(reciter.id, heardRw.id, 1u, 1_000L), incrementPlays = true)

            fun rewayatPlayed(): Set<String?> {
                val list = store.refresh()!!.lists.first { it.id.startsWith("system:") }
                return tapEveryRow(store, executor, bridge, list.id)
                    .flatMap { (_, state) -> state.queue.map { it.rewayahId } }
                    .toSet()
            }

            named = namedRw.id
            assertEquals(setOf<String?>(namedRw.id), rewayatPlayed())
            named = "gone-from-catalog"
            assertEquals(setOf<String?>(heardRw.id), rewayatPlayed())
            store.close()
        }
    }
}
