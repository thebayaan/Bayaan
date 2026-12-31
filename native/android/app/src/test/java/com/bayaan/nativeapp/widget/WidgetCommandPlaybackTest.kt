// @ai-generated
package com.bayaan.nativeapp.widget

import android.app.Application
import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiWidgetAmbientSound
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.media.AmbientAudioBackend
import com.bayaan.nativeapp.media.AmbientAudioMixer
import com.bayaan.nativeapp.media.BayaanPlaybackController
import com.bayaan.nativeapp.media.PlaybackPlace
import com.bayaan.nativeapp.media.PlaybackSessionStore
import com.bayaan.nativeapp.media.PrimaryPlaybackEngine
import com.bayaan.nativeapp.media.TimestampsCdnFetcher
import com.bayaan.nativeapp.ui.adhkar.AdhkarPlaybackCoordinator
import com.bayaan.nativeapp.ui.adhkar.AdhkarSessionRuntime
import com.bayaan.nativeapp.ui.adhkar.RustAdhkarBackend
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File

/** What a tap on a widget plays, checked on the live Rust engine with a fake audio player. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class WidgetCommandPlaybackTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var context: Context

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        context.getSharedPreferences(WidgetStorage.PREFS_NAME, Context.MODE_PRIVATE).edit().clear().commit()
    }

    @Test
    fun tileWithoutAReciterPlaysTheBuiltInDefaultInARewayahThatHasTheSurah() = playbackTest {
        // Mishary's first catalogue rewayah has six surahs: 12 is one of them, 18 is not.
        for (surah in listOf(18, 12)) {
            assertTrue(execute(playTrack(surah, reciterId = null, rewayatId = null)))
            val track = requireNotNull(controller.uiState.value.currentTrack)
            assertEquals(surah, track.surah)
            assertEquals(MISHARY, track.reciterId)
            assertEquals(MISHARY_HAFS, track.rewayahId)
            assertTrue(track.url.contains("/0$surah.mp3"))
        }
    }

    @Test
    fun playReciterPlaysTheSurahLastHeardByHim() = playbackTest {
        assertTrue(execute(FfiWidgetCommand.PlayReciter(MISHARY)))
        assertEquals(1, controller.uiState.value.currentTrack?.surah)
        assertEquals(MISHARY_HAFS, controller.uiState.value.currentTrack?.rewayahId)

        recordHistory(surah = 36, positionMs = 60_000L, updatedAtMs = FAR_FUTURE_MS)
        assertTrue(execute(FfiWidgetCommand.PlayReciter(MISHARY)))
        assertEquals(36, controller.uiState.value.currentTrack?.surah)
        assertEquals(1, controller.uiState.value.queue.size)
    }

    @Test
    fun recentSurahResumesWhereItWasLeftWithItsRewayahQueued() = playbackTest {
        recordHistory(surah = 2, positionMs = 4_200_000L)

        assertTrue(execute(playTrack(2, MISHARY, MISHARY_HAFS)))

        val state = controller.uiState.value
        assertEquals(2, state.currentTrack?.surah)
        assertEquals(0, state.queueIndex)
        assertEquals((2..114).toList() + 1, state.queue.map { it.surah })
        assertEquals(4_200_000L, player.seeks.last())
    }

    @Test
    fun surahThatIsUpNextIsJumpedToAndTheQueueIsKept() = playbackTest {
        val queue = listOf(1, 2, 3).map { session.repository.buildSurahTrack(it, MISHARY, MISHARY_HAFS) }
        controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, queue))

        assertTrue(execute(playTrack(3, MISHARY, MISHARY_HAFS)))

        val state = controller.uiState.value
        assertEquals(3, state.currentTrack?.surah)
        assertEquals(2, state.queueIndex)
        assertEquals(listOf(1, 2, 3), state.queue.map { it.surah })
    }

    @Test
    fun ayahStartsAtItsVerseEvenWhenTheTimingsWereNotDownloadedYet() = playbackTest(
        timestamps = {
            (1..286).joinToString(",", "[", "]") { """{"ayah":$it,"timestamp_from":${it * 1_000},"timestamp_to":${(it + 1) * 1_000}}""" }
        },
    ) {
        // The bundled catalogue marks no verse timings, as the live one does, and unlisted ones are not fetched.
        markTimings(MISHARY, MISHARY_HAFS)

        assertTrue(execute(playTrack(2, reciterId = null, rewayatId = null, ayah = 186)))

        assertEquals(2, controller.uiState.value.currentTrack?.surah)
        assertEquals(186_000L, player.seeks.last())
    }

    @Test
    fun ayahPlaysFromTheSurahStartForVerseOneAndWithoutTimings() = playbackTest {
        for (ayah in listOf(1, 186)) {
            assertTrue(execute(playTrack(2, reciterId = null, rewayatId = null, ayah = ayah)))
            assertEquals(2, controller.uiState.value.currentTrack?.surah)
            assertTrue(player.seeks.isEmpty())
        }
    }

    @Test
    fun playAfterTheAppWasClosedPicksUpThePausedTrack() = playbackTest {
        val saved = WidgetNowPlaying(
            track = WidgetTrack(2, "Al-Baqarah", MISHARY, "Mishary Alafasi", MISHARY_HAFS, null, false),
            isPlaying = false,
            positionSec = 120.0,
            durationSec = 7_000.0,
            rate = 1.0,
        )
        // The stored snapshot is already the one of the empty player.
        WidgetEngineGateway.refreshSnapshotFromEngine(context, session.nativeEngine.engine)

        assertTrue(execute(FfiWidgetCommand.SetPlayback(true), savedNowPlaying = saved))

        assertEquals(2, controller.uiState.value.currentTrack?.surah)
        assertEquals(120_000L, player.seeks.last())
        assertTrue(player.isPlaying)
    }

    @Test
    fun tapThatStartsTheAppContinuesTheSavedQueue() {
        for (command in listOf(FfiWidgetCommand.SetPlayback(true), playTrack(3, MISHARY, MISHARY_HAFS))) {
            val restoreReady = CompletableDeferred<Unit>()
            playbackTest(awaitSessionRestoreReady = { restoreReady.await() }) {
                recordHistory(surah = 2, positionMs = 42_000L)
                val queue = listOf(1, 2, 3).map { session.repository.buildSurahTrack(it, MISHARY, MISHARY_HAFS) }
                val store = PlaybackSessionStore(session.repository, Dispatchers.Unconfined)
                store.saveQueue(queue)
                store.savePlace(PlaybackPlace(queue[1].id, index = 1, positionMs = 42_000L, durationMs = 7_000_000L))
                restoreReady.complete(Unit)

                assertTrue(execute(command))

                val state = controller.uiState.value
                assertEquals(listOf(1, 2, 3), state.queue.map { it.surah })
                assertEquals(if (command is FfiWidgetCommand.PlayTrack) 3 else 2, state.currentTrack?.surah)
                assertTrue(player.isPlaying)
                if (command is FfiWidgetCommand.SetPlayback) assertEquals(42_000L, player.currentPositionMs)
            }
        }
    }

    // @ai-start
    /** The restore ends only after the command: what the tap started stays. */
    @Test
    fun tapWhileTheSavedQueueIsStillLoadingKeepsTheTappedRecitation() {
        val restoreReady = CompletableDeferred<Unit>()
        playbackTest(awaitSessionRestoreReady = { restoreReady.await() }) {
            recordHistory(surah = 2, positionMs = 42_000L)
            val queue = listOf(1, 2, 3).map { session.repository.buildSurahTrack(it, MISHARY, MISHARY_HAFS) }
            val store = PlaybackSessionStore(session.repository, Dispatchers.Unconfined)
            store.saveQueue(queue)
            store.savePlace(PlaybackPlace(queue[1].id, index = 1, positionMs = 42_000L, durationMs = 7_000_000L))

            assertTrue(execute(playTrack(36, MISHARY, MISHARY_HAFS)))
            assertEquals(36, controller.uiState.value.currentTrack?.surah)
            restoreReady.complete(Unit)
            runRestore()

            assertEquals(36, controller.uiState.value.currentTrack?.surah)
            assertTrue(player.isPlaying)
        }
    }

    @Test
    fun playWhileTheSavedQueueIsStillLoadingPlaysWhatWasHeardLast() {
        val restoreReady = CompletableDeferred<Unit>()
        playbackTest(awaitSessionRestoreReady = { restoreReady.await() }) {
            recordHistory(surah = 2, positionMs = 42_000L)
            val queue = listOf(1, 2, 3).map { session.repository.buildSurahTrack(it, MISHARY, MISHARY_HAFS) }
            val store = PlaybackSessionStore(session.repository, Dispatchers.Unconfined)
            store.saveQueue(queue)
            store.savePlace(PlaybackPlace(queue[1].id, index = 1, positionMs = 42_000L, durationMs = 7_000_000L))

            assertTrue(execute(FfiWidgetCommand.SetPlayback(true)))
            restoreReady.complete(Unit)
            runRestore()

            assertEquals(2, controller.uiState.value.currentTrack?.surah)
            assertTrue(player.isPlaying)
        }
    }
    // @ai-end

    // @ai-start
    /** In real time: the clock of a test runs ahead while the command works in the background. */
    @Test
    fun adhkarThatStartTheAppKeepTheSavedQueueBehindThem() {
        for (command in listOf(
            FfiWidgetCommand.PlayAdhkar(superId = "morning-adhkar", dhikrId = null),
            FfiWidgetCommand.SetAdhkarPlayback(true),
        )) {
            StagedRustTestHarness.openHydratedSession(
                tempRoot = tempFolder.newFolder(),
                ioDispatcher = Dispatchers.Unconfined,
                seedSampleTranslationsAndTafseer = false,
            ).use { session ->
                runBlocking {
                    session.repository.configureTimestampsCacheDb(
                        File(tempFolder.newFolder(), "timestamps_v5.db").absolutePath,
                    )
                    session.nativeEngine.engine.recordListeningHistory(historyEntry(2, 42_000L), true)
                    val queue = listOf(1, 2, 3).map { session.repository.buildSurahTrack(it, MISHARY, MISHARY_HAFS) }
                    val store = PlaybackSessionStore(session.repository, Dispatchers.Unconfined)
                    store.saveQueue(queue)
                    store.savePlace(PlaybackPlace(queue[1].id, index = 1, positionMs = 42_000L, durationMs = 7_000_000L))
                    val scope = CoroutineScope(coroutineContext + SupervisorJob())
                    val controller = BayaanPlaybackController(
                        repository = session.repository,
                        primaryEngine = FakePlayer(),
                        ambientMixer = AmbientAudioMixer(FakeAmbient, scope, fadeDurationMs = 0L),
                        scope = scope,
                        audioFocusCoordinator = NoOpAudioFocusCoordinator(),
                        ioDispatcher = Dispatchers.Unconfined,
                        // Reading the saved queue takes longer than the adhkar need to start.
                        awaitSessionRestoreReady = { delay(1_000L) },
                    )
                    val coordinator = AdhkarSessionRuntime.forBridge(
                        playerBridge = controller,
                        backend = RustAdhkarBackend(session.nativeEngine.engine),
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                    try {
                        assertTrue(
                            NativeBayaanWidgetCommandDispatcher.executeCommand(
                                context = context,
                                command = command,
                                controller = controller,
                                repository = session.repository,
                                engine = session.nativeEngine.engine,
                            ),
                        )
                        assertEquals(AudioSourceKind.ADHKAR, controller.uiState.value.activeSource)
                        controller.awaitRestoredSession()
                        val behind = session.repository.audioQueueSnapshot(AudioSourceKind.MAIN)
                        assertEquals(listOf(1, 2, 3), behind.tracks.map { it.surah?.toInt() })
                        assertEquals(1, behind.currentIndex.toInt())
                    } finally {
                        coordinator.close()
                        scope.cancel()
                    }
                }
            }
        }
    }
    // @ai-end

    @Test
    fun adhkarListPlaysEachRecordingOnce() = playbackTest {
        assertTrue(execute(FfiWidgetCommand.PlayAdhkar(superId = "morning-adhkar", dhikrId = null)))
        assertEquals(1.toUShort(), controller.uiState.value.adhkarSession?.repeatCount)
    }

    @Test
    fun playOnAQuranWidgetResumesTheSurahAfterAdhkar() = playbackTest {
        val queue = listOf(1, 2).map { session.repository.buildSurahTrack(it, MISHARY, MISHARY_HAFS) }
        controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, queue, startIndex = 1))
        controller.dispatchSuspending(AudioCommand.SeekTo(90_000L))
        controller.dispatchSuspending(AudioCommand.Pause)
        assertTrue(execute(FfiWidgetCommand.PlayAdhkar(superId = "morning-adhkar", dhikrId = null)))
        controller.dispatchSuspending(AudioCommand.SeekTo(5_000L))

        // Pause belongs to the recitation, which is paused already.
        assertTrue(execute(FfiWidgetCommand.SetPlayback(false)))
        assertEquals(AudioSourceKind.ADHKAR, controller.uiState.value.activeSource)
        assertTrue(player.isPlaying)

        assertTrue(execute(FfiWidgetCommand.SetPlayback(true)))
        assertEquals(AudioSourceKind.MAIN, controller.uiState.value.activeSource)
        assertEquals(2, controller.uiState.value.currentTrack?.surah)
        assertEquals(90_000L, player.currentPositionMs)
        assertTrue(player.isPlaying)

        // And the Adhkar widget's Pause leaves the recitation alone.
        assertTrue(execute(FfiWidgetCommand.SetAdhkarPlayback(false)))
        assertTrue(player.isPlaying)
    }

    @Test
    fun listenOnTheAdhkarWidgetGoesOnWhereItWasPaused() = playbackTest {
        val dhikrId = playableDhikrIds("morning-adhkar")[1]
        assertTrue(execute(FfiWidgetCommand.PlayAdhkar("morning-adhkar", dhikrId)))
        assertEquals("adhkar:$dhikrId", controller.uiState.value.currentTrack?.id)
        controller.dispatchSuspending(AudioCommand.SeekTo(5_000L))

        assertTrue(execute(FfiWidgetCommand.SetAdhkarPlayback(false)))
        assertFalse(player.isPlaying)

        assertTrue(execute(FfiWidgetCommand.PlayAdhkar("morning-adhkar", dhikrId)))
        assertTrue(player.isPlaying)
        assertEquals("adhkar:$dhikrId", controller.uiState.value.currentTrack?.id)
        assertEquals(5_000L, player.currentPositionMs)
    }

    @Test
    fun adhkarStartedFromAWidgetBecomeTheSessionTheAppShows() = playbackTest {
        assertTrue(execute(FfiWidgetCommand.PlayAdhkar("evening-adhkar", null)))
        assertTrue(execute(FfiWidgetCommand.SetAdhkarPlayback(false)))

        val dhikrId = playableDhikrIds("morning-adhkar")[1]
        assertTrue(execute(FfiWidgetCommand.PlayAdhkar("morning-adhkar", dhikrId)))

        val shown = requireNotNull(adhkarCoordinator.session.value)
        assertEquals("morning-adhkar", shown.listId)
        assertEquals(dhikrId, shown.items[shown.index.toInt()].dhikrId)
        assertEquals("morning-adhkar", controller.uiState.value.adhkarSession?.categoryId)
        assertEquals("adhkar:$dhikrId", controller.uiState.value.currentTrack?.id)
    }

    @Test
    fun reciterThatLeftTheCatalogueKeepsTheQueueAndBedtimeUsesTheDefaultOne() = playbackTest {
        val queue = listOf(1, 2).map { session.repository.buildSurahTrack(it, MISHARY, MISHARY_HAFS) }
        controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, queue))
        assertTrue(execute(playTrack(18, reciterId = "gone", rewayatId = null)))
        assertEquals(listOf(1, 2), controller.uiState.value.queue.map { it.surah })

        controller.dispatchSuspending(AudioCommand.SetAmbient(AmbientSound.OCEAN, enabled = true, volume = 0.1f))
        assertTrue(
            execute(
                FfiWidgetCommand.StartBedtime(
                    surahId = 67.toUShort(),
                    reciterId = "gone",
                    sleepMinutes = 30u,
                    ambient = FfiWidgetAmbientSound.RAIN,
                ),
            ),
        )
        val state = controller.uiState.value
        assertEquals(67, state.currentTrack?.surah)
        assertEquals(MISHARY, state.currentTrack?.reciterId)
        assertEquals(AmbientSound.RAIN, state.ambient.sound)
        assertEquals(0.1f, state.ambient.volume, 0.001f)
    }

    @Test
    fun playlistPlaysInTheOrderOfItsTilesFromTheTappedOne() = playbackTest {
        val engine = session.nativeEngine.engine
        engine.createPlaylist(FfiUserPlaylist("pl", "Mine", null, "#1F9D6B", 1L, 1L, 0u))
        listOf(1, 2, 3).forEachIndexed { index, surah ->
            engine.addPlaylistTrack(
                FfiPlaylistTrack(
                    id = "item-$surah",
                    playlistId = "pl",
                    surahNumber = surah.toUShort(),
                    reciterId = MISHARY,
                    rewayatId = MISHARY_HAFS,
                    userRecitationId = null,
                    orderIndex = index.toUInt(),
                    addedAtMs = 10L + index,
                ),
            )
        }
        suspend fun surahsFrom(itemId: String?): List<Int?> {
            val (tracks, start) = NativeBayaanWidgetCommandDispatcher
                .resolvePlaylistTracks(context, "pl", itemId, session.repository, engine)
            assertEquals(0, start)
            return tracks.map { it.surah }
        }
        assertEquals(listOf(1, 2, 3), surahsFrom(null))
        assertEquals(listOf(2, 3, 1), surahsFrom("item-2"))
    }

    private fun Harness.markTimings(reciterId: String, rewayatId: String) {
        val catalogue = JSONArray(File(session.assetsDir, "data/reciters-fallback.json").readText())
        val reciter = (0 until catalogue.length()).map(catalogue::getJSONObject).first { it.getString("id") == reciterId }
        val rewayat = reciter.getJSONArray("rewayat")
        (0 until rewayat.length()).map(rewayat::getJSONObject).first { it.getString("id") == rewayatId }
            .put("has_timestamps", true)
        session.nativeEngine.engine.loadRecitersJson(JSONArray().put(reciter).toString())
    }

    private fun playTrack(surah: Int, reciterId: String?, rewayatId: String?, ayah: Int? = null) =
        FfiWidgetCommand.PlayTrack(
            surahId = surah.toUShort(),
            reciterId = reciterId,
            rewayatId = rewayatId,
            ayah = ayah?.toUShort(),
        )

    private fun playbackTest(
        timestamps: () -> String? = { null },
        awaitSessionRestoreReady: (suspend () -> Unit)? = null,
        body: suspend Harness.() -> Unit,
    ) = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            session.repository.configureTimestampsCacheDb(
                File(tempFolder.newFolder(), "timestamps_v5.db").absolutePath,
            )
            val player = FakePlayer()
            val controller = BayaanPlaybackController(
                repository = session.repository,
                primaryEngine = player,
                ambientMixer = AmbientAudioMixer(FakeAmbient, backgroundScope, fadeDurationMs = 0L),
                scope = backgroundScope,
                audioFocusCoordinator = NoOpAudioFocusCoordinator(),
                timestampsCdnFetcher = TimestampsCdnFetcher { timestamps() },
                ioDispatcher = Dispatchers.Unconfined,
                awaitSessionRestoreReady = awaitSessionRestoreReady,
            )
            val coordinator = AdhkarSessionRuntime.forBridge(
                playerBridge = controller,
                backend = RustAdhkarBackend(session.nativeEngine.engine),
                ioDispatcher = Dispatchers.Unconfined,
            )
            try {
                Harness(this, session, controller, player, coordinator).body()
            } finally {
                coordinator.close()
            }
        }
    }

    private inner class Harness(
        private val scope: TestScope,
        val session: StagedRustSession,
        val controller: BayaanPlaybackController,
        val player: FakePlayer,
        val adhkarCoordinator: AdhkarPlaybackCoordinator,
    ) {
        fun playableDhikrIds(superId: String): List<String> =
            session.nativeEngine.engine.adhkarBuildPlayAllQueueForSuperCategory(superId)
                .items.filter { it.playable }.map { it.dhikrId }

        suspend fun execute(command: FfiWidgetCommand, savedNowPlaying: WidgetNowPlaying? = null): Boolean {
            val handled = NativeBayaanWidgetCommandDispatcher.executeCommand(
                context = context,
                command = command,
                controller = controller,
                repository = session.repository,
                engine = session.nativeEngine.engine,
                savedNowPlaying = savedNowPlaying,
            )
            scope.runCurrent()
            return handled
        }

        fun runRestore() = scope.runCurrent()

        fun recordHistory(surah: Int, positionMs: Long, updatedAtMs: Long = 1_000L) {
            session.nativeEngine.engine.recordListeningHistory(historyEntry(surah, positionMs, updatedAtMs), true)
        }
    }

    private fun historyEntry(surah: Int, positionMs: Long, updatedAtMs: Long = 1_000L) = FfiListeningHistoryEntry(
        id = "$MISHARY:$MISHARY_HAFS:$surah",
        reciterId = MISHARY,
        rewayatId = MISHARY_HAFS,
        surahNumber = surah.toUShort(),
        positionMs = positionMs.toULong(),
        durationMs = 7_000_000uL,
        isUserUpload = false,
        userRecitationId = null,
        titleOverride = null,
        artistOverride = null,
        playCount = 1u,
        updatedAtMs = updatedAtMs,
    )

    private class FakePlayer : PrimaryPlaybackEngine {
        val seeks = mutableListOf<Long>()
        override var currentPositionMs: Long = 0L
            private set
        override val durationMs: Long = 7_200_000L
        override var isPlaying: Boolean = false
            private set

        override fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean) {
            currentPositionMs = startPositionMs
            isPlaying = autoPlay
        }

        override fun pause() {
            isPlaying = false
        }

        override fun resume() {
            isPlaying = true
        }

        override fun seekTo(positionMs: Long) {
            seeks += positionMs
            currentPositionMs = positionMs
        }

        override fun stop() {
            isPlaying = false
        }

        override fun setPlaybackRate(rate: Float) = Unit
        override fun setListener(listener: PrimaryPlaybackEngine.Listener?) = Unit
        override fun release() = Unit
    }

    private object FakeAmbient : AmbientAudioBackend {
        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) = Unit
        override fun setVolume(volume: Float) = Unit
        override fun pause() = Unit
        override fun resume() = Unit
        override fun stop() = Unit
        override fun release() = Unit
    }

    private companion object {
        const val MISHARY = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"
        const val MISHARY_HAFS = "5af2e1f8-8da2-47b1-adb4-ac0f2e33c246"
        const val FAR_FUTURE_MS = 4_000_000_000_000L
    }
}
