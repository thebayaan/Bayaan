// @ai-generated
package com.bayaan.nativeapp.media

import androidx.media3.common.Player
import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.MushafPlaybackError
import com.bayaan.nativeapp.core.WordClipStatus
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import java.io.File
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Handover between the main, adhkar and Mushaf players, and the texts they show. */
@OptIn(ExperimentalCoroutinesApi::class)
class BayaanPlaybackControllerChannelsTest : BayaanPlaybackControllerTestBase() {

    // ── 2b. Command Order, Saved Session & Focus on Plain Mushaf Queues ───────

    @Test
    fun aClosedPlaybackErrorDoesNotComeBackUntilPlaybackFailsAgain() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MAIN,
                    listOf(sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)),
                ),
            )
            runCurrent()
            harness.engine.emitError("Source error")
            runCurrent()
            assertEquals("Source error", harness.controller.uiState.value.errorMessage)

            harness.controller.dispatchSuspending(AudioCommand.DismissPlaybackFailure)
            harness.controller.dispatchSuspending(AudioCommand.SetSleepTimer(durationMs = 60_000L))
            runCurrent()
            assertNull(harness.controller.uiState.value.errorMessage)

            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            harness.engine.emitError("Source error")
            runCurrent()
            assertEquals("Source error", harness.controller.uiState.value.errorMessage)
        }
    }

    // ── 2c. Repeats, Channels, Shown Texts, Sleep Timer & Ambient Sound ───────

    @Test
    fun namesFollowTheLanguageOfTheApp() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("arabic_names", "arabic-rewayat", surah = 2, verses = 286, startMs = 0L)
            val arabicSurah = requireNotNull(RustQuranMetadata.surahById(2)).nameArabic
            val arabicReciter = "مشاري العفاسي"
            val harness = createControllerHarness(
                repo = repo,
                playerText = PlayerTextLocalizer(
                    repository = repo,
                    reciterName = { _, arabic -> if (arabic) arabicReciter else "Mishary Alafasy" },
                ),
            )
            val surah = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)
            val upload = surah.copy(id = "upload:own", title = "My recording")
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(surah, upload)),
            )
            runCurrent()
            assertEquals(surah.title, harness.controller.miniPlayerState.value.title)

            repo.switchTo(LanguageCode.AR)
            runCurrent()
            val shown = harness.controller.uiState.value
            assertEquals(arabicSurah, shown.currentTrack?.title)
            assertEquals(arabicSurah, shown.miniPlayer.title)
            assertEquals(arabicReciter, shown.miniPlayer.artist)
            assertEquals(listOf(arabicSurah, "My recording"), shown.queue.map { it.title })
            assertEquals(arabicSurah, harness.lockScreen.updates.last().metadata.title)
            assertEquals(arabicReciter, harness.lockScreen.updates.last().metadata.artist)

            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("arabic-rewayat", surah = 2, startAyah = 4)),
            )
            runCurrent()
            assertEquals("$arabicSurah · \u0662:\u0664", harness.controller.miniPlayerState.value.title)
            assertEquals("$arabicSurah · 2:4", harness.lockScreen.updates.last().metadata.title)
            assertEquals(arabicReciter, harness.lockScreen.updates.last().metadata.artist)

            repo.switchTo(LanguageCode.EN)
            runCurrent()
            assertEquals("Mishary Alafasy", harness.controller.miniPlayerState.value.artist)
            harness.controller.dispatchSuspending(AudioCommand.MushafStop)
            runCurrent()
            assertEquals(listOf(surah.title, "My recording"), harness.controller.uiState.value.queue.map { it.title })
        }
    }

    @Test
    fun adhkarAndRecitersHaveTheirTextAndPictureOnTheLockScreen() = runTest {
        TestBayaanRepository().use { repo ->
            val assets = tempFolder.newFolder("lock_screen_assets")
            listOf("adhkar-images/morning-adhkar-dark.png", "reciter-images/mishary-alafasy.jpg", "icon.png").forEach {
                File(assets, it).apply { parentFile?.mkdirs() }.writeText("picture")
            }
            val harness = createControllerHarness(
                repo = repo,
                ioDispatcher = StandardTestDispatcher(testScheduler),
                playerText = PlayerTextLocalizer(repository = repo, reciterName = { _, _ -> "Mishary Alafasy" }),
                lockScreenArtwork = LockScreenArtworkResolver(assets, appIcon = { File(assets, "icon.png") }),
            )
            suspend fun playList(categoryId: String): LockScreenMetadata {
                harness.controller.dispatchSuspending(
                    AudioCommand.StartAdhkarSession(
                        categoryId = categoryId,
                        categoryTitle = "Some Adhkar",
                        items = (1..3).map {
                            FfiAdhkarItemSpec(sampleAdhkarTrack("dhikr-$it", "Dhikr $it").toFfi(), repeatCount = 1u)
                        },
                    ),
                )
                return harness.lockScreen.updates.last().metadata
            }

            val morning = playList("morning-adhkar")
            assertEquals("Some Adhkar · 1 of 3", morning.title)
            assertEquals("Mishary Rashid Alafasy", morning.artist)
            assertTrue(morning.artworkUrl, morning.artworkUrl.orEmpty().endsWith("/morning-adhkar-dark.png"))

            repo.switchTo(LanguageCode.AR)
            val saved = playList("saved")
            assertTrue(saved.title, " من " in saved.title)
            assertEquals("Bayaan", saved.artist)
            assertTrue(saved.artworkUrl, saved.artworkUrl.orEmpty().endsWith("/icon.png"))

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MAIN,
                    listOf(sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)),
                ),
            )
            val photo = harness.lockScreen.updates.last().metadata.artworkUrl.orEmpty()
            assertTrue(photo, photo.startsWith("file:///") && photo.endsWith("/mishary-alafasy.jpg"))
        }
    }

    @Test
    fun aFailureIsToldInTheLanguageOfTheAppAndWithItsReason() = runTest {
        TestBayaanRepository().use { repo ->
            repo.switchTo(LanguageCode.AR)
            repo.cacheTimings("mushaf_errors", "timed-rewayat", surah = 2, verses = 286, startMs = 0L)
            val untimed = ReciterRewayah(
                id = "untimed-rewayat",
                reciterId = "alafasy",
                name = "Hafs",
                rewayahId = RewayahId.HAFS,
                style = RecitationStyle.MURATTAL,
                serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
                surahTotal = 114,
                surahList = (1..114).toList(),
            )
            val timed = untimed.copy(id = "timed-rewayat", hasTimestamps = true)
            val harness = createControllerHarness(
                repo = OneReciterRepository(repo, Reciter("alafasy", "Mishary Alafasy", null, null, listOf(untimed, timed))),
                timestampsCdnFetcher = TimestampsCdnFetcher { null },
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            suspend fun start(rewayatId: String, surah: Int) {
                harness.controller.dispatchSuspending(
                    AudioCommand.StartMushafPlayback(mushafRequest(rewayatId, surah = surah, startAyah = 1)),
                )
                runCurrent()
            }

            start("untimed-rewayat", surah = 36)
            assertEquals(MushafPlaybackError.TIMESTAMPS_UNAVAILABLE, harness.controller.uiState.value.mushafPlaybackError)
            assertNull(harness.controller.uiState.value.playbackFailureNotice)

            start("timed-rewayat", surah = 36)
            assertEquals(MushafPlaybackError.TIMESTAMPS_LOAD_FAILED, harness.controller.uiState.value.mushafPlaybackError)

            start("timed-rewayat", surah = 2)
            assertNull(harness.controller.uiState.value.mushafPlaybackError)
            harness.engine.emitError("HTTP 503")
            runCurrent()
            assertEquals(MushafPlaybackError.AUDIO_LOAD_FAILED, harness.controller.uiState.value.mushafPlaybackError)
            harness.controller.dispatchSuspending(AudioCommand.MushafStop)
            assertNull(harness.controller.uiState.value.mushafPlaybackError)

            val main = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(main)))
            runCurrent()
            harness.engine.emitError("HTTP 503")
            runCurrent()
            val failure = harness.controller.uiState.value.playbackFailureNotice
            assertEquals(repo.localizedString("player", "playback.failedTitle", "missing"), failure?.title)
            assertFalse(failure?.title, failure?.title.orEmpty().any { it in 'a'..'z' })
        }
    }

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

    @Test
    fun aWordClipShowsLoadingPlayingAndFailureUntilItIsStopped() = runTest {
        TestBayaanRepository().use { repo ->
            val words = FakeWordBackend()
            val harness = createControllerHarness(repo = repo, wordBackend = words)
            val play = AudioCommand.PlayWord(VerseKey(2, 255), 1, "https://example.com/word.mp3")
            fun status() = harness.controller.uiState.value.wordClip?.status

            harness.controller.dispatchSuspending(play)
            assertEquals(WordClipStatus.LOADING, status())
            words.onPlaying?.invoke()
            runCurrent()
            assertEquals(WordClipStatus.PLAYING, status())
            words.onEnded?.invoke()
            runCurrent()
            assertNull(status())

            harness.controller.dispatchSuspending(play)
            words.onFailed?.invoke()
            runCurrent()
            assertEquals(WordClipStatus.FAILED, status())
            assertEquals(VerseKey(2, 255), harness.controller.uiState.value.wordClip?.verseKey)
            assertNull(harness.controller.uiState.value.wordState)

            harness.controller.dispatchSuspending(AudioCommand.StopWord)
            assertNull(status())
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

    private suspend fun TestBayaanRepository.switchTo(language: LanguageCode) {
        nativeEngine.setLanguage(language)
        updatePreferences { it.copy(language = language) }
    }

    private class FakeWordBackend : WordPlaybackBackend {
        var onEnded: (() -> Unit)? = null
        var onPlaying: (() -> Unit)? = null
        var onFailed: (() -> Unit)? = null

        override fun play(uri: String) = Unit
        override fun stop() = Unit
        override fun setOnWordEndedListener(listener: (() -> Unit)?) {
            onEnded = listener
        }
        override fun setOnWordPlayingListener(listener: (() -> Unit)?) {
            onPlaying = listener
        }
        override fun setOnWordFailedListener(listener: (() -> Unit)?) {
            onFailed = listener
        }
        override fun release() = Unit
    }

    private suspend fun ControllerHarness.pauseSurahAt(track: AudioTrack, positionMs: Long) {
        controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
        controller.dispatchSuspending(AudioCommand.SetRate(1.5f))
        controller.dispatchSuspending(AudioCommand.SeekTo(positionMs))
        engine.simulatedPositionMs = positionMs
        controller.dispatchSuspending(AudioCommand.Pause)
    }

    /** The media session shows what the engine holds: with nothing in it the notification is gone. */
    private fun ControllerHarness.assertHoldsPaused(track: AudioTrack, positionMs: Long) {
        val state = controller.uiState.value
        assertEquals(FfiAudioChannel.MAIN, state.activeChannel)
        assertEquals(PlaybackStatus.PAUSED, state.status)
        assertEquals(
            "load:${track.id}:autoPlay=false",
            engine.operationLog.last { it.startsWith("load") || it.startsWith("stop") },
        )
        assertEquals(positionMs, engine.loadedStartPositions.last())
        assertEquals(1.5f, engine.playbackRate, 0f)
        assertFalse(engine.wantsToPlay)
    }

    @Test
    fun aPausedSurahStaysOnTheLockScreenAfterVerseAudio() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("held_after_verses", "held-rewayat", surah = 2, verses = 286, startMs = 0L)
            val harness = createControllerHarness(repo = repo)
            val surah = sampleSurahTrack(surah = 18, source = AudioSourceKind.MAIN)
            harness.pauseSurahAt(surah, 20_000L)
            runCurrent()

            val verses = mushafRequest("held-rewayat", surah = 2, startAyah = 5)
            harness.controller.dispatchSuspending(AudioCommand.StartMushafPlayback(verses))
            runCurrent()
            harness.controller.dispatchSuspending(AudioCommand.MushafStop)
            runCurrent()
            harness.assertHoldsPaused(surah, 20_000L)

            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue(harness.engine.isPlaying)
            assertEquals(surah.id, harness.engine.loadedTrackIds.last())
            assertEquals(20_000L, harness.engine.currentPositionMs)
        }
    }

    @Test
    fun aPausedSurahStaysOnTheLockScreenAfterAFinishedRange() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("held_after_range", "range-rewayat", surah = 114, verses = 6, startMs = 0L)
            val harness = createControllerHarness(repo = repo)
            val surah = sampleSurahTrack(surah = 18, source = AudioSourceKind.MAIN)
            harness.pauseSurahAt(surah, 20_000L)
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(
                    mushafRequest("range-rewayat", surah = 114, startAyah = 1).copy(
                        rangeStartSurah = 114u,
                        rangeStartAyah = 1u,
                        rangeEndSurah = 114u,
                        rangeEndAyah = 6u,
                    ),
                ),
            )
            runCurrent()
            assertEquals(FfiAudioChannel.MUSHAF, harness.controller.uiState.value.activeChannel)
            harness.engine.emitTrackEnded()
            runCurrent()
            harness.assertHoldsPaused(surah, 20_000L)
        }
    }

    @Test
    fun aPausedSurahStaysOnTheLockScreenAfterAdhkar() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val surah = sampleSurahTrack(surah = 18, source = AudioSourceKind.MAIN)
            harness.pauseSurahAt(surah, 20_000L)
            harness.controller.dispatchSuspending(
                AudioCommand.StartAdhkarSession(
                    categoryId = "morning-adhkar",
                    categoryTitle = "Morning",
                    items = listOf(FfiAdhkarItemSpec(sampleAdhkarTrack("dhikr-1", "Dhikr").toFfi(), repeatCount = 1u)),
                ),
            )
            runCurrent()
            assertEquals(FfiAudioChannel.ADHKAR, harness.controller.uiState.value.activeChannel)
            harness.controller.dispatchSuspending(AudioCommand.Stop)
            runCurrent()
            harness.assertHoldsPaused(surah, 20_000L)
        }
    }

    @Test
    fun aPausedSurahThatCannotBeLoadedAgainIsSilentUntilItIsPlayed() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("held_offline", "offline-rewayat", surah = 2, verses = 286, startMs = 0L)
            val harness = createControllerHarness(repo = repo)
            val surah = sampleSurahTrack(surah = 18, source = AudioSourceKind.MAIN)
            harness.pauseSurahAt(surah, 20_000L)
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("offline-rewayat", surah = 2, startAyah = 1)),
            )
            harness.controller.dispatchSuspending(AudioCommand.MushafStop)
            runCurrent()
            harness.engine.emitError("Source error")
            runCurrent()
            val quiet = harness.controller.uiState.value
            assertEquals(PlaybackStatus.PAUSED, quiet.status)
            assertNull(quiet.errorMessage)
            assertNull(quiet.playbackFailureNotice)
            assertEquals(20_000L, quiet.positionMs)

            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            assertEquals("load:${surah.id}:autoPlay=true", harness.engine.operationLog.last { it.startsWith("load") })
            assertEquals(20_000L, harness.engine.loadedStartPositions.last())
            harness.engine.emitError("Source error")
            runCurrent()
            assertEquals("Source error", harness.controller.uiState.value.errorMessage)
        }
    }

    @Test
    fun aPauseBeforeTheSurahIsReadyStaysAPause() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo, autoReadyOnLoad = false)
            val surah = sampleSurahTrack(surah = 67, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(surah)))
            runCurrent()
            assertTrue(harness.engine.wantsToPlay)
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            harness.engine.emitTrackReady(45_000L)
            harness.engine.emitBufferingEnded()
            runCurrent()
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertFalse(harness.engine.wantsToPlay)
            assertFalse(harness.engine.isPlaying)
        }
    }

    @Test
    fun aWordClipOrTheMicrophoneLeavesTheVersesOfThePausedSurahKnown() = runTest {
        TestBayaanRepository().use { repo ->
            val words = FakeWordBackend()
            val harness = createControllerHarness(
                repo = repo,
                wordBackend = words,
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)
            repo.cacheTimings("word", requireNotNull(track.rewayahId), surah = 2, verses = 286, startMs = 0L)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            runCurrent()
            assertTrue(harness.controller.uiState.value.isFollowAlongAvailable)

            suspend fun assertVersesGoOn(positionMs: Long, ayah: Int) {
                assertEquals(FfiAudioChannel.MAIN, harness.controller.uiState.value.activeChannel)
                harness.controller.dispatchSuspending(AudioCommand.Play)
                harness.engine.simulatedPositionMs = positionMs
                advanceTimeBy(100L)
                runCurrent()
                val state = harness.controller.uiState.value
                assertTrue(state.isFollowAlongAvailable)
                assertEquals(VerseKey(2, ayah), state.activeVerseKey)
            }

            harness.controller.dispatchSuspending(
                AudioCommand.PlayWord(VerseKey(2, 255), 1, "https://example.com/word.mp3"),
            )
            assertEquals(FfiAudioChannel.WORD, harness.controller.uiState.value.activeChannel)
            words.onEnded?.invoke()
            runCurrent()
            assertVersesGoOn(positionMs = 4_500L, ayah = 5)

            harness.controller.applyUnifiedTransition(repo.setMicActive(true), owned = true)
            assertEquals(FfiAudioChannel.MIC_ACTIVE, harness.controller.uiState.value.activeChannel)
            harness.controller.applyUnifiedTransition(repo.setMicActive(false), owned = true)
            assertVersesGoOn(positionMs = 7_500L, ayah = 8)
        }
    }
}
