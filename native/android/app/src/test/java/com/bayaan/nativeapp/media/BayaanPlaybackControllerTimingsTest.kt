// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMappedAyahTiming
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiTimingSetClass
import com.bayaan.core.ffi.FfiWordTimingSegment
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.TimingLoadStatus
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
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

/** Verse timings, their numbering and Repeat Studio in the main player. */
@OptIn(ExperimentalCoroutinesApi::class)
class BayaanPlaybackControllerTimingsTest : BayaanPlaybackControllerTestBase() {

    // ── 2c. Listening History, Files of Queue Tracks & Uploads ───────────────

    @Test
    fun noVerseIsMarkedWithoutTimingsOrWithFollowAlongOff() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("follow_along"), "timestamps_v5.db").absolutePath)
            repo.timestampsCacheSurahJson("timed", 2, buildSurahTimestampsJson(286, 0L, 1_000L), "r2")
            val harness = createControllerHarness(repo = repo)
            suspend fun playAt(rewayahId: String, positionMs: Long) {
                val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, rewayahId = rewayahId)
                harness.controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track.copy(id = "$rewayahId-2"))),
                )
                runCurrent()
                harness.controller.loadLiveTimestamps(rewayahId, 2, "Hafs A'n Assem", RewayahId.HAFS)
                harness.engine.simulatedPositionMs = positionMs
                harness.controller.syncPositionNow()
            }

            playAt("untimed", 2_500L)
            assertNull(harness.controller.activeVerseKey.value)
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            assertNull(harness.controller.activeVerseKey.value)

            playAt("timed", 2_500L)
            assertEquals(VerseKey(2, 3), harness.controller.activeVerseKey.value)

            repo.updatePreferences { it.copy(followAlongEnabled = false) }
            runCurrent()
            assertNull(harness.controller.activeVerseKey.value)
            harness.engine.simulatedPositionMs = 3_500L
            harness.controller.syncPositionNow()
            assertNull(harness.controller.activeVerseKey.value)
            assertNull(harness.controller.uiState.value.activeMappedAyah)
            assertNull(harness.controller.uiState.value.recitedAyah)

            // The car still names the verse, and nothing is marked in the app.
            harness.controller.dispatchSuspending(AudioCommand.SetCarMode(true))
            harness.controller.syncPositionNow()
            assertEquals(4, harness.controller.uiState.value.recitedAyah)
            assertNull(harness.controller.activeVerseKey.value)
            harness.controller.dispatchSuspending(AudioCommand.SetCarMode(false))

            repo.updatePreferences { it.copy(followAlongEnabled = true) }
            runCurrent()
            harness.controller.syncPositionNow()
            assertEquals(VerseKey(2, 4), harness.controller.activeVerseKey.value)
        }
    }

    @Test
    fun theMainPlayerNumbersVerseUnitsInTheRewayahOfItsRecitation() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("main_units", "units-rewayat", surah = 2, verses = 286, startMs = 0L)
            val warsh = ReciterRewayah(
                id = "units-rewayat",
                reciterId = "alafasy",
                name = "Warsh",
                rewayahId = RewayahId.WARSH,
                style = RecitationStyle.MURATTAL,
                serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
                surahTotal = 114,
                surahList = (1..114).toList(),
                hasTimestamps = true,
            )
            val harness = createControllerHarness(
                repo = OneReciterRepository(repo, Reciter("alafasy", "Mishary Alafasy", null, null, listOf(warsh))),
            )
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, rewayahId = "units-rewayat")
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            runCurrent()
            harness.engine.simulatedPositionMs = 2_500L
            harness.controller.syncPositionNow()

            val state = harness.controller.uiState.value
            assertEquals(RewayahId.WARSH, state.recitedRewayah)
            assertEquals(VerseKey(2, 3), state.activeVerseKey)
            // Warsh 2:1 is Hafs 2:1 and 2:2.
            assertEquals(listOf("2:2"), state.activeMappedAyah?.unitKeys)
            assertEquals("the car names the verse as the reciter counts it", 2, state.recitedAyah)
        }
    }

    // ── 2c. Repeats, Channels, Shown Texts, Sleep Timer & Ambient Sound ───────

    @Test
    fun playFromAVerseWithoutTimingsSaysWhyNothingHappens() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("no_timings"), "timestamps_v5.db").absolutePath)
            val harness = createControllerHarness(repo = repo)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MAIN,
                    listOf(sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, rewayahId = "no-timings")),
                    autoPlay = false,
                ),
            )
            harness.controller.dispatchSuspending(AudioCommand.SeekToAyah(4))
            assertNull(harness.controller.uiState.value.activeNotice)
            harness.controller.dispatchSuspending(AudioCommand.SeekToAyah(4, play = true))
            assertEquals("Verse tracking unavailable", harness.controller.uiState.value.activeNotice?.title)
        }
    }

    @Test
    fun everyHafsVerseOfARecitedVerseIsMarked() {
        val warsh = FfiMappedAyahTiming(
            surah = 2u,
            entryAyah = 1u,
            timestampFromMs = 0uL,
            timestampToMs = 1_000uL,
            durationMs = 1_000uL,
            reciterVerseKey = "2:1",
            primaryHafsAyah = 1u,
            primaryHafsKey = "2:1",
            hafsKeys = listOf("2:1", "2:2"),
            unitKeys = emptyList(),
            displayLabel = null,
        )
        val state = PlayerUiState(
            activeChannel = FfiAudioChannel.MAIN,
            activeVerseKey = VerseKey(2, 1),
            activeMappedAyah = warsh,
        )
        assertEquals(setOf(VerseKey(2, 1), VerseKey(2, 2)), state.activeVerseKeys)
        assertTrue(state.copy(activeVerseKey = null).activeVerseKeys.isEmpty())
    }

    // ── 3. #503 Channel Handover (Main <-> Adhkar <-> Mushaf) ─────────────────

    @Test
    fun missingVerseTimingsAreToldAndAFailedLoadCanBeTriedAgain() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("retry"), "timestamps_v5.db").absolutePath)
            val stream = ReciterRewayah(
                id = "retry-rewayat",
                reciterId = "alafasy",
                name = "Hafs",
                rewayahId = RewayahId.HAFS,
                style = RecitationStyle.MURATTAL,
                serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
                surahTotal = 114,
                surahList = (1..114).toList(),
                hasTimestamps = true,
                timestampsSurahList = listOf(2),
            )
            var json: String? = null
            val harness = createControllerHarness(
                repo = OneReciterRepository(repo, Reciter("alafasy", "Mishary Alafasy", null, null, listOf(stream))),
                timestampsCdnFetcher = TimestampsCdnFetcher { json },
            )
            suspend fun load(surah: Int) {
                val track = sampleSurahTrack(surah = surah, source = AudioSourceKind.MAIN, rewayahId = "retry-rewayat")
                harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
                runCurrent()
            }

            load(3)
            assertEquals(TimingLoadStatus.NOT_COVERED, harness.controller.uiState.value.timingLoadStatus)

            load(2)
            assertEquals(TimingLoadStatus.FAILED, harness.controller.uiState.value.timingLoadStatus)
            assertTrue(harness.controller.uiState.value.isVerseTrackingUnavailable)

            json = buildSurahTimestampsJson(286, 0L, 1_000L)
            harness.controller.retryFailedTimestamps()
            runCurrent()

            assertEquals(TimingLoadStatus.READY, harness.controller.uiState.value.timingLoadStatus)
            assertTrue(harness.controller.uiState.value.isFollowAlongAvailable)
            assertFalse(harness.controller.uiState.value.isVerseTrackingUnavailable)
        }
    }

    @Test
    fun playingFromAVerseUnitWithoutTimingsAsksForThemAgain() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(
                File(tempFolder.newFolder("unit-retry"), "timestamps_v5.db").absolutePath,
            )
            var fetches = 0
            val harness = createControllerHarness(
                repo = repo,
                timestampsCdnFetcher = TimestampsCdnFetcher {
                    fetches += 1
                    null
                },
            )
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, rewayahId = "retry-rewayat")
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            runCurrent()
            val fetchesAfterLoad = fetches
            assertTrue(fetchesAfterLoad > 0)

            harness.controller.dispatchSuspending(AudioCommand.SeekToRewayahUnit("2:1", RewayahId.HAFS, 1))
            runCurrent()

            assertEquals(fetchesAfterLoad + 1, fetches)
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
    fun aRepeatOfTheSurahBeforeGoesBackToItAndItsVerse() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("repeat_before", "alafasy-hafs", surah = 111, verses = 5, startMs = 0L)
            val harness = createControllerHarness(repo = repo)
            val queue = listOf(111, 110).map { sampleSurahTrack(surah = it, source = AudioSourceKind.MAIN) }
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, queue, startIndex = 1))
            runCurrent()
            assertEquals(110, harness.controller.uiState.value.currentTrack?.surah)

            // What Repeat Settings send when the next surah began while they were open.
            harness.controller.dispatchSuspending(AudioCommand.SelectQueueIndex(0))
            val request = repeatRequest(AudioSourceKind.MAIN, surah = 111, from = 3, to = 3)
            harness.controller.dispatchSuspending(AudioCommand.StartRepeatStudio(request.copy(rawTimings = emptyList())))
            runCurrent()

            val state = harness.controller.uiState.value
            assertEquals(111, state.currentTrack?.surah)
            assertTrue(state.repeatStudio.isActive)
            assertEquals(2_000L, harness.engine.currentPositionMs)
            assertTrue(harness.engine.isPlaying)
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
}
