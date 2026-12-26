// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioUnitTarget
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Mushaf player: starts, repeats and its verse timings. */
@OptIn(ExperimentalCoroutinesApi::class)
class BayaanPlaybackControllerMushafTest : BayaanPlaybackControllerTestBase() {

    // ── 2. Live UnifiedAudioState Transport, Queue & SeekBy Accumulation ──────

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

            harness.controller.dispatchSuspending(
                AudioCommand.PlayMushafFromVerse(
                    start = VerseKey(1, 7),
                    reciterId = rewayah.reciterId,
                    rewayatId = rewayah.id,
                    startUnit = warshHalf(6),
                    rangeStartUnit = warshHalf(6),
                    rangeEndUnit = warshHalf(7),
                ),
            )
            val request = harness.controller.lastMushafRequest
            assertEquals(warshHalf(6), request?.startUnit)
            assertEquals(warshHalf(6), request?.rangeStartUnit)
            assertEquals(warshHalf(7), request?.rangeEndUnit)
        }
    }

    // ── 2b. Command Order, Saved Session & Focus on Plain Mushaf Queues ───────

    @Test
    fun downloadedMushafTimingsStartTheRecitation() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("mushaf_download"), "timestamps_v5.db").absolutePath)
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher { buildSurahTimestampsJson(83, 0L, 1_000L) },
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )

            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("downloaded-rewayat", surah = 36, startAyah = 5)),
            )
            runCurrent()

            val state = harness.controller.uiState.value
            assertEquals(true, state.mushafState?.hasTimestamps)
            assertEquals(PlaybackStatus.PLAYING, state.status)
            assertTrue(harness.engine.isPlaying)
            assertEquals(4_000L, harness.engine.loadedStartPositions.last())
        }
    }

    @Test
    fun mushafTimingsThatArriveWhileTheMainPlayerPlaysDoNotInterruptItAndTheVerseCanBeResumed() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("mushaf_late"), "timestamps_v5.db").absolutePath)
            val download = CompletableDeferred<Unit>()
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher { url ->
                    if ("late-rewayat" !in url) return@TimestampsCdnFetcher null
                    download.await()
                    buildSurahTimestampsJson(83, 0L, 1_000L)
                },
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            val mainTrack = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("late-rewayat", surah = 36, startAyah = 5)),
            )
            runCurrent()
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack)))
            runCurrent()

            download.complete(Unit)
            runCurrent()
            assertEquals(FfiAudioChannel.MAIN, harness.controller.uiState.value.activeChannel)
            assertEquals(listOf(mainTrack.id), harness.engine.loadedTrackIds)
            assertTrue(harness.engine.isPlaying)
            assertEquals(true, harness.controller.uiState.value.mushafState?.paused)

            harness.controller.dispatchSuspending(AudioCommand.MushafResume)
            runCurrent()
            assertEquals(FfiAudioChannel.MUSHAF, harness.controller.uiState.value.activeChannel)
            assertEquals("mushaf:late-rewayat:36", harness.engine.loadedTrackIds.last())
            assertEquals(4_000L, harness.engine.loadedStartPositions.last())
            assertTrue(harness.engine.isPlaying)
        }
    }

    @Test
    fun startingAnUncachedMushafSurahStopsTheOldRecitationAtOnce() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("mushaf_switch"), "timestamps_v5.db").absolutePath)
            assertEquals(
                286,
                repo.timestampsCacheSurahJson("switch-rewayat", 2, buildSurahTimestampsJson(286, 0L, 1_000L), "r2"),
            )
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher { CompletableDeferred<String?>().await() },
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("switch-rewayat", surah = 2, startAyah = 1)),
            )
            runCurrent()
            assertTrue(harness.engine.isPlaying)

            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("switch-rewayat", surah = 36, startAyah = 1)),
            )
            runCurrent()
            assertEquals(PlaybackStatus.LOADING, harness.controller.uiState.value.status)
            assertFalse(harness.engine.isPlaying)
        }
    }

    @Test
    fun theMushafPlayerKeepsItsReciterAndSpeed() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("mushaf_preferences_session"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository
            val defaultReciterId = repo.observePreferences().value.reciterId
            val rewayah = repo.getReciters()
                .filter { it.id != defaultReciterId }
                .flatMap { it.rewayat }
                .first { it.rewayahId == RewayahId.HAFS && 1 in it.surahList }
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("mushaf_preferences"), "timestamps_v5.db").absolutePath)
            assertEquals(7, repo.timestampsCacheSurahJson(rewayah.id, 1, buildSurahTimestampsJson(7, 0L, 1_000L), "r2"))
            repo.setPreference(
                MushafPlayerPreferences.KEY,
                """{"state":{"rewayatId":"${rewayah.id}","reciterName":"","rate":0.75,"savedVerseRepeatCount":2},"version":1}""",
            )
            val harness = createControllerHarness(repo = repo)

            harness.controller.dispatchSuspending(AudioCommand.PlayMushafFromVerse(start = VerseKey(1, 1)))
            runCurrent()
            assertEquals(rewayah.id, harness.controller.uiState.value.mushafState?.rewayatId)
            assertEquals(0.75f, harness.controller.uiState.value.mushafState?.rate ?: 0f, 0.001f)

            harness.controller.dispatchSuspending(AudioCommand.MushafSetRate(1.25f))
            harness.controller.dispatchSuspending(AudioCommand.MushafStop)
            runCurrent()
            harness.controller.dispatchSuspending(AudioCommand.PlayMushafFromVerse(start = VerseKey(1, 1)))
            runCurrent()
            assertEquals(1.25f, harness.controller.uiState.value.mushafState?.rate ?: 0f, 0.001f)
            assertEquals(2, MushafPlayerPreferences.load(repo).verseRepeatCount)
        }
    }

    // ── 2c. Repeats, Channels, Shown Texts, Sleep Timer & Ambient Sound ───────

    @Test
    fun aRepeatInTheMushafStartsAtItsFirstVerse() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("mushaf_repeat", "repeat-rewayat", surah = 2, verses = 286, startMs = 0L)
            val harness = createControllerHarness(repo = repo)
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("repeat-rewayat", surah = 2, startAyah = 200)),
            )
            runCurrent()

            harness.controller.dispatchSuspending(
                AudioCommand.StartRepeatStudio(repeatRequest(AudioSourceKind.MUSHAF, surah = 2, from = 5, to = 7)),
            )
            runCurrent()

            val state = harness.controller.uiState.value
            assertEquals(VerseKey(2, 5), state.activeVerseKey)
            assertEquals(PlaybackStatus.PLAYING, state.status)
            assertEquals(2u, state.mushafState?.verseRepeatCount)
            assertEquals(7u.toUShort(), state.mushafState?.rangeEndAyah)
            assertEquals(4_000L, harness.engine.currentPositionMs)
            assertTrue(harness.engine.isPlaying)
        }
    }

    /** Warsh divides Hafs 1:7 into its own verses 6 and 7, which start at 33.2 s and 37.64 s here. */
    @Test
    fun oneVerseOfADividedHafsVersePlaysAndRepeatsAlone() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheWarshTimings()
            repo.updatePreferences { it.copy(rewayah = RewayahId.WARSH) }
            val harness = createControllerHarness(repo = repo)
            runCurrent()

            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(warshRequest().copy(startUnit = warshHalf(7))),
            )
            runCurrent()
            assertEquals(37_640L, harness.engine.currentPositionMs)

            val repeat = repeatRequest(AudioSourceKind.MUSHAF, surah = 1, from = 7, to = 7)
                .copy(rangeStartUnit = warshHalf(6), rangeEndUnit = warshHalf(6))
            harness.controller.dispatchSuspending(AudioCommand.StartRepeatStudio(repeat))
            runCurrent()
            assertEquals(33_200L, harness.engine.currentPositionMs)

            // A later repeat of the whole Hafs verse keeps no unit of the one before.
            harness.controller.dispatchSuspending(
                AudioCommand.StartRepeatStudio(repeat.copy(rangeStartUnit = null, rangeEndUnit = null)),
            )
            assertNull(harness.controller.lastMushafRequest?.startUnit)
            assertNull(harness.controller.lastMushafRequest?.rangeEndUnit)
        }
    }

    @Test
    fun aRunningMushafSessionFollowsTheMushafShown() = runTest {
        TestBayaanRepository().use { repo ->
            val shown = mutableListOf<RewayahId>()
            val recording = object : BayaanRepository by repo {
                override suspend fun mushafPlayerSetDisplayedRewayah(rewayah: RewayahId): FfiUnifiedAudioTransition {
                    shown += rewayah
                    return repo.mushafPlayerSetDisplayedRewayah(rewayah)
                }
            }
            repo.cacheWarshTimings()
            val harness = createControllerHarness(repo = recording)
            runCurrent()
            repo.updatePreferences { it.copy(rewayah = RewayahId.WARSH) }
            runCurrent()
            assertEquals("no session yet", emptyList<RewayahId>(), shown)

            harness.controller.dispatchSuspending(AudioCommand.StartMushafPlayback(warshRequest()))
            runCurrent()
            val positionMs = harness.engine.currentPositionMs
            repo.updatePreferences { it.copy(rewayah = RewayahId.HAFS) }
            runCurrent()

            assertEquals(listOf(RewayahId.HAFS), shown)
            assertEquals(positionMs, harness.engine.currentPositionMs)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
        }
    }

    @Test
    fun aReaderShowingAnotherRewayahNumbersTheVersesUntilItCloses() = runTest {
        TestBayaanRepository().use { repo ->
            val shown = mutableListOf<RewayahId>()
            val recording = object : BayaanRepository by repo {
                override suspend fun mushafPlayerSetDisplayedRewayah(rewayah: RewayahId): FfiUnifiedAudioTransition {
                    shown += rewayah
                    return repo.mushafPlayerSetDisplayedRewayah(rewayah)
                }
            }
            repo.cacheWarshTimings()
            val controller = createControllerHarness(repo = recording).controller
            runCurrent()
            controller.dispatchSuspending(AudioCommand.MushafShowRewayah("first", RewayahId.WARSH))
            assertEquals(RewayahId.WARSH, controller.displayedMushafRewayah)
            controller.dispatchSuspending(AudioCommand.StartMushafPlayback(warshRequest()))
            runCurrent()

            // A link to a third rewayah: the next reader opens before the first one is gone.
            controller.dispatchSuspending(AudioCommand.MushafShowRewayah("second", RewayahId.QALUN))
            controller.dispatchSuspending(AudioCommand.MushafShowRewayah("first", null))
            assertEquals(listOf(RewayahId.QALUN), shown)
            // The saved one counts again only once that reader closes.
            repo.updatePreferences { it.copy(rewayah = RewayahId.SHUBAH) }
            runCurrent()
            assertEquals(RewayahId.QALUN, controller.displayedMushafRewayah)
            controller.dispatchSuspending(AudioCommand.MushafShowRewayah("second", null))
            assertEquals(listOf(RewayahId.QALUN, RewayahId.SHUBAH), shown)
        }
    }

    @Test
    fun aMushafStartGetsTheTimingVoteThatTheMainPlayerAskedFor() = runTest {
        TestBayaanRepository().use { repo ->
            val rewayatId = "warsh-shared-vote"
            repo.cacheTimings("shared_vote", rewayatId, surah = 1, verses = 7, startMs = 0L)
            assertEquals("warsh", repo.timingRememberRewayah(rewayatId, "Warsh A'n Nafi'"))
            val warshVerseCounts = mapOf(
                106 to 5, 107 to 6, 99 to 9, 101 to 10, 96 to 20, 73 to 18,
                58 to 21, 71 to 30, 57 to 28, 67 to 31, 89 to 32, 31 to 33,
            )
            val network = CompletableDeferred<Unit>()
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher { url ->
                    network.await()
                    val surah = Regex("""/(\d{1,3})\.json""").find(url)?.groupValues?.get(1)?.toIntOrNull()
                    surah?.let { warshVerseCounts[it] }?.let { buildSurahTimestampsJson(it, 0L, 1_000L) }
                },
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MAIN,
                    listOf(sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN, rewayahId = rewayatId)),
                ),
            )
            runCurrent()
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(
                    mushafRequest(rewayatId, surah = 1, startAyah = 1).copy(reciterRewayahName = "Warsh A'n Nafi'"),
                ),
            )
            runCurrent()
            assertEquals(PlaybackStatus.LOADING, harness.controller.uiState.value.status)

            network.complete(Unit)
            runCurrent()
            assertEquals(FfiAudioChannel.MUSHAF, harness.controller.uiState.value.activeChannel)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
        }
    }

    @Test
    fun timingsOfAnotherSurahDoNotStopTheOnesTheMushafWaitsFor() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("other_surah"), "timestamps_v5.db").absolutePath)
            val download = CompletableDeferred<Unit>()
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher {
                    download.await()
                    buildSurahTimestampsJson(83, 0L, 1_000L)
                },
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("two-surahs", surah = 36, startAyah = 1)),
            )
            runCurrent()
            harness.controller.applyCdnTimestampsJson("two-surahs", 1, buildSurahTimestampsJson(7, 0L, 1_000L))
            download.complete(Unit)
            runCurrent()
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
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
            // The reader shows its own reason, so there is no general notice besides.
            assertNull(harness.controller.uiState.value.playbackFailureNotice)
            assertNotNull(harness.controller.uiState.value.mushafPlaybackError)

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

    @Test
    fun outdatedTimingsPlayWhenTheDownloadFailsButAreNotStoredAgain() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("outdated_timings"), "timestamps_v5.db").absolutePath)
            var stored = 0
            val outdated = object : BayaanRepository by repo {
                override fun timestampsLocalSurahStatus(rewayatId: String, surah: Int) =
                    repo.timestampsLocalSurahStatus(rewayatId, surah).copy(isFresh = false)

                override suspend fun mushafPlayerProvideTimestampsJson(
                    rewayatId: String,
                    surah: Int,
                    json: String,
                ): FfiUnifiedAudioTransition {
                    stored++
                    return repo.mushafPlayerProvideTimestampsJson(rewayatId, surah, json)
                }
            }
            var downloads = 0
            val harness = createControllerHarness(
                repo = outdated,
                timestampsCdnFetcher = TimestampsCdnFetcher {
                    downloads++
                    null
                },
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("outdated-rewayat", surah = 36, startAyah = 3)),
            )
            repo.timestampsCacheSurahJson("outdated-rewayat", 36, buildSurahTimestampsJson(83, 0L, 1_000L), "r2")
            runCurrent()

            assertEquals(1, downloads)
            assertEquals(0, stored)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertEquals(2_000L, harness.engine.currentPositionMs)
            assertNull(harness.controller.uiState.value.mushafPlaybackError)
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

            // On a surah's first verse Previous has nowhere to go, as in the RN app.
            harness.controller.dispatchSuspending(AudioCommand.MushafPreviousVerse)
            runCurrent()
            assertEquals(2u.toUShort(), harness.controller.uiState.value.mushafState?.currentSurah)
            assertEquals(1u.toUShort(), harness.controller.uiState.value.mushafState?.currentAyah)

            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest(rewayatId, surah = 1, startAyah = 7)),
            )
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

    /** The timings of Al-Fatihah and of the surahs that settle the stream's numbering. */
    private suspend fun TestBayaanRepository.cacheWarshTimings() {
        configureTimestampsCacheDb(File(tempFolder.newFolder("warsh_units"), "timestamps_v5.db").absolutePath)
        val fixtures = File("../../crates/bayaan-audio/tests/fixtures/timings/warsh-14")
        for (surah in listOf(1, 96, 99, 101, 106, 107)) {
            timestampsCacheSurahJson("14", surah, File(fixtures, "%03d.json".format(surah)).readText(), "r2")
        }
    }

    private fun warshRequest() = mushafRequest("14", surah = 1, startAyah = 7)
        .copy(reciterRewayahName = "Warsh A'n Nafi'", mushafRewayah = RewayahId.WARSH.toFfi())

    private fun warshHalf(ayah: Int) = FfiAudioUnitTarget(
        rewayah = RewayahId.WARSH.toFfi(),
        surah = 1u,
        ayah = ayah.toUShort(),
        hafsFirstAyah = 7u,
        hafsLastAyah = 7u,
    )

    @Test
    fun playAfterTheEndOfSurahTimerGoesOnWithTheNextSurah() = runTest {
        for (isTimedAgain in listOf(false, true)) {
            TestBayaanRepository().use { repo ->
                repo.cacheTimings("timer_1_$isTimedAgain", "alafasy-hafs", surah = 1, verses = 7, startMs = 0L)
                repo.timestampsCacheSurahJson("alafasy-hafs", 2, buildSurahTimestampsJson(286, 0L, 1_000L), "r2")
                val harness = createControllerHarness(repo = repo)
                val mushaf = { requireNotNull(harness.controller.uiState.value.mushafState) }
                val endOfSurah = AudioCommand.SetSleepTimer(durationMs = null, stopAtEndOfSurah = true)
                harness.controller.dispatchSuspending(
                    AudioCommand.StartMushafPlayback(mushafRequest("alafasy-hafs", surah = 1, startAyah = 7)),
                )
                harness.controller.dispatchSuspending(endOfSurah)
                harness.engine.emitTrackEnded()
                runCurrent()
                assertTrue(mushaf().paused)
                assertEquals(1, mushaf().currentSurah.toInt())

                if (isTimedAgain) harness.controller.dispatchSuspending(endOfSurah)
                harness.controller.dispatchSuspending(AudioCommand.MushafResume)
                runCurrent()
                assertEquals(2, mushaf().currentSurah.toInt())
                assertFalse(mushaf().paused)
                assertTrue(harness.engine.isPlaying)
                assertEquals(isTimedAgain, harness.controller.uiState.value.sleepTimer.stopAtEndOfSurah)
            }
        }
    }

    @Test
    fun playAfterTheTimerAtTheEndOfTheChosenRangePlaysItAgain() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("timer_range", "alafasy-hafs", surah = 1, verses = 7, startMs = 0L)
            val harness = createControllerHarness(repo = repo)
            val request = mushafRequest("alafasy-hafs", surah = 1, startAyah = 1)
                .copy(rangeStartSurah = 1u, rangeStartAyah = 1u, rangeEndSurah = 1u, rangeEndAyah = 7u)
            harness.controller.dispatchSuspending(AudioCommand.StartMushafPlayback(request))
            harness.controller.dispatchSuspending(AudioCommand.SetSleepTimer(durationMs = null, stopAtEndOfSurah = true))
            harness.engine.emitTrackEnded()
            runCurrent()

            harness.controller.dispatchSuspending(AudioCommand.MushafResume)
            runCurrent()
            assertEquals(true, harness.controller.uiState.value.mushafState?.active)
            assertTrue(harness.engine.isPlaying)
        }
    }
}
