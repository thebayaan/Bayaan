// @ai-generated
package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.VerseKey
import java.util.Calendar
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Rule
import org.junit.rules.TemporaryFolder

/** The adhkar store over a live Rust engine, with fake players. */
abstract class AdhkarRustJniTestBase {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @After
    fun tearDown() {
        AdhkarSessionRuntime.clearForTesting()
    }

    protected class RecordingPlayerBridge : PlayerBridge {
        private val _uiState = MutableStateFlow(PlayerUiState())
        override val uiState: StateFlow<PlayerUiState> = _uiState.asStateFlow()
        private val _miniPlayerState = MutableStateFlow(MiniPlayerState())
        override val miniPlayerState: StateFlow<MiniPlayerState> = _miniPlayerState.asStateFlow()
        private val _activeVerseKey = MutableStateFlow<VerseKey?>(null)
        override val activeVerseKey: StateFlow<VerseKey?> = _activeVerseKey.asStateFlow()
        val commands: MutableList<AudioCommand> = java.util.concurrent.CopyOnWriteArrayList()

        override fun dispatch(command: AudioCommand) {
            commands += command
        }

        fun setState(state: PlayerUiState) {
            _uiState.value = state
            _miniPlayerState.value = state.miniPlayer
            _activeVerseKey.value = state.activeVerseKey
        }
    }

    protected fun localMs(dayOffset: Int, hour: Int): Long = Calendar.getInstance().apply {
        timeInMillis = 1_760_000_000_000L
        set(Calendar.HOUR_OF_DAY, hour)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
        add(Calendar.DAY_OF_MONTH, dayOffset)
    }.timeInMillis

    /** Runs [block] on a hydrated store whose clock reads `clock[0]`. */
    protected fun withClockedStore(
        name: String,
        clock: LongArray,
        block: suspend (AdhkarStore, RustAdhkarBackend, RecordingPlayerBridge) -> Unit,
    ) = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val bridge = RecordingPlayerBridge()
            val store = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { clock[0] },
                ioDispatcher = Dispatchers.Unconfined,
            )
            store.hydrate(LanguageCode.EN, heroSeed = 1L)
            try {
                block(store, backend, bridge)
            } finally {
                store.disposeUiMirror()
            }
        }
    }

    protected fun RecordingPlayerBridge.emit(status: PlaybackStatus, dhikrId: String) = setState(
        PlayerUiState(
            activeSource = AudioSourceKind.ADHKAR,
            status = status,
            currentTrack = AudioTrack(
                id = "adhkar:$dhikrId",
                source = AudioSourceKind.ADHKAR,
                title = "Morning",
                subtitle = "Dhikr",
                artist = "Adhkar",
                url = "clip.mp3",
            ),
            positionMs = 1_000L,
            durationMs = 10_000L,
        ),
    )

    protected fun RecordingPlayerBridge.emitAdhkar(
        dhikrId: String,
        positionMs: Long,
        status: PlaybackStatus = PlaybackStatus.PLAYING,
    ) {
        emit(status, dhikrId)
        setState(uiState.value.copy(positionMs = positionMs, durationMs = 45_000L))
    }

    protected val RecordingPlayerBridge.starts: List<AudioCommand.StartAdhkarSession>
        get() = commands.filterIsInstance<AudioCommand.StartAdhkarSession>()

    protected fun AudioCommand.StartAdhkarSession.startTrackId(): String = items[startIndex].track.id

    protected fun AdhkarStore.currentDhikrId(): String? =
        coordinator.session.value?.let { it.items[it.index.toInt()].dhikrId }

    protected fun AdhkarStore.sessionStatus(): FfiAdhkarPlaybackStatus? = coordinator.session.value?.status

    protected fun freshCoordinator(backend: AdhkarBackend, bridge: PlayerBridge, clock: LongArray) =
        AdhkarPlaybackCoordinator(
            backend = backend,
            playerBridge = bridge,
            clockMs = { clock[0] },
            ioDispatcher = Dispatchers.Unconfined,
        )
}
