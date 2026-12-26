package com.bayaan.nativeapp.hifz

import android.content.Context
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.nativeapp.core.AudioFocusCoordinator
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers

/**
 * Compile-time audio capture factory compiled into default Android builds
 * (`bayaanEnableAndroidRecitation=false`).
 *
 * Keeps default production Release & Debug APKs/AABs 100% free of microphone capture
 * classes and audio-recording permission references.
 *
 * Signature mirrors `src/recitationOptIn/` where `audioFocusCoordinator` and `onSetMicActive`
 * are standalone-only hooks (always `null` when capture is coordinated by
 * [HifzRecitationController]).
 */
object PlatformAudioCaptureFactory {
    /** `false` in default builds where Android live recitation is disabled. */
    const val IS_OPT_IN_COMPILED: Boolean = false

    @Suppress("UNUSED_PARAMETER")
    fun create(
        context: Context,
        audioFocusCoordinator: AudioFocusCoordinator? = null,
        onSetMicActive: ((Boolean) -> FfiUnifiedAudioTransition?)? = null,
        isRecitationAvailable: () -> Boolean = { RecitationAvailability.isRecitationAvailable },
        ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    ): AudioCaptureSource = DisabledAudioCaptureSource
}
