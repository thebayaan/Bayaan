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
import com.bayaan.nativeapp.core.WordClip
import com.bayaan.nativeapp.core.WordClipStatus
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

/** The recording of a single word on the player's word channel, as the word screens show and stop it. */
@Stable
interface WordClipPlayer {
    /** The word asked for last and how far its recording got, or null once it ended. */
    val clip: WordClip?

    fun stop()
}

private object SilentWordClipPlayer : WordClipPlayer {
    override val clip: WordClip? = null

    override fun stop() = Unit
}

private class BridgeWordClipPlayer(
    private val bridge: PlayerBridge,
    current: State<WordClip?>,
) : WordClipPlayer {
    override val clip: WordClip? by current

    override fun stop() = bridge.dispatch(AudioCommand.StopWord)
}

@Composable
fun rememberWordClipPlayer(): WordClipPlayer {
    val context = LocalContext.current
    val bridge = remember(context) { (context.applicationContext as? BayaanApplication)?.playerBridge }
        ?: return SilentWordClipPlayer
    val clip = remember(bridge) { bridge.uiState.map { it.wordClip }.distinctUntilChanged() }
        .collectAsStateWithLifecycle(initialValue = remember(bridge) { bridge.uiState.value.wordClip })
    return remember(bridge, clip) { BridgeWordClipPlayer(bridge, clip) }
}

/** Plays or stops a word, and stops what it played when it leaves the screen (`hooks/useWordAudio.ts`). */
internal class WordClipControl(private val clip: () -> WordClipPlayer) {
    private var started = false

    /** Null while the word is at rest; [WordClipStatus.FAILED] until it is tried again. */
    fun statusOf(verseKey: VerseKey, position: Int): WordClipStatus? =
        clip().clip?.takeIf { it.verseKey == verseKey && it.position == position }?.status

    fun toggle(verseKey: VerseKey, position: Int, startClip: () -> Unit) {
        val status = statusOf(verseKey, position)
        if (status == WordClipStatus.LOADING || status == WordClipStatus.PLAYING) {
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

/** What the play button of a word says (`components/sheets/verse-actions/WordCard.tsx`); [idle] at rest. */
internal fun wordClipLabel(status: WordClipStatus?, strings: BayaanStrings, idle: String): String = when (status) {
    WordClipStatus.LOADING -> strings.get("common:status.loading", "Loading...")
    WordClipStatus.PLAYING -> strings.get("common:actions.pause", "Pause")
    WordClipStatus.FAILED -> strings.get("sheets:wordView.audioFailed", "Couldn't play")
    null -> idle
}
