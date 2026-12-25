package com.bayaan.nativeapp.ui.study

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

/** The recording of a single word on the player's word channel, as the word screens show and stop it. */
@Stable
interface WordClipPlayer {
    /** Verse and position of the word being played, or null. */
    val playingWord: Pair<VerseKey, Int>?

    fun stop()
}

private object SilentWordClipPlayer : WordClipPlayer {
    override val playingWord: Pair<VerseKey, Int>? = null

    override fun stop() = Unit
}

private class BridgeWordClipPlayer(
    private val bridge: PlayerBridge,
    playing: State<Pair<VerseKey, Int>?>,
) : WordClipPlayer {
    override val playingWord: Pair<VerseKey, Int>? by playing

    override fun stop() = bridge.dispatch(AudioCommand.StopWord)
}

internal fun playingWordOf(state: PlayerUiState): Pair<VerseKey, Int>? =
    state.wordState?.takeIf { it.isPlaying }?.let { it.verseKey.toAppModel() to it.position.toInt() }

@Composable
fun rememberWordClipPlayer(): WordClipPlayer {
    val context = LocalContext.current
    val bridge = remember(context) { (context.applicationContext as? BayaanApplication)?.playerBridge }
        ?: return SilentWordClipPlayer
    val playing = remember(bridge) { bridge.uiState.map(::playingWordOf).distinctUntilChanged() }
        .collectAsStateWithLifecycle(initialValue = remember(bridge) { playingWordOf(bridge.uiState.value) })
    return remember(bridge, playing) { BridgeWordClipPlayer(bridge, playing) }
}

/** Plays or stops a word, and stops what it played when it leaves the screen (`hooks/useWordAudio.ts`). */
internal class WordClipControl(private val clip: () -> WordClipPlayer) {
    private var started = false

    fun isPlaying(verseKey: VerseKey, position: Int): Boolean = clip().playingWord == (verseKey to position)

    fun toggle(verseKey: VerseKey, position: Int, startClip: () -> Unit) {
        if (isPlaying(verseKey, position)) {
            started = false
            clip().stop()
        } else {
            play(startClip)
        }
    }

    fun play(startClip: () -> Unit) {
        started = true
        startClip()
    }

    fun stopIfStarted() {
        if (!started) return
        started = false
        clip().stop()
    }
}

/** Controls the clip of the content named by [key]: a new key, or leaving the screen, stops its clip. */
@Composable
internal fun rememberWordClipControl(clip: WordClipPlayer, key: Any?): WordClipControl {
    val current = rememberUpdatedState(clip)
    val control = remember(key) { WordClipControl { current.value } }
    DisposableEffect(control) {
        onDispose { control.stopIfStarted() }
    }
    return control
}
