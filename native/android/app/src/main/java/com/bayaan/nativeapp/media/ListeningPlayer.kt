package com.bayaan.nativeapp.media

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.extractor.DefaultExtractorsFactory

/** Imported files whose format names no length and has no index: the player can only estimate both. */
internal val EXTENSIONS_WITHOUT_LENGTH = setOf("aac", "adts", "amr", "awb")

/** The one player for recitations, verse audio and adhkar. */
@OptIn(UnstableApi::class)
internal fun createListeningPlayer(context: Context): ExoPlayer {
    val attributes = AudioAttributes.Builder()
        .setUsage(C.USAGE_MEDIA)
        .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
        .build()
    // Without this a seek in a raw AAC or AMR recording goes back to its start.
    val extractors = DefaultExtractorsFactory().setConstantBitrateSeekingEnabled(true)
    // Sole OS AudioManager focus owner is AudioFocusCoordinator (driven by Rust
    // ConfigureAudioSession), so ExoPlayer runs with handleAudioFocus = false and
    // handleAudioBecomingNoisy = false (handled via becomingNoisyReceiver -> Rust).
    return ExoPlayer.Builder(context)
        .setMediaSourceFactory(DefaultMediaSourceFactory(context, extractors))
        .setAudioAttributes(attributes, /* handleAudioFocus = */ false)
        .setHandleAudioBecomingNoisy(false)
        .setWakeMode(C.WAKE_MODE_LOCAL)
        .build()
}
