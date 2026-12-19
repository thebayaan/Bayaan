package com.bayaan.nativeapp.ui.player.sheets

import com.bayaan.core.ffi.FfiAudioEffect
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.ui.player.PlayerFormat
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Live host-JNI tests verifying Rust-owned `RepeatStudioController` directly via
 * [TestBayaanRepository] (`audioRepeatStudioStart`, `audioRepeatStudioAttachTimings`,
 * `audioRepeatStudioTick`, `audioRepeatStudioStop`, `audioRepeatStudioSnapshot`) and
 * [RepeatStudioUiState.fromFfi] projection.
 */
class RepeatStudioStateTest {

    private fun sampleSurahTrack(surah: Int): AudioTrack = AudioTrack(
        id = "main-surah-$surah",
        source = AudioSourceKind.MAIN,
        title = "Surah $surah",
        subtitle = "Hafs A'n Assem",
        artist = "Mishary Rashid Alafasy",
        url = "https://cdn.bayaan.app/audio/alafasy/${surah.toString().padStart(3, '0')}.mp3",
        durationMs = 120_000L,
        surah = surah,
        ayah = 1,
        reciterId = "alafasy",
        rewayahId = "alafasy-hafs",
    )

    @Test
    fun startClampsOutOfRangeBoundsAndProjectsSnapshotCleanly() = runTest {
        TestBayaanRepository().use { repo ->
            repo.audioUnifiedLoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = listOf(sampleSurahTrack(1)),
                startIndex = 0,
                autoPlay = true,
            )
            repo.audioUnifiedOnTrackReady(AudioSourceKind.MAIN, 45_000L)

            val rawFatiha = (1..7).map { ayah ->
                val from = (ayah - 1L) * 4_000L
                FfiRawAyahTiming(1u, ayah.toUShort(), from.toULong(), (from + 4_000L).toULong(), 4_000uL)
            }
            val startTransition = repo.audioRepeatStudioStart(
                FfiRepeatStudioRequest(
                    source = AudioSourceKind.MAIN.toFfi(),
                    surah = 1u,
                    fromAyah = 99u,
                    toAyah = 2u,
                    verseRepeatCount = 2u,
                    rangeRepeatCount = 3u,
                    rewayatId = "alafasy-hafs",
                    reciterRewayahName = "Hafs A'n Assem",
                    mushafRewayah = RewayahId.HAFS.toFfi(),
                    rawTimings = rawFatiha,
                    seekToStart = true,
                ),
            )

            val ui = RepeatStudioUiState.fromFfi(repo.audioRepeatStudioSnapshot())
            assertTrue(ui.isActive)
            assertEquals(1, ui.surah)
            assertEquals(7, ui.fromAyah)
            assertEquals(7, ui.toAyah)
            assertEquals(2, ui.verseRepeatCount)
            assertEquals(3, ui.rangeRepeatCount)
            assertFalse(ui.pendingInitialSeek)

            // Initial seek to ayah 7 (24_000 ms) was emitted by Rust
            val initialSeek = startTransition.effects
                .filterIsInstance<FfiUnifiedAudioEffect.Coordinator>()
                .map { it.effect }
                .filterIsInstance<FfiAudioEffect.SeekToMs>()
                .firstOrNull()
            assertEquals(24_000uL, initialSeek?.positionMs)

            repo.audioRepeatStudioStop()
            assertFalse(RepeatStudioUiState.fromFfi(repo.audioRepeatStudioSnapshot()).isActive)
        }
    }

    @Test
    fun infiniteLoopVerseNeverCompletesAndDeferredFromAyahSeeksOnAttach() = runTest {
        TestBayaanRepository().use { repo ->
            repo.audioUnifiedLoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = listOf(sampleSurahTrack(2)),
                startIndex = 0,
                autoPlay = true,
            )
            repo.audioUnifiedOnTrackReady(AudioSourceKind.MAIN, 600_000L)

            // Start uncached Surah 2 range 255..255 with infinite verse repeat (0)
            repo.audioRepeatStudioStart(
                FfiRepeatStudioRequest(
                    source = AudioSourceKind.MAIN.toFfi(),
                    surah = 2u,
                    fromAyah = 255u,
                    toAyah = 255u,
                    verseRepeatCount = 0u,
                    rangeRepeatCount = 1u,
                    rewayatId = "uncached-set",
                    reciterRewayahName = "Hafs A'n Assem",
                    mushafRewayah = RewayahId.HAFS.toFfi(),
                    rawTimings = emptyList(),
                    seekToStart = true,
                ),
            )

            val pendingSnap = RepeatStudioUiState.fromFfi(repo.audioRepeatStudioSnapshot())
            assertTrue(pendingSnap.isActive)
            assertTrue(pendingSnap.pendingInitialSeek)
            assertEquals(0, pendingSnap.verseRepeatCount)

            val rawSurah2 = (1..286).map { ayah ->
                val from = 1_000L + (ayah - 1L) * 1_000L
                FfiRawAyahTiming(2u, ayah.toUShort(), from.toULong(), (from + 1_000L).toULong(), 1_000uL)
            }
            val expected255Ms = 1_000UL + 254UL * 1_000UL

            val attachTransition = repo.audioRepeatStudioAttachTimings(
                surah = 2,
                rewayatId = "uncached-set",
                reciterRewayahName = "Hafs A'n Assem",
                rawTimings = rawSurah2,
            )
            val deferredSeek = attachTransition.effects
                .filterIsInstance<FfiUnifiedAudioEffect.Coordinator>()
                .map { it.effect }
                .filterIsInstance<FfiAudioEffect.SeekToMs>()
                .firstOrNull()
            assertNotNull("Expected deferred initial seek to 2:255 on timing attach", deferredSeek)
            assertEquals(expected255Ms, deferredSeek?.positionMs)

            val settled = RepeatStudioUiState.fromFfi(repo.audioRepeatStudioSnapshot())
            assertFalse(settled.pendingInitialSeek)
            assertEquals(expected255Ms.toLong(), settled.pendingSeekTargetMs)

            // Land seek, then cross end of 2:255 repeatedly -> always seeks back (never completes)
            repo.audioRepeatStudioTick(AudioSourceKind.MAIN, expected255Ms.toLong() + 50L, nowMs = 2_000L, enforceSeekSettle = true)
            assertNull(RepeatStudioUiState.fromFfi(repo.audioRepeatStudioSnapshot()).pendingSeekTargetMs)

            val loopBack = repo.audioRepeatStudioTick(
                source = AudioSourceKind.MAIN,
                positionMs = expected255Ms.toLong() + 920L,
                nowMs = 2_900L,
                enforceSeekSettle = true,
            )
            val loopSeek = loopBack.effects
                .filterIsInstance<FfiUnifiedAudioEffect.Coordinator>()
                .map { it.effect }
                .filterIsInstance<FfiAudioEffect.SeekToMs>()
                .firstOrNull()
            assertEquals(expected255Ms, loopSeek?.positionMs)
            assertTrue(RepeatStudioUiState.fromFfi(repo.audioRepeatStudioSnapshot()).isActive)
        }
    }

    @Test
    fun repeatModeCycleMatchesRustCoordinatorOrder() = runTest {
        assertEquals(RepeatMode.ALL, PlayerFormat.nextRepeatMode(RepeatMode.OFF))
        assertEquals(RepeatMode.ONE, PlayerFormat.nextRepeatMode(RepeatMode.ALL))
        assertEquals(RepeatMode.OFF, PlayerFormat.nextRepeatMode(RepeatMode.ONE))
        assertEquals(RepeatMode.OFF, PlayerFormat.nextRepeatMode(RepeatMode.AYAH_RANGE))

        TestBayaanRepository().use { repo ->
            repo.audioUnifiedLoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = listOf(sampleSurahTrack(1)),
                startIndex = 0,
                autoPlay = true,
            )
            val t1 = repo.audioCycleRepeatMode()
            assertEquals(com.bayaan.core.models.RepeatMode.ALL, t1.playbackState.repeatMode)
            val t2 = repo.audioCycleRepeatMode()
            assertEquals(com.bayaan.core.models.RepeatMode.ONE, t2.playbackState.repeatMode)
            val t3 = repo.audioCycleRepeatMode()
            assertEquals(com.bayaan.core.models.RepeatMode.OFF, t3.playbackState.repeatMode)
        }
    }
}
