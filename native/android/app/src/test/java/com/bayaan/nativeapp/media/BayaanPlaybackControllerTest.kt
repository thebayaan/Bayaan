package com.bayaan.nativeapp.media

import androidx.media3.common.Player
import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAmbientSoundId
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiTimingSetClass
import com.bayaan.core.ffi.FfiWordTimingSegment
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioEffect
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Comprehensive live host-JNI test suite executing [BayaanPlaybackController],
 * [AmbientAudioMixer], [RemoteCapabilitiesMapper], and [BayaanMediaTree] directly
 * against M4 `libbayaan_ffi.so` (`UnifiedAudioState`, `MushafPlaybackController`,
 * `RepeatStudioController`, `TimingNumberingService`, `TimestampsDb`, `SleepTimer`,
 * and single-sound Ambient mixer).
 *
 * Strictly zero duplicated Kotlin audio arbiter — every transition originates in Rust.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class BayaanPlaybackControllerTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    // ── 1. Rust AudioEffect Dispatch ──────────────────────────────────────────

    @Test
    fun executeEffectsDispatchesEveryEffectAccurately() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            val caps = RemoteCapabilities(
                canPlay = true,
                canPause = true,
                canSeek = true,
                canSkipNext = true,
                canSkipPrevious = false,
                canStop = true,
            )
            val metadata = LockScreenMetadata(
                source = AudioSourceKind.MAIN,
                title = track.title,
                artist = track.artist,
                album = track.subtitle,
                artworkUrl = track.artworkUrl,
                durationMs = 45_000L,
                positionMs = 1_500L,
                isPlaying = true,
                playbackRate = 1.25f,
                canSkipNext = true,
                canSkipPrevious = false,
            )

            harness.controller.executeEffects(
                listOf(
                    AudioEffect.LoadAndPlay(
                        track = track,
                        startPositionMs = 1_500L,
                        autoPlay = true,
                        playbackRate = 1.25f,
                    ),
                    AudioEffect.SetPlaybackRate(1.5f),
                    AudioEffect.UpdateLockScreen(metadata = metadata, capabilities = caps),
                    AudioEffect.SetAmbientVolume(sound = AmbientSound.RAIN, volume = 0.50f, enabled = true),
                    AudioEffect.SeekToMs(8_000L),
                    AudioEffect.Pause,
                    AudioEffect.Resume,
                    AudioEffect.Stop,
                    AudioEffect.ClearLockScreen,
                ),
            )

            assertEquals(listOf(track.id), harness.engine.loadedTrackIds)
            assertEquals(listOf(1_500L), harness.engine.loadedStartPositions)
            assertEquals(1.5f, harness.engine.playbackRate, 0.001f)
            assertEquals(listOf(8_000L), harness.engine.seeks)
            assertEquals(1, harness.engine.pauseCount)
            assertEquals(1, harness.engine.resumeCount)
            assertEquals(1, harness.engine.stopCount)
            assertEquals(1, harness.lockScreen.updates.size)
            assertEquals(metadata, harness.lockScreen.updates.first().metadata)
            assertEquals(caps, harness.lockScreen.updates.first().capabilities)
            assertEquals(1, harness.lockScreen.clearCount)
            assertEquals(AmbientSound.RAIN.assetUri, harness.ambientBackend.lastLoadedUri)
            assertFalse(harness.ambientMixer.hasMediaSession)
            assertFalse(harness.ambientMixer.requestsAudioFocus)
        }
    }

    // ── 2. Live UnifiedAudioState Transport, Queue & SeekBy Accumulation ──────

    @Test
    fun unifiedAudioStateExecutesQueueTransportRateRepeatAndSeekByAccumulation() = runTest {
        TestBayaanRepository().use { repo ->
            var fakeNowMs = 10_000L
            val harness = createControllerHarness(repo = repo, clockMs = { fakeNowMs })
            val tracks = listOf(
                sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN, durationMs = 60_000L),
                sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 120_000L),
                sampleSurahTrack(surah = 3, source = AudioSourceKind.MAIN, durationMs = 90_000L),
            )

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, tracks, startIndex = 0, autoPlay = true),
            )
            runCurrent()

            assertEquals(AudioSourceKind.MAIN, harness.controller.uiState.value.activeSource)
            assertEquals(FfiAudioChannel.MAIN, harness.controller.uiState.value.activeChannel)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertEquals(AudioSessionMode.PLAYBACK, harness.focusCoordinator.currentMode.value)
            assertEquals(3, harness.controller.uiState.value.queue.size)
            assertEquals(0, harness.controller.uiState.value.queueIndex)
            assertTrue(harness.controller.uiState.value.capabilities.canSkipNext)
            assertFalse(harness.controller.uiState.value.capabilities.canSkipPrevious)
            assertTrue(harness.controller.uiState.value.transitionSeq > 0L)

            // SeekBy accumulates rapid +15s taps within the 3,000 ms window (10s -> 25s -> 40s)
            harness.engine.simulatedPositionMs = 10_000L
            harness.controller.dispatchSuspending(AudioCommand.SeekBy(+15_000L))
            fakeNowMs += 400L
            harness.controller.dispatchSuspending(AudioCommand.SeekBy(+15_000L))
            assertEquals(listOf(25_000L, 40_000L), harness.engine.seeks)
            assertEquals(40_000L, harness.controller.uiState.value.positionMs)

            // Pause / SetRate / CycleRepeatMode preserve playback position
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertEquals(40_000L, harness.controller.uiState.value.positionMs)

            harness.controller.dispatchSuspending(AudioCommand.SetRate(1.5f))
            assertEquals(1.5f, harness.controller.uiState.value.playbackRate, 0.001f)
            assertEquals(1.5f, harness.engine.playbackRate, 0.001f)

            harness.controller.dispatchSuspending(AudioCommand.CycleRepeatMode)
            assertEquals(RepeatMode.ALL, harness.controller.uiState.value.repeatMode)
            harness.controller.dispatchSuspending(AudioCommand.CycleRepeatMode)
            assertEquals(RepeatMode.ONE, harness.controller.uiState.value.repeatMode)
            harness.controller.dispatchSuspending(AudioCommand.CycleRepeatMode)
            assertEquals(RepeatMode.OFF, harness.controller.uiState.value.repeatMode)

            // Queue reorder keeps current track pinned, ClearUpNext trims upcoming items
            harness.controller.dispatchSuspending(AudioCommand.MoveQueueItem(fromIndex = 0, toIndex = 1))
            assertEquals(1, harness.controller.uiState.value.queueIndex)
            assertEquals(tracks[0].id, harness.controller.uiState.value.queue[1].id)

            harness.controller.dispatchSuspending(AudioCommand.ClearUpNext(AudioSourceKind.MAIN))
            assertEquals(2, harness.controller.uiState.value.queue.size)
            assertEquals(1, harness.controller.uiState.value.queueIndex)

            // Resume restores PLAYING at preserved position
            harness.controller.dispatchSuspending(AudioCommand.Play)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
        }
    }

    // @ai-start
    @Test
    fun playMushafFromVerseStartsAtTheTappedVerseInsteadOfTheSurahStart() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("play_from_verse_session"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository
            val rewayah = repo.getReciters()
                .flatMap { it.rewayat }
                .first { it.rewayahId == RewayahId.HAFS && 2 in it.surahList }
            val timestampsDbFile = File(tempFolder.newFolder("play_from_verse"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(timestampsDbFile.absolutePath)
            val surah2Json = buildSurahTimestampsJson(verseCount = 286, firstAyahStartMs = 1_000L, ayahStepMs = 1_000L)
            assertEquals(286, repo.timestampsCacheSurahJson(rewayah.id, 2, surah2Json, "r2"))
            val harness = createControllerHarness(repo = repo)

            harness.controller.dispatchSuspending(
                AudioCommand.PlayMushafFromVerse(
                    start = VerseKey(2, 255),
                    rangeStart = VerseKey(2, 255),
                    rangeEnd = VerseKey(2, 256),
                    verseRepeat = 3,
                    rangeRepeat = 0,
                    reciterId = rewayah.reciterId,
                    rewayatId = rewayah.id,
                ),
            )
            runCurrent()

            val state = harness.controller.uiState.value
            assertEquals(FfiAudioChannel.MUSHAF, state.activeChannel)
            assertEquals(rewayah.id, state.mushafState?.rewayatId)
            assertEquals(VerseKey(2, 255), state.activeVerseKey)
            val startedAtMs = harness.engine.seeks.lastOrNull() ?: harness.engine.loadedStartPositions.last()
            assertEquals(255_000L, startedAtMs)
        }
    }
    // @ai-end

    // ── 3. #503 Channel Handover (Main <-> Adhkar <-> Mushaf) ─────────────────

    @Test
    fun channelHandoverMainToAdhkarToMushafNeverFlashesSuspendedMainOnLockScreen() = runTest {
        TestBayaanRepository().use { repo ->
            // Seed cached Surah 2 timestamps so LoadSurahAudio(autoPlay = true) arrives in the SAME
            // Rust transition batch as Coordinator(Pause(MAIN/ADHKAR)) (R1-BLOCKER-1 regression check!).
            val timestampsDbFile = File(tempFolder.newFolder("handover_ts"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(timestampsDbFile.absolutePath)
            val surah2Json = buildSurahTimestampsJson(verseCount = 286, firstAyahStartMs = 1_000L, ayahStepMs = 1_000L)
            assertEquals(286, repo.timestampsCacheSurahJson("alafasy-hafs", 2, surah2Json, "r2"))

            val harness = createControllerHarness(repo = repo)
            val mainTrack = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            val adhkarItems = listOf(
                FfiAdhkarItemSpec(sampleAdhkarTrack("dhikr-1", "Ayat al-Kursi").toFfi(), repeatCount = 1u),
                FfiAdhkarItemSpec(sampleAdhkarTrack("dhikr-2", "Sayyid al-Istighfar").toFfi(), repeatCount = 1u),
            )
            val cachedMushafRequest = FfiMushafPlaybackRequest(
                rewayatId = "alafasy-hafs",
                reciterName = "Mishary Alafasy",
                serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
                surah = 2u,
                startAyah = 1u,
                rangeStartSurah = null,
                rangeStartAyah = null,
                rangeEndSurah = null,
                rangeEndAyah = null,
                verseRepeat = 1u,
                rangeRepeat = 1u,
                rate = 1.0f,
                reciterRewayahName = "Hafs A'n Assem",
                mushafRewayah = RewayahId.HAFS.toFfi(),
                reciterId = "alafasy",
            )

            // 1. Start Main -> direct handover Main -> cached Mushaf MUST play immediately (R1-BLOCKER-1)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), autoPlay = true),
            )
            runCurrent()
            assertEquals(FfiAudioChannel.MAIN, harness.controller.uiState.value.activeChannel)
            assertTrue(harness.engine.isPlaying)

            harness.controller.dispatchSuspending(AudioCommand.StartMushafPlayback(cachedMushafRequest))
            runCurrent()
            assertEquals(FfiAudioChannel.MUSHAF, harness.controller.uiState.value.activeChannel)
            assertEquals(AudioSourceKind.MUSHAF, harness.controller.uiState.value.activeSource)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue("Main -> cached Mushaf handover must start ExoPlayer playing", harness.engine.isPlaying)
            assertTrue("Main -> cached Mushaf handover must set wantsToPlay=true", harness.engine.wantsToPlay)
            assertEquals(false, harness.controller.uiState.value.mushafState?.paused)

            // 2. Switch to Adhkar Play-All (Main remains suspended)
            harness.controller.dispatchSuspending(
                AudioCommand.StartAdhkarSession(
                    categoryId = "morning",
                    categoryTitle = "Morning Adhkar",
                    items = adhkarItems,
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            runCurrent()
            assertEquals(FfiAudioChannel.ADHKAR, harness.controller.uiState.value.activeChannel)
            assertEquals(
                AdhkarTrackControls(previous = false, next = true),
                harness.controller.uiState.value.adhkarTrackControls,
            )

            harness.lockScreen.clearRecordedHistory()

            // 3. Switch directly from Adhkar -> cached Mushaf (#503 invariant + R1-BLOCKER-1)
            harness.controller.dispatchSuspending(AudioCommand.StartMushafPlayback(cachedMushafRequest))
            runCurrent()

            assertEquals(FfiAudioChannel.MUSHAF, harness.controller.uiState.value.activeChannel)
            assertEquals(AudioSourceKind.MUSHAF, harness.controller.uiState.value.activeSource)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue("Adhkar -> cached Mushaf handover must start ExoPlayer playing", harness.engine.isPlaying)
            assertTrue("Adhkar -> cached Mushaf handover must set wantsToPlay=true", harness.engine.wantsToPlay)
            assertNotNull(harness.controller.uiState.value.mushafState)
            assertTrue(
                "Suspended Main must NEVER flash on lock screen during Adhkar -> Mushaf handoff",
                harness.lockScreen.updates.none { it.metadata.source == AudioSourceKind.MAIN },
            )
            assertEquals(0, harness.lockScreen.clearCount)
            assertTrue(
                "Expected Mushaf lock-screen update",
                harness.lockScreen.updates.any { it.metadata.source == AudioSourceKind.MUSHAF },
            )

            // 4. Stopping Mushaf restores suspended Main cleanly
            harness.controller.dispatchSuspending(AudioCommand.MushafStop)
            runCurrent()
            assertNull(harness.controller.uiState.value.mushafState)
            assertEquals(FfiAudioChannel.MAIN, harness.controller.uiState.value.activeChannel)
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)

            // 5. Resuming Main after Mushaf stopped reloads Main onto the single shared ExoPlayer
            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            assertEquals(FfiAudioChannel.MAIN, harness.controller.uiState.value.activeChannel)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue("Resuming Main after MushafStop must play on shared ExoPlayer", harness.engine.isPlaying)
            assertEquals(
                "Resuming Main after MushafStop must reload Main track onto shared ExoPlayer",
                mainTrack.id,
                harness.engine.loadedTrackIds.last(),
            )
        }
    }

    @Test
    fun pausedCrossSurahMushafCueDoesNotStealLockScreenAndFailedMushafLoadRestoresMainWithDebouncedNotice() = runTest {
        TestBayaanRepository().use { repo ->
            var fakeNowMs = 100_000L
            val harness = createControllerHarness(
                repo = repo,
                autoReadyOnLoad = false,
                clockMs = { fakeNowMs },
            )

            val mainTrack = sampleSurahTrack(surah = 18, source = AudioSourceKind.MAIN)
            val cuedMushafTrack = sampleSurahTrack(surah = 19, source = AudioSourceKind.MUSHAF)

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), autoPlay = true),
            )
            harness.engine.emitTrackReady(45_000L)
            runCurrent()
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)

            harness.lockScreen.clearRecordedHistory()

            // Paused Mushaf cue while Main is playing must NOT steal lock-screen ownership OR stop/overwrite shared ExoPlayer (R1-BLOCKER-3)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(cuedMushafTrack), autoPlay = false),
            )
            runCurrent()
            assertEquals(AudioSourceKind.MAIN, harness.controller.uiState.value.activeSource)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue("Paused non-active cue must NOT stop active Main playback", harness.engine.isPlaying)
            assertTrue("Paused non-active cue must NOT clear wantsToPlay on active Main", harness.engine.wantsToPlay)
            assertEquals(
                "Paused non-active cue must NOT overwrite loaded track on shared ExoPlayer",
                listOf(mainTrack.id),
                harness.engine.loadedTrackIds,
            )
            assertEquals(0, harness.engine.stopCount)
            assertTrue("Paused cue must not overwrite Main lock screen", harness.lockScreen.updates.isEmpty())

            // Stopping/clearing background Mushaf channel while Main plays must NOT stop active shared ExoPlayer (R1-BLOCKER-3)
            harness.controller.dispatchSuspending(AudioCommand.ClearQueue(AudioSourceKind.MUSHAF))
            runCurrent()
            assertEquals(AudioSourceKind.MAIN, harness.controller.uiState.value.activeSource)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue("Background channel ClearQueue/Stop must NOT stop active Main playback", harness.engine.isPlaying)
            assertEquals(0, harness.engine.stopCount)

            // Activate Mushaf (autoPlay loading) and simulate load failure -> stops failing Mushaf + restores paused Main + failure notice
            harness.engine.simulatedPositionMs = 14_250L
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(cuedMushafTrack), autoPlay = true),
            )
            runCurrent()
            assertEquals(AudioSourceKind.MUSHAF, harness.controller.uiState.value.activeSource)
            assertEquals(PlaybackStatus.LOADING, harness.controller.uiState.value.status)

            harness.engine.emitError("HTTP 503 stream unavailable")
            runCurrent()

            assertEquals(AudioSourceKind.MAIN, harness.controller.uiState.value.activeSource)
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertEquals("Failing Mushaf load must stop the outgoing Mushaf channel on ExoPlayer", 1, harness.engine.stopCount)
            assertEquals(1, harness.controller.uiState.value.playbackFailureCount)
            assertEquals(
                FfiAudioNoticeKind.PLAYBACK_FAILURE,
                harness.controller.uiState.value.playbackFailureNotice?.kind,
            )

            // Burst failure within 4,000 ms is strictly debounced (count stays 1)
            fakeNowMs += 1_500L
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(cuedMushafTrack), autoPlay = true),
            )
            harness.engine.emitError("HTTP 503 retry burst")
            runCurrent()
            assertEquals(1, harness.controller.uiState.value.playbackFailureCount)

            // Failure after >= 4,000 ms surfaces cleanly (count increments to 2)
            fakeNowMs += 4_100L
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(cuedMushafTrack), autoPlay = true),
            )
            harness.engine.emitError("HTTP 503 after window")
            runCurrent()
            assertEquals(2, harness.controller.uiState.value.playbackFailureCount)
        }
    }

    // ── 4. Adhkar Play-All vs Single-Dhikr Capabilities (RN #468) ────────────

    @Test
    fun adhkarPlayAllExposesDynamicNextPrevAndSingleDhikrSuppressesThem() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val morningItems = listOf(
                FfiAdhkarItemSpec(sampleAdhkarTrack("dhikr-1", "Ayat al-Kursi").toFfi(), repeatCount = 1u),
                FfiAdhkarItemSpec(sampleAdhkarTrack("dhikr-2", "Sayyid al-Istighfar").toFfi(), repeatCount = 1u),
                FfiAdhkarItemSpec(sampleAdhkarTrack("dhikr-3", "SubhanAllah").toFfi(), repeatCount = 1u),
            )

            // Play-All: index 0 -> next=true, previous=false
            harness.controller.dispatchSuspending(
                AudioCommand.StartAdhkarSession(
                    categoryId = "morning",
                    categoryTitle = "Morning Adhkar",
                    items = morningItems,
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            runCurrent()
            assertEquals(AdhkarTrackControls(previous = false, next = true), harness.controller.uiState.value.adhkarTrackControls)
            val baseIds = setOf(Player.COMMAND_GET_METADATA)
            val firstCmds = RemoteCapabilitiesMapper.mergeCommandIds(
                baseCommandIds = baseIds,
                capabilities = harness.controller.uiState.value.capabilities,
                activeChannel = FfiAudioChannel.ADHKAR,
                adhkarTrackControls = harness.controller.uiState.value.adhkarTrackControls,
            )
            assertTrue(Player.COMMAND_SEEK_TO_NEXT in firstCmds)
            assertFalse(Player.COMMAND_SEEK_TO_PREVIOUS in firstCmds)
            assertFalse(Player.COMMAND_SEEK_FORWARD in firstCmds)

            // SkipNext -> index 1 -> both previous & next enabled
            harness.controller.dispatchSuspending(AudioCommand.SkipNext)
            runCurrent()
            assertEquals(1, harness.controller.uiState.value.queueIndex)
            assertEquals(AdhkarTrackControls(previous = true, next = true), harness.controller.uiState.value.adhkarTrackControls)

            // SkipNext -> index 2 -> previous=true, next=false
            harness.controller.dispatchSuspending(AudioCommand.SkipNext)
            runCurrent()
            assertEquals(2, harness.controller.uiState.value.queueIndex)
            assertEquals(AdhkarTrackControls(previous = true, next = false), harness.controller.uiState.value.adhkarTrackControls)

            // Single-dhikr session -> adhkarTrackControls == null -> suppresses BOTH Next & Prev
            harness.controller.dispatchSuspending(
                AudioCommand.StartAdhkarSession(
                    categoryId = "single",
                    categoryTitle = "Single Dhikr",
                    items = listOf(morningItems.first()),
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            runCurrent()
            assertNull(harness.controller.uiState.value.adhkarTrackControls)
            val singleCmds = RemoteCapabilitiesMapper.mergeCommandIds(
                baseCommandIds = baseIds,
                capabilities = harness.controller.uiState.value.capabilities,
                activeChannel = FfiAudioChannel.ADHKAR,
                adhkarTrackControls = harness.controller.uiState.value.adhkarTrackControls,
            )
            assertTrue(Player.COMMAND_PLAY_PAUSE in singleCmds)
            assertFalse(Player.COMMAND_SEEK_TO_NEXT in singleCmds)
            assertFalse(Player.COMMAND_SEEK_TO_PREVIOUS in singleCmds)
        }
    }

    // ── 5. Live TimingNumberingService & Offline Cross-Surah timestamps_v5.db ─

    @Test
    fun timingNumberingAndOfflineCrossSurahTimestampsLookupWorksWithoutNetwork() = runTest {
        TestBayaanRepository().use { repo ->
            val timestampsDbFile = File(tempFolder.newFolder("ts_cache"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(timestampsDbFile.absolutePath)

            val rewayatId = "alafasy-hafs-offline"
            val surah1Json = """
                [
                  {"ayah": 1, "timestamp_from": 0, "timestamp_to": 4200},
                  {"ayah": 2, "timestamp_from": 4200, "timestamp_to": 8600},
                  {"ayah": 3, "timestamp_from": 8600, "timestamp_to": 12400},
                  {"ayah": 4, "timestamp_from": 12400, "timestamp_to": 16000},
                  {"ayah": 5, "timestamp_from": 16000, "timestamp_to": 20500},
                  {"ayah": 6, "timestamp_from": 20500, "timestamp_to": 24800},
                  {"ayah": 7, "timestamp_from": 24800, "timestamp_to": 32000}
                ]
            """.trimIndent()
            // Surah 2 with Basmala intro (ayah 1 starts at 4_500 ms -> 0..4_499 ms is Basmala intro)
            val surah2Json = buildSurahTimestampsJson(
                verseCount = 286,
                firstAyahStartMs = 4_500L,
                ayahStepMs = 2_000L,
            )

            assertEquals(7, repo.timestampsCacheSurahJson(rewayatId, 1, surah1Json, "r2"))
            assertEquals(286, repo.timestampsCacheSurahJson(rewayatId, 2, surah2Json, "r2"))

            assertTrue(repo.timestampsIsSurahCachedLocally(rewayatId, 1))
            assertTrue(repo.timestampsIsSurahFreshLocally(rewayatId, 1))
            assertTrue(repo.timestampsIsSurahCachedLocally(rewayatId, 2))
            assertTrue(repo.timestampsIsSurahFreshLocally(rewayatId, 2))

            // Offline CDN fetcher tracks invocation count — must remain ZERO for locally cached surahs!
            var cdnFetchCalls = 0
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher {
                    cdnFetchCalls++
                    null
                },
            )

            val surah2Track = sampleSurahTrack(
                surah = 2,
                source = AudioSourceKind.MAIN,
                rewayahId = rewayatId,
                durationMs = 600_000L,
            )
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(surah2Track), autoPlay = true),
            )
            runCurrent()

            // Explicit offline load across Surah 2 & Surah 1 must never hit CDN
            harness.controller.loadLiveTimestamps(
                rewayatId = rewayatId,
                surah = 2,
                reciterRewayahName = "Hafs A'n Assem",
                mushafRewayah = RewayahId.HAFS,
            )
            assertEquals("Fresh local timestamps_v5.db must not hit CDN", 0, cdnFetchCalls)
            assertTrue(harness.controller.uiState.value.isFollowAlongAvailable)
            assertEquals(FfiTimingNumberingMode.HAFS, harness.controller.uiState.value.timingNumberingMode)

            // Position 1_200 ms is inside Surah 2 Basmala intro (before 4_500 ms)
            harness.engine.simulatedPositionMs = 1_200L
            harness.controller.syncPositionNow()
            assertTrue("Expected Basmala intro before 2:1 start", harness.controller.uiState.value.isInBasmalaIntro)

            // Position 5_000 ms is inside Ayah 2:1 (4_500..6_500 ms) + word segment lookup
            harness.controller.setWordTimings(
                mapOf(
                    "2:1" to listOf(
                        FfiWordTimingSegment(wordPosition = 1u, timestampFromMs = 4_500uL, timestampToMs = 5_500uL),
                        FfiWordTimingSegment(wordPosition = 2u, timestampFromMs = 5_500uL, timestampToMs = 6_500uL),
                    ),
                ),
            )
            harness.engine.simulatedPositionMs = 5_000L
            harness.controller.syncPositionNow()
            assertFalse(harness.controller.uiState.value.isInBasmalaIntro)
            assertEquals(VerseKey(2, 1), harness.controller.activeVerseKey.value)
            assertEquals(1, harness.controller.uiState.value.activeWordPosition)

            // Tap-verse SeekToAyah(255) resolves exact timestamp offline from timestamps_v5.db!
            val expectedAyah255Ms = 4_500L + 254L * 2_000L
            harness.controller.dispatchSuspending(AudioCommand.SeekToAyah(255))
            assertEquals(expectedAyah255Ms, harness.engine.seeks.last())
            assertEquals(VerseKey(2, 255), harness.controller.activeVerseKey.value)

            // Cross-surah lookup on Surah 1 also resolves locally offline
            val s1Mapping = repo.timingResolveLocalSurahNumbering(
                rewayatId = rewayatId,
                surah = 1,
                reciterRewayahName = "Hafs A'n Assem",
                mushafRewayah = RewayahId.HAFS,
            )
            assertNotNull(s1Mapping)
            assertEquals(7, s1Mapping?.entries?.size)
        }
    }

    // ── 6. Live RepeatStudioController (Short Ayah 20:1 = 541ms & Deferred fromAyah > 1) ─

    @Test
    fun repeatStudioExecutesShortAyah20_1_541msThreeTimesWithoutDoubleTrigger() = runTest {
        TestBayaanRepository().use { repo ->
            var fakeNowMs = System.currentTimeMillis() + 100L
            val harness = createControllerHarness(repo = repo, clockMs = { fakeNowMs })
            val surah20Track = sampleSurahTrack(surah = 20, source = AudioSourceKind.MAIN, durationMs = 180_000L)

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(surah20Track), autoPlay = true),
            )
            runCurrent()

            // Real production 20:1 ("طه") = 140..681 ms (541 ms), 3x verse repeat
            val surah20Timings = listOf(
                FfiRawAyahTiming(surah = 20u, ayah = 1u, timestampFromMs = 140uL, timestampToMs = 681uL, durationMs = 541uL),
                FfiRawAyahTiming(surah = 20u, ayah = 2u, timestampFromMs = 681uL, timestampToMs = 4_200uL, durationMs = 3_519uL),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.StartRepeatStudio(
                    request = FfiRepeatStudioRequest(
                        source = AudioSourceKind.MAIN.toFfi(),
                        surah = 20u,
                        fromAyah = 1u,
                        toAyah = 1u,
                        verseRepeatCount = 3u,
                        rangeRepeatCount = 1u,
                        rewayatId = "alafasy-hafs",
                        reciterRewayahName = "Hafs A'n Assem",
                        mushafRewayah = RewayahId.HAFS.toFfi(),
                        rawTimings = surah20Timings,
                        seekToStart = true,
                    ),
                ),
            )
            runCurrent()

            assertTrue(harness.controller.uiState.value.repeatStudio.isActive)
            assertEquals(140L, harness.engine.seeks.last())

            // Land initial seek at 150 ms
            fakeNowMs += 100L
            harness.engine.simulatedPositionMs = 150L
            harness.controller.syncPositionNow()
            assertNull(harness.controller.uiState.value.repeatStudio.pendingSeekTargetMs)

            // Pass 1 end (561 ms) -> triggers repeat pass 1 -> 2 (`SeekToMs(140)`)
            fakeNowMs += 410L
            harness.engine.simulatedPositionMs = 561L
            harness.controller.syncPositionNow()
            assertEquals(2, harness.controller.uiState.value.repeatStudio.versePlayCount)
            assertEquals(2, harness.engine.seeks.size)
            assertEquals(140L, harness.engine.seeks.last())
            val seeksAfterPass1 = harness.engine.seeks.size

            // Stale pre-seek positions while native seek(140ms) is in flight MUST NOT double-trigger!
            for (stalePos in listOf(561L, 590L, 620L, 650L, 680L, 720L)) {
                fakeNowMs += 50L
                harness.engine.simulatedPositionMs = stalePos
                harness.controller.syncPositionNow()
                assertEquals(
                    "Stale position ${stalePos}ms must not double-trigger 20:1",
                    2,
                    harness.controller.uiState.value.repeatStudio.versePlayCount,
                )
                assertEquals(seeksAfterPass1, harness.engine.seeks.size)
                assertTrue(harness.controller.uiState.value.repeatStudio.isActive)
            }

            // Seek lands on pass 2 (145 ms) -> clears settle
            fakeNowMs += 50L
            harness.engine.simulatedPositionMs = 145L
            harness.controller.syncPositionNow()
            assertNull(harness.controller.uiState.value.repeatStudio.pendingSeekTargetMs)

            // Pass 2 end (565 ms) -> triggers repeat pass 2 -> 3 (`SeekToMs(140)`)
            fakeNowMs += 420L
            harness.engine.simulatedPositionMs = 565L
            harness.controller.syncPositionNow()
            assertEquals(3, harness.controller.uiState.value.repeatStudio.versePlayCount)
            assertEquals(seeksAfterPass1 + 1, harness.engine.seeks.size)
            assertEquals(140L, harness.engine.seeks.last())

            // Land pass 3 (150 ms) then finish pass 3 (565 ms) -> CompleteAndPause!
            fakeNowMs += 100L
            harness.engine.simulatedPositionMs = 150L
            harness.controller.syncPositionNow()

            fakeNowMs += 415L
            harness.engine.simulatedPositionMs = 565L
            harness.controller.syncPositionNow()

            assertFalse(harness.controller.uiState.value.repeatStudio.isActive)
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertTrue(harness.engine.pauseCount >= 1)
        }
    }

    @Test
    fun repeatStudioDeferredFromAyahGreaterThanOneSeeksImmediatelyOnTimingArrival() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val surah2Track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 600_000L)

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(surah2Track), autoPlay = true),
            )
            runCurrent()

            // Start Repeat Studio for uncached 2:255..257 (rawTimings empty -> pendingInitialSeek == true!)
            harness.controller.dispatchSuspending(
                AudioCommand.StartRepeatStudio(
                    request = FfiRepeatStudioRequest(
                        source = AudioSourceKind.MAIN.toFfi(),
                        surah = 2u,
                        fromAyah = 255u,
                        toAyah = 257u,
                        verseRepeatCount = 1u,
                        rangeRepeatCount = 2u,
                        rewayatId = "uncached-rewayat",
                        reciterRewayahName = "Hafs A'n Assem",
                        mushafRewayah = RewayahId.HAFS.toFfi(),
                        rawTimings = emptyList(),
                        seekToStart = true,
                    ),
                ),
            )
            runCurrent()

            assertTrue(harness.controller.uiState.value.repeatStudio.isActive)
            assertTrue(
                "Starting Repeat Studio with fromAyah > 1 on uncached surah must arm pendingInitialSeek",
                harness.controller.uiState.value.repeatStudio.pendingInitialSeek,
            )
            assertTrue("No seek should occur before timings arrive", harness.engine.seeks.isEmpty())

            // Timings arrive asynchronously -> Rust attach_numbering_with_seek immediately emits SeekToMs(2:255)!
            val rawSurah2 = (1..286).map { ayah ->
                val from = 2_000L + (ayah - 1L) * 1_000L
                FfiRawAyahTiming(
                    surah = 2u,
                    ayah = ayah.toUShort(),
                    timestampFromMs = from.toULong(),
                    timestampToMs = (from + 1_000L).toULong(),
                    durationMs = 1_000uL,
                )
            }
            val expected255Ms = 2_000L + 254L * 1_000L

            harness.controller.setRawTimingsForSurah(
                surah = 2,
                rewayatId = "uncached-rewayat",
                reciterRewayahName = "Hafs A'n Assem",
                rawTimings = rawSurah2,
            )
            runCurrent()

            assertFalse(harness.controller.uiState.value.repeatStudio.pendingInitialSeek)
            assertEquals(listOf(expected255Ms), harness.engine.seeks)
        }
    }

    // ── 7. Live Rust Sleep Timer Expiry (Minutes & End of Surah) ──────────────

    @Test
    fun sleepTimerTicksDownAndPausesPrimaryAndAmbientOnExpiry() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val mainTrack = sampleSurahTrack(surah = 36, source = AudioSourceKind.MAIN)

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), autoPlay = true),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.40f),
            )
            runCurrent()
            assertTrue(harness.controller.uiState.value.ambient.isEnabled)

            // Arm 1-minute Rust sleep timer
            harness.controller.dispatchSuspending(
                AudioCommand.SetSleepTimer(durationMs = 60_000L, stopAtEndOfSurah = false),
            )
            runCurrent()
            assertTrue(harness.controller.uiState.value.sleepTimer.isActive)
            assertEquals(60_000L, harness.controller.uiState.value.sleepTimer.remainingMs)

            // Non-expiring 10 s tick updates remainingMs without pausing playback
            harness.controller.tickSleepTimerNow(10_000L)
            assertTrue(harness.controller.uiState.value.sleepTimer.isActive)
            assertEquals(50_000L, harness.controller.uiState.value.sleepTimer.remainingMs)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)

            // Final 50 s tick expires sleep timer -> pauses Quran AND stops/fades ambient
            harness.controller.tickSleepTimerNow(50_000L)
            runCurrent()
            assertFalse(harness.controller.uiState.value.sleepTimer.isActive)
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertTrue(harness.engine.pauseCount >= 1)
            assertFalse(harness.controller.uiState.value.ambient.isEnabled)

            // End-of-surah sleep timer pauses when track finishes (even with next track queued)
            val queue = listOf(
                sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN),
                sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, queue, startIndex = 0, autoPlay = true),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.SetSleepTimer(durationMs = null, stopAtEndOfSurah = true),
            )
            runCurrent()
            assertTrue(harness.controller.uiState.value.sleepTimer.stopAtEndOfSurah)

            harness.engine.emitTrackEnded()
            runCurrent()
            assertFalse(harness.controller.uiState.value.sleepTimer.isActive)
            assertNotNull(harness.controller.uiState.value.currentTrack)
            assertTrue(
                "End-of-surah sleep timer must stop advancing playback (status=${harness.controller.uiState.value.status})",
                harness.controller.uiState.value.status == PlaybackStatus.PAUSED ||
                    harness.controller.uiState.value.status == PlaybackStatus.ENDED,
            )
        }
    }

    // ── 8. Single-Sound Ambient + pauseWithMain + MicActive & Focus Ordering ──

    @Test
    fun singleSoundAmbientHonorsPauseWithMainAndNeverTouchesLockScreen() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val mainTrack = sampleSurahTrack(surah = 55, source = AudioSourceKind.MAIN)

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), autoPlay = true),
            )
            runCurrent()
            harness.lockScreen.clearRecordedHistory()

            // Enable Rain -> loads rain.mp3, zero lock-screen updates
            harness.controller.dispatchSuspending(
                AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.50f),
            )
            runCurrent()
            assertEquals(AmbientSound.RAIN, harness.controller.uiState.value.ambient.sound)
            assertTrue(harness.controller.uiState.value.ambient.isAudible)
            assertEquals(AmbientSound.RAIN.assetUri, harness.ambientBackend.lastLoadedUri)
            assertTrue("Ambient must NEVER touch lock screen", harness.lockScreen.updates.isEmpty())

            // Switch to Ocean -> single-sound enforcement switches URI cleanly to ocean.mp3 AND leaves strictly 1 Rust track enabled (R1-MAJOR-3)
            harness.controller.dispatchSuspending(
                AudioCommand.SetAmbient(AmbientSound.OCEAN, enabled = true, volume = 0.45f),
            )
            runCurrent()
            assertEquals(AmbientSound.OCEAN, harness.controller.uiState.value.ambient.sound)
            assertEquals(AmbientSound.OCEAN.assetUri, harness.ambientBackend.lastLoadedUri)
            val enabledRustTracks = repo.audioUnifiedSnapshot().ambientMixer.tracks.filter { it.enabled }
            assertEquals(
                "Rust UnifiedAudioState must maintain strictly 1 enabled ambient track on Rain -> Ocean switch",
                listOf(FfiAmbientSoundId.OCEAN),
                enabledRustTracks.map { it.soundId },
            )

            // Default pauseWithMain = true -> pausing Quran pauses ambient hardware while preserving choice
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()
            assertTrue(harness.controller.uiState.value.ambient.isEnabled)
            assertTrue(harness.controller.uiState.value.ambient.isPausedWithMain)
            assertFalse(harness.controller.uiState.value.ambient.isAudible)
            assertTrue(harness.ambientBackend.pauseCount >= 1)

            // Resuming Quran automatically resumes ambient hardware
            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            assertFalse(harness.controller.uiState.value.ambient.isPausedWithMain)
            assertTrue(harness.controller.uiState.value.ambient.isAudible)
            assertTrue(harness.ambientBackend.resumeCount >= 1)

            // Setting pauseWithMain = false keeps ambient audible even when primary pauses
            harness.controller.dispatchSuspending(AudioCommand.SetAmbientPauseWithMain(false))
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()
            assertFalse(harness.controller.uiState.value.ambient.isPausedWithMain)
            assertTrue(harness.controller.uiState.value.ambient.isAudible)

            // Transient focus duck -> primary 0.20f + ambient ducked (0.40x), then FocusGained restores 1.0f
            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLostTransientCanDuck)
            runCurrent()
            assertEquals(BayaanPlaybackController.DUCKED_PRIMARY_VOLUME, harness.engine.volume, 0.001f)
            assertEquals(
                0.45f * AmbientAudioMixer.DUCK_MULTIPLIER,
                harness.ambientBackend.lastVolume,
                0.001f,
            )

            // Transient focus loss pauses primary; FocusGained restores volume=1.0f BEFORE resume!
            harness.engine.operationLog.clear()
            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
            runCurrent()
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)

            harness.engine.operationLog.clear()
            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusGained)
            runCurrent()
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            val volIdx = harness.engine.operationLog.indexOf("setVolume:1.0")
            val resumeIdx = harness.engine.operationLog.indexOf("resume")
            assertTrue("Expected setVolume(1.0) BEFORE resume, log=${harness.engine.operationLog}", volIdx in 0 until resumeIdx)

            // StopAmbientSamplingIfPrimaryIdle when primary is paused stops playback in Rust & mixer while preserving selected sound (R1-MAJOR-3)
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()
            harness.controller.dispatchSuspending(AudioCommand.StopAmbientSamplingIfPrimaryIdle)
            runCurrent()
            assertFalse("Idle preview cleanup must stop ambient playback", harness.controller.uiState.value.ambient.isEnabled)
            assertEquals(
                "Idle preview cleanup must preserve user's selected ambient sound",
                AmbientSound.OCEAN,
                harness.controller.uiState.value.ambient.sound,
            )
            assertTrue(
                "Rust UnifiedAudioState must have zero enabled ambient tracks after idle preview stop",
                repo.audioUnifiedSnapshot().ambientMixer.tracks.none { it.enabled },
            )
        }
    }

    // ── 8b. R1-BLOCKER-2: Real buildSurahTrack Non-Hafs (Warsh) Catalog Resolution ─

    @Test
    fun realBuildSurahTrackNonHafsWarshDoesNotPoisonRewayahMemory() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("warsh_real_track"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository
            val reciters = repo.getReciters()
            val warshPair = reciters.firstNotNullOfOrNull { reciter ->
                reciter.rewayat
                    .firstOrNull { rw ->
                        (rw.rewayahId == RewayahId.WARSH ||
                            rw.name.contains("warsh", ignoreCase = true) ||
                            rw.name.contains("ورش")) &&
                            (rw.surahList.isEmpty() || 106 in rw.surahList)
                    }
                    ?.let { rw -> reciter to rw }
            }
            assertNotNull("Expected a real Warsh reciter with Surah 106 in bundled catalog", warshPair)
            val (reciter, warshRewayat) = warshPair!!

            // Build REAL track via RustBayaanRepository.buildSurahTrack -> subtitle is Arabic surah name ("قريش"), NOT rewayah!
            val realTrack = repo.buildSurahTrack(
                surahId = 106,
                reciterId = reciter.id,
                rewayahId = warshRewayat.id,
            )
            assertTrue("Expected Arabic surah name in track.subtitle, got '${realTrack.subtitle}'", realTrack.subtitle.isNotBlank())
            assertFalse("track.subtitle must be Arabic surah name, not Warsh label", realTrack.subtitle.contains("Warsh", ignoreCase = true))

            // Rust audioResolveTrackRewayah resolves catalog rewayat ID cleanly to canonical Warsh (R1-MINOR-2)
            val resolvedTrackRw = repo.audioResolveTrackRewayah(
                rewayahName = null,
                rawRewayahId = realTrack.rewayahId,
                hadExplicitRewayah = true,
            )
            assertEquals("warsh", resolvedTrackRw.canonicalSlug)
            assertFalse("Real Warsh catalog rewayat ID must not be treated as fallback", resolvedTrackRw.isFallback)

            // Seed Surah 106 with 5 Warsh ayahs (Warsh has 5 ayahs in Quraysh vs 4 in Hafs -> discriminating!)
            val tsDb = File(tempFolder.newFolder("warsh_ts"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(tsDb.absolutePath)
            val warshSurah106Json = buildSurahTimestampsJson(verseCount = 5, firstAyahStartMs = 0L, ayahStepMs = 2_000L)
            assertEquals(5, repo.timestampsCacheSurahJson(warshRewayat.id, 106, warshSurah106Json, "r2"))

            val harness = createControllerHarness(repo = repo)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(realTrack), startIndex = 0, autoPlay = true),
            )
            runCurrent()

            assertEquals(
                "Real buildSurahTrack Warsh surah must resolve RIWAYAH numbering (never poisoned by track.subtitle!)",
                FfiTimingNumberingMode.RIWAYAH,
                harness.controller.uiState.value.timingNumberingMode,
            )
            assertTrue(harness.controller.uiState.value.isFollowAlongAvailable)
            assertEquals(
                "RewayahMemory must persist canonical 'warsh' and never be poisoned to null by track.subtitle",
                "warsh",
                repo.timingGetRememberedRewayah(warshRewayat.id),
            )

            // Position inside Warsh ayah 4 (6_000..8_000 ms) tracks active mapped ayah cleanly
            harness.engine.simulatedPositionMs = 6_500L
            harness.controller.syncPositionNow()
            assertNotNull(harness.controller.uiState.value.activeMappedAyah)
            assertEquals(106u.toUShort(), harness.controller.uiState.value.activeMappedAyah?.surah)

            // Tap-verse SeekToAyah(4) resolves via Rust Warsh mapping without poisoning RewayahMemory
            harness.controller.dispatchSuspending(AudioCommand.SeekToAyah(4))
            assertTrue("SeekToAyah(4) must seek into Warsh Surah 106", harness.engine.seeks.isNotEmpty())
            assertEquals("warsh", repo.timingGetRememberedRewayah(warshRewayat.id))

            // Repeat Studio fromAyah > 1 on real Warsh track (reciterRewayahName = null) resolves Warsh cleanly
            harness.engine.seeks.clear()
            harness.controller.dispatchSuspending(
                AudioCommand.StartRepeatStudio(
                    request = FfiRepeatStudioRequest(
                        source = AudioSourceKind.MAIN.toFfi(),
                        surah = 106u,
                        fromAyah = 2u,
                        toAyah = 4u,
                        verseRepeatCount = 2u,
                        rangeRepeatCount = 1u,
                        rewayatId = realTrack.rewayahId,
                        reciterRewayahName = null,
                        mushafRewayah = RewayahId.HAFS.toFfi(),
                        rawTimings = emptyList(),
                        seekToStart = true,
                    ),
                ),
            )
            runCurrent()
            assertTrue(harness.controller.uiState.value.repeatStudio.isActive)
            assertEquals(FfiTimingNumberingMode.RIWAYAH, harness.controller.uiState.value.repeatStudio.numberingMode)
            assertTrue("Repeat Studio must seek cleanly to Warsh start ayah", harness.engine.seeks.isNotEmpty())
            assertEquals("warsh", repo.timingGetRememberedRewayah(warshRewayat.id))
        }
    }

    // ── 8c. R1-MAJOR-2: Mushaf Offline/Failing FetchTimestamps Never Deadlocks ─

    @Test
    fun mushafOfflineOrFailingTimestampsFetchInvokesOnLoadFailedAndRestoresMain() = runTest {
        TestBayaanRepository().use { repo ->
            val tsDb = File(tempFolder.newFolder("mushaf_fail_ts"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(tsDb.absolutePath)

            var fakeNowMs = 50_000L
            val fetchedUrls = mutableListOf<String>()
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher { url ->
                    if (url.contains("uncached-offline-rewayat")) {
                        fetchedUrls += url
                    }
                    null
                },
                ioDispatcher = StandardTestDispatcher(testScheduler),
                clockMs = { fakeNowMs },
            )
            val mainTrack = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), autoPlay = true),
            )
            runCurrent()
            assertEquals(FfiAudioChannel.MAIN, harness.controller.uiState.value.activeChannel)
            // Ignore Main channel's initial uncached surah-1 timestamp probe; isolate Mushaf fetch below.
            fetchedUrls.clear()

            // Start Mushaf on uncached Surah 36 while CDN fails (returns null) -> MUST call mushafPlayerOnLoadFailed!
            val uncachedRequest = FfiMushafPlaybackRequest(
                rewayatId = "uncached-offline-rewayat",
                reciterName = "Mishary Alafasy",
                serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
                surah = 36u,
                startAyah = 1u,
                rangeStartSurah = null,
                rangeStartAyah = null,
                rangeEndSurah = null,
                rangeEndAyah = null,
                verseRepeat = 1u,
                rangeRepeat = 1u,
                rate = 1.0f,
                reciterRewayahName = "Hafs A'n Assem",
                mushafRewayah = RewayahId.HAFS.toFfi(),
                reciterId = "alafasy",
            )
            harness.controller.dispatchSuspending(AudioCommand.StartMushafPlayback(uncachedRequest))
            runCurrent()

            assertEquals("Expected CDN fetch attempt for uncached surah", 1, fetchedUrls.size)
            assertTrue(
                "Expected Mushaf uncached surah-36 CDN fetch, got $fetchedUrls",
                fetchedUrls.single().contains("uncached-offline-rewayat"),
            )
            assertNull("Mushaf must exit LOADING on timestamps fetch failure", harness.controller.uiState.value.mushafState)
            assertEquals(
                "Prior Main channel must be restored per #503 Invariant 5",
                FfiAudioChannel.MAIN,
                harness.controller.uiState.value.activeChannel,
            )
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertEquals(1, harness.controller.uiState.value.playbackFailureCount)
            assertEquals(
                FfiAudioNoticeKind.PLAYBACK_FAILURE,
                harness.controller.uiState.value.playbackFailureNotice?.kind,
            )

            // Null fetcher (offline/unmounted) also calls mushafPlayerOnLoadFailed instead of deadlocking in LOADING
            fakeNowMs += 5_000L
            val nullFetcherHarness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = null,
                clockMs = { fakeNowMs },
            )
            nullFetcherHarness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), autoPlay = true),
            )
            runCurrent()
            nullFetcherHarness.controller.dispatchSuspending(AudioCommand.StartMushafPlayback(uncachedRequest))
            runCurrent()
            assertNull("Null CDN fetcher must fail Mushaf load cleanly, never deadlock in LOADING", nullFetcherHarness.controller.uiState.value.mushafState)
            assertEquals(FfiAudioChannel.MAIN, nullFetcherHarness.controller.uiState.value.activeChannel)

            // Malformed non-JSON CDN error page (e.g., 502 HTML) also calls mushafPlayerOnLoadFailed cleanly
            fakeNowMs += 5_000L
            val malformedHarness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher { "<html>502 Bad Gateway</html>" },
                ioDispatcher = StandardTestDispatcher(testScheduler),
                clockMs = { fakeNowMs },
            )
            malformedHarness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), autoPlay = true),
            )
            runCurrent()
            malformedHarness.controller.dispatchSuspending(AudioCommand.StartMushafPlayback(uncachedRequest))
            runCurrent()
            assertNull("Malformed timestamps payload must fail cleanly, never deadlock in LOADING", malformedHarness.controller.uiState.value.mushafState)
            assertEquals(FfiAudioChannel.MAIN, malformedHarness.controller.uiState.value.activeChannel)

            // Concurrent fresh local cache hit before FetchTimestamps coroutine executes MUST still
            // call mushafPlayerProvideTimestampsJson so Mushaf transitions out of LOADING (R1-MAJOR-2)
            val concurrentRewayatId = "concurrent-fresh-cache-rewayat"
            var concurrentCdnCalls = 0
            val concurrentHarness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher {
                    concurrentCdnCalls++
                    null
                },
                ioDispatcher = StandardTestDispatcher(testScheduler),
                clockMs = { fakeNowMs },
            )
            val concurrentRequest = uncachedRequest.copy(rewayatId = concurrentRewayatId, surah = 36u)
            concurrentHarness.controller.dispatchSuspending(AudioCommand.StartMushafPlayback(concurrentRequest))
            // Populate timestamps_v5.db concurrently BEFORE launched FetchTimestamps coroutine runs!
            assertEquals(
                83,
                repo.timestampsCacheSurahJson(concurrentRewayatId, 36, buildSurahTimestampsJson(83, 0L, 1_000L), "r2"),
            )
            runCurrent()
            assertEquals("Concurrent fresh local cache must avoid CDN hit", 0, concurrentCdnCalls)
            assertEquals(FfiAudioChannel.MUSHAF, concurrentHarness.controller.uiState.value.activeChannel)
            assertEquals(PlaybackStatus.PLAYING, concurrentHarness.controller.uiState.value.status)
            assertEquals(true, concurrentHarness.controller.uiState.value.mushafState?.hasTimestamps)
            assertTrue("Concurrent fresh local cache must start ExoPlayer playing", concurrentHarness.engine.isPlaying)
        }
    }

    // ── 8d. R1-MAJOR-4: True Offline Cross-Surah Mushaf Transitions (0 CDN Calls) ─

    @Test
    fun offlineCrossSurahMushafTransitionsAdvanceWithoutCdn() = runTest {
        TestBayaanRepository().use { repo ->
            val tsDb = File(tempFolder.newFolder("mushaf_offline_cross"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(tsDb.absolutePath)

            val rewayatId = "alafasy-hafs-offline-mushaf"
            assertEquals(
                7,
                repo.timestampsCacheSurahJson(rewayatId, 1, buildSurahTimestampsJson(7, 0L, 1_500L), "r2"),
            )
            assertEquals(
                286,
                repo.timestampsCacheSurahJson(rewayatId, 2, buildSurahTimestampsJson(286, 2_000L, 1_500L), "r2"),
            )

            var cdnCalls = 0
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher {
                    cdnCalls++
                    null
                },
            )
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(
                    FfiMushafPlaybackRequest(
                        rewayatId = rewayatId,
                        reciterName = "Mishary Alafasy",
                        serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
                        surah = 1u,
                        startAyah = 7u,
                        rangeStartSurah = null,
                        rangeStartAyah = null,
                        rangeEndSurah = null,
                        rangeEndAyah = null,
                        verseRepeat = 1u,
                        rangeRepeat = 1u,
                        rate = 1.0f,
                        reciterRewayahName = "Hafs A'n Assem",
                        mushafRewayah = RewayahId.HAFS.toFfi(),
                        reciterId = "alafasy",
                    ),
                ),
            )
            runCurrent()

            assertEquals(0, cdnCalls)
            assertEquals(FfiAudioChannel.MUSHAF, harness.controller.uiState.value.activeChannel)
            assertEquals(1u.toUShort(), harness.controller.uiState.value.mushafState?.currentSurah)
            assertEquals(7u.toUShort(), harness.controller.uiState.value.mushafState?.currentAyah)
            assertTrue(harness.engine.isPlaying)

            // Cross-surah advance from Surah 1:7 -> Surah 2:1 strictly offline with ZERO CDN calls!
            harness.controller.dispatchSuspending(AudioCommand.MushafNextVerse)
            runCurrent()

            assertEquals("Offline cross-surah Mushaf transition must make ZERO CDN calls", 0, cdnCalls)
            assertEquals(FfiAudioChannel.MUSHAF, harness.controller.uiState.value.activeChannel)
            assertEquals(2u.toUShort(), harness.controller.uiState.value.mushafState?.currentSurah)
            assertEquals(1u.toUShort(), harness.controller.uiState.value.mushafState?.currentAyah)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue("Cross-surah Mushaf transition must keep ExoPlayer playing", harness.engine.isPlaying)
            assertTrue(harness.engine.wantsToPlay)

            // Cross-surah step back from Surah 2:1 -> Surah 1:7 strictly offline with ZERO CDN calls!
            harness.controller.dispatchSuspending(AudioCommand.MushafPreviousVerse)
            runCurrent()
            assertEquals(0, cdnCalls)
            assertEquals(1u.toUShort(), harness.controller.uiState.value.mushafState?.currentSurah)
            assertEquals(7u.toUShort(), harness.controller.uiState.value.mushafState?.currentAyah)
            assertTrue(harness.engine.isPlaying)

            // Natural EOF (mushafPlayerOnSurahEnded) on Surah 1 -> Surah 2 strictly offline with ZERO CDN calls!
            harness.engine.emitTrackEnded()
            runCurrent()
            assertEquals("mushafPlayerOnSurahEnded cross-surah must make ZERO CDN calls", 0, cdnCalls)
            assertEquals(2u.toUShort(), harness.controller.uiState.value.mushafState?.currentSurah)
            assertEquals(1u.toUShort(), harness.controller.uiState.value.mushafState?.currentAyah)
            assertTrue(harness.engine.isPlaying)

            // R1-MINOR-5: StartRepeatStudio / StopRepeatStudio route to Mushaf when MUSHAF is active!
            harness.controller.dispatchSuspending(
                AudioCommand.StartRepeatStudio(
                    FfiRepeatStudioRequest(
                        source = AudioSourceKind.MUSHAF.toFfi(),
                        surah = 2u,
                        fromAyah = 255u,
                        toAyah = 257u,
                        verseRepeatCount = 2u,
                        rangeRepeatCount = 3u,
                        rewayatId = rewayatId,
                        reciterRewayahName = "Hafs A'n Assem",
                        mushafRewayah = RewayahId.HAFS.toFfi(),
                        rawTimings = emptyList(),
                        seekToStart = true,
                    ),
                ),
            )
            runCurrent()
            val mushafRepeat = harness.controller.uiState.value.mushafState
            assertEquals(2u, mushafRepeat?.verseRepeatCount)
            assertEquals(3u, mushafRepeat?.rangeRepeatCount)
            assertEquals(255u.toUShort(), mushafRepeat?.rangeStartAyah)
            assertEquals(257u.toUShort(), mushafRepeat?.rangeEndAyah)

            harness.controller.dispatchSuspending(AudioCommand.StopRepeatStudio)
            runCurrent()
            val mushafAfterStop = harness.controller.uiState.value.mushafState
            assertEquals(1u, mushafAfterStop?.verseRepeatCount)
            assertEquals(1u, mushafAfterStop?.rangeRepeatCount)
            assertNull(mushafAfterStop?.rangeStartAyah)
            assertNull(mushafAfterStop?.rangeEndAyah)

            // R1-MINOR-4: Offline filename token sanitization prevents path traversal
            assertNull(BayaanAudioUrlResolver.sanitizePathToken(".."))
            assertNull(BayaanAudioUrlResolver.sanitizePathToken("."))
            assertEquals("alafasy_hafs-1", BayaanAudioUrlResolver.sanitizePathToken("alafasy/hafs_1".replace("/", "_").replace("_1", "-1")))
            assertEquals("reciter123", BayaanAudioUrlResolver.sanitizePathToken("reciter/123"))
        }
    }

    // ── 8e. R1-MAJOR-4 + R1-MINOR-5: Post-Timeout Background Timing Vote Upgrade ─

    @Test
    fun postTimeoutBackgroundTimingVoteUpgradesUnknownSetClassAndAllFailReportsTimedOut() = runTest {
        TestBayaanRepository().use { repo ->
            val tsDb = File(tempFolder.newFolder("vote_timeout_ts"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(tsDb.absolutePath)

            val rewayatId = "warsh-slow-vote-rewayat"
            // Surah 1 has 7 ayahs in both Hafs and Warsh -> non-discriminating (mapping.needsSetClass == true!)
            assertEquals(
                7,
                repo.timestampsCacheSurahJson(rewayatId, 1, buildSurahTimestampsJson(7, 0L, 1_500L), "r2"),
            )
            assertEquals("warsh", repo.timingRememberRewayah(rewayatId, "Warsh A'n Nafi'"))

            // Exact Warsh verse counts for discriminating sample surahs
            val warshVerseCounts = mapOf(
                106 to 5, 107 to 6, 99 to 9, 101 to 10, 96 to 20, 73 to 18,
                58 to 21, 71 to 30, 57 to 28, 67 to 31, 89 to 32, 31 to 33,
            )
            val lateNetworkGate = CompletableDeferred<Unit>()
            val testIo = StandardTestDispatcher(testScheduler)
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher { url ->
                    lateNetworkGate.await()
                    val surah = Regex("""/(\d{1,3})\.json""").find(url)?.groupValues?.get(1)?.toIntOrNull()
                    val count = surah?.let { warshVerseCounts[it] } ?: return@TimestampsCdnFetcher null
                    buildSurahTimestampsJson(verseCount = count, firstAyahStartMs = 0L, ayahStepMs = 1_000L)
                },
                timingVoteTimeoutMs = 200L,
                ioDispatcher = testIo,
            )

            val surah1Track = sampleSurahTrack(
                surah = 1,
                source = AudioSourceKind.MAIN,
                rewayahId = rewayatId,
                durationMs = 20_000L,
            )
            // Loading Surah 1 automatically triggers onPrimaryTrackLoaded -> loadLiveTimestamps -> 200ms vote race
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(surah1Track), autoPlay = true),
            )
            runCurrent()

            // Advance past 200ms vote timeout while network gate is STILL locked -> provisional DISABLED / UNKNOWN
            advanceTimeBy(250L)
            runCurrent()
            assertEquals(
                "Before late vote samples arrive, non-discriminating Warsh Surah 1 must remain provisional DISABLED",
                FfiTimingNumberingMode.DISABLED,
                harness.controller.uiState.value.timingNumberingMode,
            )
            assertEquals(
                "Timed-out vote must record provisional UNKNOWN set class",
                FfiTimingSetClass.UNKNOWN,
                repo.timingKnownSetClass(rewayatId, null),
            )

            // Release slow CDN responses AFTER timeout -> background completion upgrades set class to RIWAYAH!
            lateNetworkGate.complete(Unit)
            runCurrent()
            assertEquals(
                "Post-timeout background vote completion must upgrade Warsh Surah 1 to RIWAYAH",
                FfiTimingNumberingMode.RIWAYAH,
                harness.controller.uiState.value.timingNumberingMode,
            )
            assertEquals(FfiTimingSetClass.RIWAYAH, repo.timingKnownSetClass(rewayatId, null))
            assertTrue(harness.controller.uiState.value.isFollowAlongAvailable)

            // R1-MINOR-5: When ALL vote sample fetches fail immediately before timeout (cachedCount == 0),
            // controller must report timedOut=true (NOT conclusive success) and keep mode DISABLED!
            val failRewayatId = "warsh-all-fail-rewayat"
            assertEquals(
                7,
                repo.timestampsCacheSurahJson(failRewayatId, 1, buildSurahTimestampsJson(7, 0L, 1_500L), "r2"),
            )
            assertEquals("warsh", repo.timingRememberRewayah(failRewayatId, "Warsh A'n Nafi'"))
            val failHarness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher { null },
                timingVoteTimeoutMs = 5_000L,
                ioDispatcher = testIo,
            )
            val failTrack = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN, rewayahId = failRewayatId)
            failHarness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(failTrack), autoPlay = true),
            )
            // Complete immediately WITHOUT advancing 5,000 ms timeout!
            runCurrent()
            assertEquals(
                "All-fail vote before timeout must stay DISABLED (timedOut=true)",
                FfiTimingNumberingMode.DISABLED,
                failHarness.controller.uiState.value.timingNumberingMode,
            )
            assertEquals(
                "All-fail vote before timeout must record UNKNOWN set class",
                FfiTimingSetClass.UNKNOWN,
                repo.timingKnownSetClass(failRewayatId, null),
            )
        }
    }

    // ── 8f. R2-MINOR-2: Cold-Start Pre-Bind Replay (Main, Cached Mushaf, Paused & Idle) ─

    @Test
    fun attachServiceBackendsReplaysInFlightPreBindMainAndMushafTracksWithoutReplayingStoppedIdle() = runTest {
        TestBayaanRepository().use { repo ->
            val tsDb = File(tempFolder.newFolder("prebind_replay_ts"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(tsDb.absolutePath)
            assertEquals(
                286,
                repo.timestampsCacheSurahJson(
                    "alafasy-hafs",
                    2,
                    buildSurahTimestampsJson(verseCount = 286, firstAyahStartMs = 2_000L, ayahStepMs = 1_000L),
                    "r2",
                ),
            )

            val ambientBackend = FakeAmbientAudioBackend()
            val ambientMixer = AmbientAudioMixer(
                backend = ambientBackend,
                scope = backgroundScope,
                fadeDurationMs = 0L,
            )
            // Controller starts cold with NoOpPrimaryPlaybackEngine / NoOpLockScreenSink before service binds.
            val controller = BayaanPlaybackController(
                repository = repo,
                primaryEngine = NoOpPrimaryPlaybackEngine,
                lockScreenSink = NoOpLockScreenSink,
                ambientMixer = ambientMixer,
                scope = backgroundScope,
                audioFocusCoordinator = NoOpAudioFocusCoordinator(),
                pollIntervalMs = 50L,
            )

            // 1. Cold-start Main LoadQueue + SeekTo + SetRate BEFORE service attaches
            val mainTrack = sampleSurahTrack(surah = 18, source = AudioSourceKind.MAIN, durationMs = 120_000L)
            controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), startIndex = 0, autoPlay = true),
            )
            controller.dispatchSuspending(AudioCommand.SeekTo(18_400L))
            controller.dispatchSuspending(AudioCommand.SetRate(1.5f))
            runCurrent()

            val liveEngine1 = FakePrimaryPlaybackEngine(autoReadyOnLoad = true)
            val liveLockScreen1 = RecordingLockScreenSink()
            controller.attachServiceBackends(liveEngine1, liveLockScreen1)
            runCurrent()

            assertEquals(listOf(mainTrack.id), liveEngine1.loadedTrackIds)
            assertEquals(listOf(18_400L), liveEngine1.loadedStartPositions)
            assertEquals(1.5f, liveEngine1.playbackRate, 0.001f)
            assertTrue("In-flight pre-bind Main track must autoPlay on attachServiceBackends", liveEngine1.isPlaying)
            assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
            assertTrue("Lock screen metadata must also replay on attachServiceBackends", liveLockScreen1.updates.isNotEmpty())

            // 2. Detach -> dispatch cached Mushaf StartMushafPlayback at Ayah 255 BEFORE re-attach
            controller.detachServiceBackends()
            val expectedAyah255Ms = 2_000L + 254L * 1_000L
            controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(
                    FfiMushafPlaybackRequest(
                        rewayatId = "alafasy-hafs",
                        reciterName = "Mishary Alafasy",
                        serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
                        surah = 2u,
                        startAyah = 255u,
                        rangeStartSurah = null,
                        rangeStartAyah = null,
                        rangeEndSurah = null,
                        rangeEndAyah = null,
                        verseRepeat = 1u,
                        rangeRepeat = 1u,
                        rate = 1.25f,
                        reciterRewayahName = "Hafs A'n Assem",
                        mushafRewayah = RewayahId.HAFS.toFfi(),
                        reciterId = "alafasy",
                    ),
                ),
            )
            runCurrent()

            val liveEngine2 = FakePrimaryPlaybackEngine(autoReadyOnLoad = true)
            val liveLockScreen2 = RecordingLockScreenSink()
            controller.attachServiceBackends(liveEngine2, liveLockScreen2)
            runCurrent()

            assertEquals(listOf("mushaf:alafasy-hafs:2"), liveEngine2.loadedTrackIds)
            assertEquals(listOf(expectedAyah255Ms), liveEngine2.loadedStartPositions)
            assertEquals(1.25f, liveEngine2.playbackRate, 0.001f)
            assertTrue("In-flight pre-bind cached Mushaf track must autoPlay at exact Ayah 255 offset", liveEngine2.isPlaying)
            assertEquals(FfiAudioChannel.MUSHAF, controller.uiState.value.activeChannel)
            assertTrue(liveLockScreen2.updates.any { it.metadata.source == AudioSourceKind.MUSHAF })

            // 3. Detach -> Stop back to IDLE -> re-attach MUST NOT replay any stopped track!
            controller.detachServiceBackends()
            controller.dispatchSuspending(AudioCommand.MushafStop)
            controller.dispatchSuspending(AudioCommand.Stop)
            runCurrent()
            assertEquals(FfiAudioChannel.IDLE, controller.uiState.value.activeChannel)

            val liveEngine3 = FakePrimaryPlaybackEngine(autoReadyOnLoad = true)
            controller.attachServiceBackends(liveEngine3, RecordingLockScreenSink())
            runCurrent()
            assertTrue("Idle/stopped controller must NOT replay any track on attachServiceBackends", liveEngine3.loadedTrackIds.isEmpty())
            assertFalse(liveEngine3.isPlaying)
        }
    }

    // ── 9. MediaLibraryTree & Artwork Sanitization ───────────────────────────

    @Test
    fun mediaLibraryTreeParsesIdsSanitizesArtworkAndPaginatesCleanly() {
        val mediaId = BayaanMediaTree.reciterSurahMediaId("mishary:hafs", 18)
        val parsed = BayaanMediaTree.parseReciterSurahMediaId(mediaId)
        assertNotNull(parsed)
        assertEquals("mishary:hafs", parsed?.first)
        assertEquals(18, parsed?.second)
        assertNull(BayaanMediaTree.parseReciterSurahMediaId("surah:18"))

        assertEquals(
            "https://cdn.bayaan.app/img/alafasy.jpg",
            RemoteCapabilitiesMapper.sanitizeArtworkUriString(" https://cdn.bayaan.app/img/alafasy.jpg "),
        )
        assertEquals(
            "file:///data/user/0/com.bayaan.app/files/art.png",
            RemoteCapabilitiesMapper.sanitizeArtworkUriString("file:///data/user/0/com.bayaan.app/files/art.png"),
        )
        assertEquals(
            "content://com.bayaan.app.provider/art/1",
            RemoteCapabilitiesMapper.sanitizeArtworkUriString("content://com.bayaan.app.provider/art/1"),
        )
        assertNull(RemoteCapabilitiesMapper.sanitizeArtworkUriString("data:image/png;base64,abc"))
        assertNull(RemoteCapabilitiesMapper.sanitizeArtworkUriString("ic_reciter_alafasy"))
        assertNull(RemoteCapabilitiesMapper.sanitizeArtworkUriString("   "))

        val items = (1..10).toList()
        assertEquals(listOf(1, 2, 3), BayaanMediaTree.paginate(items, page = 0, pageSize = 3))
        assertEquals(listOf(10), BayaanMediaTree.paginate(items, page = 3, pageSize = 3))
        assertEquals(emptyList<Int>(), BayaanMediaTree.paginate(items, page = 4, pageSize = 3))
        assertEquals(emptyList<Int>(), BayaanMediaTree.paginate(items, page = -1, pageSize = 3))
    }

    // ── Harness & Test Doubles ────────────────────────────────────────────────

    private data class ControllerHarness(
        val controller: BayaanPlaybackController,
        val engine: FakePrimaryPlaybackEngine,
        val lockScreen: RecordingLockScreenSink,
        val ambientBackend: FakeAmbientAudioBackend,
        val ambientMixer: AmbientAudioMixer,
        val focusCoordinator: NoOpAudioFocusCoordinator,
    )

    private fun TestScope.createControllerHarness(
        repo: BayaanRepository,
        autoReadyOnLoad: Boolean = true,
        timestampsCdnFetcher: TimestampsCdnFetcher? = null,
        timingVoteTimeoutMs: Long = BayaanPlaybackController.SET_CLASS_VOTE_TIMEOUT_MS,
        ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
        clockMs: () -> Long = { 10_000L },
    ): ControllerHarness {
        val engine = FakePrimaryPlaybackEngine(autoReadyOnLoad = autoReadyOnLoad)
        val lockScreen = RecordingLockScreenSink()
        val ambientBackend = FakeAmbientAudioBackend()
        val ambientMixer = AmbientAudioMixer(
            backend = ambientBackend,
            scope = backgroundScope,
            fadeDurationMs = 0L,
        )
        val focusCoordinator = NoOpAudioFocusCoordinator()
        val controller = BayaanPlaybackController(
            repository = repo,
            primaryEngine = engine,
            lockScreenSink = lockScreen,
            ambientMixer = ambientMixer,
            scope = backgroundScope,
            audioFocusCoordinator = focusCoordinator,
            timestampsCdnFetcher = timestampsCdnFetcher,
            pollIntervalMs = 50L,
            sleepTimerTickIntervalMs = 1_000L,
            timingVoteTimeoutMs = timingVoteTimeoutMs,
            ioDispatcher = ioDispatcher,
            clockMs = clockMs,
        )
        return ControllerHarness(
            controller = controller,
            engine = engine,
            lockScreen = lockScreen,
            ambientBackend = ambientBackend,
            ambientMixer = ambientMixer,
            focusCoordinator = focusCoordinator,
        )
    }

    private fun sampleSurahTrack(
        surah: Int,
        source: AudioSourceKind,
        rewayahId: String = "alafasy-hafs",
        durationMs: Long = 45_000L,
    ): AudioTrack = AudioTrack(
        id = "${source.name.lowercase()}-surah-$surah",
        source = source,
        title = "Surah $surah",
        subtitle = "Hafs A'n Assem",
        artist = "Mishary Rashid Alafasy",
        url = "https://cdn.bayaan.app/audio/alafasy/${surah.toString().padStart(3, '0')}.mp3",
        durationMs = durationMs,
        surah = surah,
        ayah = 1,
        reciterId = "alafasy",
        rewayahId = rewayahId,
    )

    private fun sampleAdhkarTrack(id: String, title: String): AudioTrack = AudioTrack(
        id = id,
        source = AudioSourceKind.ADHKAR,
        title = title,
        subtitle = "Morning Adhkar",
        artist = "Hisnul Muslim",
        url = "dhikr_$id.mp3",
        durationMs = 20_000L,
    )

    private fun buildSurahTimestampsJson(
        verseCount: Int,
        firstAyahStartMs: Long,
        ayahStepMs: Long,
    ): String {
        val entries = (1..verseCount).joinToString(",") { ayah ->
            val start = firstAyahStartMs + (ayah - 1L) * ayahStepMs
            val end = start + ayahStepMs
            """{"ayah":$ayah,"timestamp_from":$start,"timestamp_to":$end}"""
        }
        return "[$entries]"
    }

    private data class RecordedLockScreenUpdate(
        val metadata: LockScreenMetadata,
        val capabilities: RemoteCapabilities,
        val channel: FfiAudioChannel,
        val adhkarTrackControls: AdhkarTrackControls?,
        val carMode: Boolean,
    )

    private class RecordingLockScreenSink : LockScreenSink {
        val updates = mutableListOf<RecordedLockScreenUpdate>()
        var clearCount: Int = 0
            private set

        override fun updateLockScreen(
            metadata: LockScreenMetadata,
            capabilities: RemoteCapabilities,
        ) {
            updates += RecordedLockScreenUpdate(
                metadata = metadata,
                capabilities = capabilities,
                channel = RemoteCapabilitiesMapper.sourceToChannel(metadata.source),
                adhkarTrackControls = null,
                carMode = false,
            )
        }

        override fun updateLockScreen(
            metadata: LockScreenMetadata,
            capabilities: RemoteCapabilities,
            channel: FfiAudioChannel,
            adhkarTrackControls: AdhkarTrackControls?,
            carMode: Boolean,
        ) {
            updates += RecordedLockScreenUpdate(
                metadata = metadata,
                capabilities = capabilities,
                channel = channel,
                adhkarTrackControls = adhkarTrackControls,
                carMode = carMode,
            )
        }

        override fun clearLockScreen() {
            clearCount++
        }

        fun clearRecordedHistory() {
            updates.clear()
            clearCount = 0
        }
    }

    private class FakePrimaryPlaybackEngine(
        private val autoReadyOnLoad: Boolean = true,
    ) : PrimaryPlaybackEngine {
        private var listener: PrimaryPlaybackEngine.Listener? = null

        var simulatedPositionMs: Long = 0L
        var simulatedDurationMs: Long = 45_000L
        var playbackRate: Float = 1.0f
            private set
        var volume: Float = 1.0f
            private set

        val loadedTrackIds = mutableListOf<String>()
        val loadedStartPositions = mutableListOf<Long>()
        val seeks = mutableListOf<Long>()
        val operationLog = mutableListOf<String>()

        var pauseCount: Int = 0
            private set
        var resumeCount: Int = 0
            private set
        var stopCount: Int = 0
            private set

        override val currentPositionMs: Long
            get() = simulatedPositionMs

        override val durationMs: Long
            get() = simulatedDurationMs

        override var isPlaying: Boolean = false
            private set

        override var wantsToPlay: Boolean = false
            private set

        override fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean) {
            loadedTrackIds += track.id
            loadedStartPositions += startPositionMs
            simulatedPositionMs = startPositionMs
            simulatedDurationMs = track.durationMs ?: simulatedDurationMs
            wantsToPlay = autoPlay
            isPlaying = autoPlay && autoReadyOnLoad
            operationLog += "load:${track.id}:autoPlay=$autoPlay"
            if (autoReadyOnLoad) {
                listener?.onTrackReady(simulatedDurationMs)
            }
        }

        override fun pause() {
            pauseCount++
            wantsToPlay = false
            isPlaying = false
            operationLog += "pause"
        }

        override fun pauseAndResetToStart() {
            pause()
            seekTo(0L)
        }

        override fun resume() {
            resumeCount++
            wantsToPlay = true
            isPlaying = true
            operationLog += "resume"
        }

        override fun seekTo(positionMs: Long) {
            seeks += positionMs
            simulatedPositionMs = positionMs
            operationLog += "seek:$positionMs"
        }

        override fun stop() {
            stopCount++
            wantsToPlay = false
            isPlaying = false
            simulatedPositionMs = 0L
            operationLog += "stop"
        }

        override fun setPlaybackRate(rate: Float) {
            playbackRate = rate
            operationLog += "rate:$rate"
        }

        override fun setVolume(volume: Float) {
            this.volume = volume
            operationLog += "setVolume:$volume"
        }

        override fun setListener(listener: PrimaryPlaybackEngine.Listener?) {
            this.listener = listener
        }

        override fun release() {
            listener = null
        }

        fun emitTrackReady(durationMs: Long) {
            simulatedDurationMs = durationMs
            isPlaying = wantsToPlay
            listener?.onTrackReady(durationMs)
        }

        fun emitTrackEnded() {
            wantsToPlay = false
            isPlaying = false
            listener?.onTrackEnded()
        }

        fun emitError(message: String) {
            wantsToPlay = false
            isPlaying = false
            listener?.onPlaybackError(message)
        }
    }

    private class FakeAmbientAudioBackend : AmbientAudioBackend {
        var lastLoadedUri: String? = null
        var lastVolume: Float = 0f
        var pauseCount: Int = 0
        var resumeCount: Int = 0
        var stopCount: Int = 0

        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) {
            lastLoadedUri = uri
            lastVolume = initialVolume
        }

        override fun setVolume(volume: Float) {
            lastVolume = volume
        }

        override fun pause() {
            pauseCount++
        }

        override fun resume() {
            resumeCount++
        }

        override fun stop() {
            stopCount++
        }

        override fun release() = Unit
    }
}
