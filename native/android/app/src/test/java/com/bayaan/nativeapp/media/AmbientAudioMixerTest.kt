// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.TestBayaanRepository
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AmbientAudioMixerTest {

    @Test
    fun queueEndHoldsTheSoundAndTheNextPlayBringsItBack() = runTest {
        val backend = RecordingBackend()
        val mixer = AmbientAudioMixer(backend = backend, scope = backgroundScope, fadeDurationMs = 0L)
        mixer.setAmbient(AmbientSound.RAIN, enabled = true, volume = 0.5f)

        mixer.syncWithPrimaryPlayback(isPrimaryPlaying = false, primaryDidEnd = true)

        assertTrue(mixer.state.value.isEnabled)
        assertTrue(mixer.state.value.isPausedWithMain)
        assertFalse(mixer.state.value.isAudible)
        assertFalse(backend.isPlaying)

        mixer.syncWithPrimaryPlayback(isPrimaryPlaying = true)

        assertTrue(mixer.state.value.isAudible)
        assertTrue(backend.isPlaying)
        assertEquals(0.5f, backend.lastVolume, 0.001f)
        assertEquals(1, backend.loadCount)
    }

    @Test
    fun pauseAllAmbientFromRustFadesOutThenKeepsTheSoundEnabled() = runTest {
        TestBayaanRepository().use { repo ->
            val backend = RecordingBackend()
            val mixer = AmbientAudioMixer(backend = backend, scope = backgroundScope, fadeDurationMs = 500L)
            mixer.setAmbient(AmbientSound.OCEAN, enabled = true, volume = 0.4f)
            advanceTimeBy(600L)

            val snapshot = repo.audioUnifiedSnapshot()
            mixer.applyUnifiedTransition(
                snapshot.copy(
                    effects = listOf(FfiUnifiedAudioEffect.PauseAllAmbient),
                ),
            )
            runCurrent()
            assertTrue(mixer.state.value.isFadingOut)
            assertTrue(backend.isPlaying)

            advanceTimeBy(600L)
            assertFalse(mixer.state.value.isFadingOut)
            assertFalse(backend.isPlaying)
            assertTrue(mixer.state.value.isEnabled)
            assertEquals(AmbientSound.OCEAN, mixer.state.value.sound)
        }
    }

    @Test
    fun playingAgainDuringTheFadeOutRestoresTheVolume() = runTest {
        val backend = RecordingBackend()
        val mixer = AmbientAudioMixer(backend = backend, scope = backgroundScope, fadeDurationMs = 500L)
        mixer.setAmbient(AmbientSound.RAIN, enabled = true, volume = 0.5f)
        advanceTimeBy(600L)

        mixer.syncWithPrimaryPlayback(isPrimaryPlaying = false, primaryDidEnd = true)
        advanceTimeBy(200L)
        mixer.syncWithPrimaryPlayback(isPrimaryPlaying = true)
        advanceTimeBy(600L)

        assertTrue(mixer.state.value.isAudible)
        assertFalse(mixer.state.value.isFadingOut)
        assertTrue(backend.isPlaying)
        assertEquals(0.5f, backend.lastVolume, 0.001f)
    }

    @Test
    fun changingTheVolumeWhileTheRecitationIsPausedStaysSilent() = runTest {
        val backend = RecordingBackend()
        val mixer = AmbientAudioMixer(backend = backend, scope = backgroundScope, fadeDurationMs = 0L)
        mixer.setAmbient(AmbientSound.RAIN, enabled = true, volume = 0.5f)
        mixer.syncWithPrimaryPlayback(isPrimaryPlaying = false)

        mixer.setAmbient(AmbientSound.RAIN, enabled = true, volume = 0.7f)

        assertFalse(backend.isPlaying)
        assertTrue(mixer.state.value.isPausedWithMain)
        assertEquals(0.7f, mixer.state.value.volume, 0.001f)

        mixer.syncWithPrimaryPlayback(isPrimaryPlaying = true)
        assertTrue(backend.isPlaying)
        assertEquals(0.7f, backend.lastVolume, 0.001f)

        // Tapping the sound itself (same volume) still starts a preview.
        mixer.syncWithPrimaryPlayback(isPrimaryPlaying = false)
        mixer.setAmbient(AmbientSound.RAIN, enabled = true, volume = 0.7f)
        assertTrue(backend.isPlaying)
    }

    private class RecordingBackend : AmbientAudioBackend {
        var lastVolume: Float = 0f
        var isPlaying: Boolean = false
        var loadCount: Int = 0

        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) {
            loadCount++
            lastVolume = initialVolume
            isPlaying = playWhenReady
        }

        override fun setVolume(volume: Float) {
            lastVolume = volume
        }

        override fun pause() {
            isPlaying = false
        }

        override fun resume() {
            isPlaying = true
        }

        override fun stop() {
            isPlaying = false
        }

        override fun release() = Unit
    }
}
