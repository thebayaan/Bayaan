package com.bayaan.nativeapp.ui.player.sheets

import com.bayaan.core.ffi.FfiAmbientSoundId
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.media.AmbientAudioBackend
import com.bayaan.nativeapp.media.AmbientAudioMixer
import com.bayaan.nativeapp.ui.player.PlayerFormat
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Live M4 single-sound Ambient verification covering all 7 canonical bundled MP3 soundscapes,
 * Rust `FfiAmbientSoundId` bidirectional mapping, [AmbientAudioMixer] `pauseWithMain` /
 * `stopSamplingIfPrimaryIdle` / `setFocusDucked` / `isPausedForMic`, and localized volume formatting.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class AmbientMixerStateTest {

    private class RecordingAmbientBackend : AmbientAudioBackend {
        val loadedUris = mutableListOf<String>()
        var lastVolume: Float = 0f
        var pauseCount: Int = 0
        var resumeCount: Int = 0
        var stopCount: Int = 0

        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) {
            loadedUris += uri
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

    @Test
    fun hasAllSevenCanonicalBundledSoundscapesInOrderAndRoundTripsRustFfi() {
        assertEquals(
            listOf("rain", "forest", "ocean", "stream", "thunder", "fireplace", "wind"),
            AmbientSound.entries.map { it.id },
        )
        assertEquals(
            listOf(
                "rain.mp3",
                "forest.mp3",
                "ocean.mp3",
                "stream.mp3",
                "thunder.mp3",
                "fireplace.mp3",
                "wind.mp3",
            ),
            AmbientSound.entries.map { it.bundledFileName },
        )
        assertEquals(AmbientSound.DEFAULT_VOLUME, 0.30f, 0.0001f)

        AmbientSound.entries.forEach { sound ->
            assertEquals("asset:///audio/ambient/${sound.bundledFileName}", sound.assetUri)
            assertEquals(sound, AmbientSound.fromId(sound.id))
            assertEquals(sound, AmbientSound.fromFfi(sound.toFfi()))
        }
        assertNull(AmbientSound.fromId("masjid"))
        assertNull(AmbientSound.fromId(null))
        assertEquals(7, FfiAmbientSoundId.entries.size)
    }

    @Test
    fun singleSoundMixerEnforcesExclusiveSelectionAndClampsVolume() = runTest {
        val backend = RecordingAmbientBackend()
        val mixer = AmbientAudioMixer(
            backend = backend,
            scope = backgroundScope,
            fadeDurationMs = 0L,
        )

        assertFalse(mixer.hasMediaSession)
        assertFalse(mixer.requestsAudioFocus)
        assertFalse(mixer.state.value.isEnabled)
        assertFalse(mixer.state.value.isAudible)

        mixer.setAmbient(AmbientSound.RAIN, enabled = true, volume = 0.65f)
        assertTrue(mixer.state.value.isEnabled)
        assertTrue(mixer.state.value.isAudible)
        assertEquals(AmbientSound.RAIN, mixer.state.value.sound)
        assertEquals(0.65f, mixer.state.value.volume, 0.0001f)
        assertEquals(0.65f, backend.lastVolume, 0.0001f)
        assertEquals(listOf(AmbientSound.RAIN.assetUri), backend.loadedUris)

        // Switching to Forest replaces Rain (single sound active at a time)
        mixer.setAmbient(AmbientSound.FOREST, enabled = true, volume = 4.0f)
        assertEquals(AmbientSound.FOREST, mixer.state.value.sound)
        assertEquals(1.0f, mixer.state.value.volume, 0.0001f)
        assertEquals(AmbientSound.FOREST.assetUri, backend.loadedUris.last())

        // Negative volume clamps to 0f
        mixer.setVolume(-2.0f)
        assertEquals(0f, mixer.state.value.volume, 0.0001f)
        assertEquals(0f, backend.lastVolume, 0.0001f)
    }

    @Test
    fun pauseWithMainAndStopSamplingIfPrimaryIdleAndMicGatingWorkOverLiveRustTransitions() = runTest {
        TestBayaanRepository().use { repo ->
            val backend = RecordingAmbientBackend()
            val mixer = AmbientAudioMixer(
                backend = backend,
                scope = backgroundScope,
                fadeDurationMs = 0L,
            )

            // Drive mixer through live Rust UnifiedAudioState transition
            val rainTransition = repo.audioSetAmbient(FfiAmbientSoundId.RAIN, 0.50f, enabled = true)
            assertTrue(mixer.applyUnifiedTransition(rainTransition))
            assertEquals(AmbientSound.RAIN, mixer.state.value.sound)
            assertTrue(mixer.state.value.isAudible)

            // pauseWithMain == true pauses when primary pauses, resumes when primary plays
            mixer.syncWithPrimaryPlayback(isPrimaryPlaying = false)
            assertTrue(mixer.state.value.isPausedWithMain)
            assertFalse(mixer.state.value.isAudible)

            mixer.syncWithPrimaryPlayback(isPrimaryPlaying = true)
            assertFalse(mixer.state.value.isPausedWithMain)
            assertTrue(mixer.state.value.isAudible)

            // Focus duck applies 0.40x without mutating slider volume
            mixer.setFocusDucked(true)
            assertEquals(0.50f, mixer.state.value.volume, 0.0001f)
            assertEquals(0.50f * AmbientAudioMixer.DUCK_MULTIPLIER, backend.lastVolume, 0.0001f)
            mixer.setFocusDucked(false)
            assertEquals(0.50f, backend.lastVolume, 0.0001f)

            // Exclusive MicActive pauses ambient without clearing selected sound
            val micOn = repo.setMicActive(true)
            mixer.applyUnifiedTransition(micOn)
            assertTrue(mixer.state.value.isPausedForMic)
            assertFalse(mixer.state.value.isAudible)

            val micOff = repo.setMicActive(false)
            mixer.applyUnifiedTransition(micOff)
            assertFalse(mixer.state.value.isPausedForMic)

            // Sheet dismiss stops preview sampling when primary is idle, preserves when primary plays
            mixer.setAmbient(AmbientSound.STREAM, enabled = true, volume = 0.35f)
            assertFalse(mixer.stopSamplingIfPrimaryIdle(isPrimaryActivelyPlaying = true))
            assertTrue(mixer.state.value.isEnabled)

            assertTrue(mixer.stopSamplingIfPrimaryIdle(isPrimaryActivelyPlaying = false))
            assertFalse(mixer.state.value.isEnabled)
            assertEquals(AmbientSound.STREAM, mixer.state.value.sound)

            // Switching Rain -> Ocean via audioUnifiedDispatch(SetAmbient) strictly maintains <= 1 enabled track in Rust (R1-MAJOR-3)
            val rainDispatch = repo.audioUnifiedDispatch(
                AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.45f),
            )
            mixer.applyUnifiedTransition(rainDispatch)
            assertEquals(
                listOf(FfiAmbientSoundId.RAIN),
                repo.audioUnifiedSnapshot().ambientMixer.tracks.filter { it.enabled }.map { it.soundId },
            )

            val oceanDispatch = repo.audioUnifiedDispatch(
                AudioCommand.SetAmbient(AmbientSound.OCEAN, enabled = true, volume = 0.55f),
            )
            mixer.applyUnifiedTransition(oceanDispatch)
            val enabledRustTracks = repo.audioUnifiedSnapshot().ambientMixer.tracks.filter { it.enabled }
            assertEquals(
                "Switching ambient Rain -> Ocean must leave strictly 1 enabled track in Rust UnifiedAudioState",
                listOf(FfiAmbientSoundId.OCEAN),
                enabledRustTracks.map { it.soundId },
            )
            assertEquals(AmbientSound.OCEAN, mixer.state.value.sound)
        }
    }

    @Test
    fun formatPercentLocalizesCleanlyAcrossLocales() {
        assertEquals("0%", PlayerFormat.percent(0f))
        assertEquals("45%", PlayerFormat.percent(0.45f))
        assertEquals("100%", PlayerFormat.percent(7f))
        assertEquals("0%", PlayerFormat.percent(-1f))
        assertEquals("\u0664\u0665\u066A", PlayerFormat.percent(0.45f, LanguageCode.AR))
        assertEquals("\u0967\u0966\u0966%", PlayerFormat.percent(1f, LanguageCode.HI))
    }
}
