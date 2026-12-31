// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.media.MushafPlayerPreferences
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.rules.TemporaryFolder

/**
 * What the Mushaf Reader's view model tests share: the test dispatcher as `Main` and a view model on a
 * staged Rust session.
 */
@OptIn(ExperimentalCoroutinesApi::class)
abstract class MushafViewModelTestBase {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    protected val testDispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(testDispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    protected fun createManagedViewModel(
        initialPage: Int,
        initialHighlightedVerse: VerseKey?,
        session: com.bayaan.nativeapp.core.StagedRustSession,
        playerBridge: PlayerBridge = InMemoryPlayerBridge(),
        initialSystemDark: Boolean = false,
        initialAppearanceMode: AppearanceMode? = null,
    ): Pair<ViewModelStore, MushafViewModel> {
        val store = ViewModelStore()
        val vm = ViewModelProvider(
            store,
            MushafViewModel.factory(
                initialPage = initialPage,
                initialHighlightedVerse = initialHighlightedVerse,
                repository = session.repository,
                playerBridge = playerBridge,
                initialSystemDark = initialSystemDark,
                initialAppearanceMode = initialAppearanceMode,
                readingAidsStore = EngineReadingAidsStore(testDispatcher) { session.nativeEngine.engine }, // @ai
            ),
        )[MushafViewModel::class.java]
        return store to vm
    }

    // @ai-start
    /** Saves a recording of all 114 surahs as the Mushaf's, as choosing it in the options does. */
    protected suspend fun chooseMushafRecording(session: com.bayaan.nativeapp.core.StagedRustSession) {
        val recording = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.rewayahId == RewayahId.HAFS && it.serverUrl.isNotBlank() && it.surahList.size == 114
        }
        MushafPlayerPreferences.update(session.repository) { it.copy(rewayatId = recording.id) }
    }

    protected fun AudioCommand.PlayMushafFromVerse.range() = rangeStart!! to rangeEnd!!
    // @ai-end
}

// @ai-start
/** Captures commands; like the real player it changes no state until a session is published. */
internal class RecordingPlayerBridge : PlayerBridge {
    val commands = mutableListOf<AudioCommand>()
    override val uiState = MutableStateFlow(PlayerUiState())
    override val miniPlayerState = MutableStateFlow(MiniPlayerState())
    override val activeVerseKey = MutableStateFlow<VerseKey?>(null)

    override fun dispatch(command: AudioCommand) {
        commands += command
    }

    fun singleStart(): AudioCommand.PlayMushafFromVerse =
        commands.filterIsInstance<AudioCommand.PlayMushafFromVerse>().single()

    fun playMushaf(
        entry: VerseKey,
        hafsKeys: List<String> = listOf(entry.asKeyString()),
        status: PlaybackStatus = PlaybackStatus.PLAYING,
        range: Pair<VerseKey, VerseKey>? = null,
        verseRepeat: Int = 1,
        channel: FfiAudioChannel = FfiAudioChannel.MUSHAF,
        hasTimings: Boolean = status != PlaybackStatus.LOADING,
        paused: Boolean = status == PlaybackStatus.PAUSED,
        ignoredStart: String? = null,
        rewayatId: String = "playing",
    ) {
        uiState.value = PlayerUiState(
            activeSource = AudioSourceKind.MUSHAF.takeIf { channel == FfiAudioChannel.MUSHAF },
            activeChannel = channel,
            status = status,
            mushafState = FfiMushafPlaybackSnapshot(
                active = true,
                paused = paused,
                rewayatId = rewayatId,
                reciterId = null,
                reciterName = "",
                currentSurah = entry.surah.toUShort(),
                currentAyah = entry.ayah.toUShort(),
                rate = 1.0f,
                inBasmalaIntro = false,
                hasTimestamps = hasTimings,
                numberingMode = FfiTimingNumberingMode.HAFS,
                currentVerseKeys = hafsKeys,
                currentVerseLabel = entry.asKeyString(),
                rangeStartSurah = range?.first?.surah?.toUShort(),
                rangeStartAyah = range?.first?.ayah?.toUShort(),
                rangeEndSurah = range?.second?.surah?.toUShort(),
                rangeEndAyah = range?.second?.ayah?.toUShort(),
                verseRepeatCount = verseRepeat.toUInt(),
                rangeRepeatCount = 1u,
                versePlayCount = 1u,
                rangePlayCount = 1u,
                durationMs = 0uL,
                positionMs = 0uL,
                ignoredStartVerseKey = ignoredStart,
            ),
        )
    }
}
// @ai-end
