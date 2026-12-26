// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.nativeapp.core.AdhkarTrackControls
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.toFfi
import java.io.File
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import org.junit.Rule
import org.junit.rules.TemporaryFolder

/** The controller over a live Rust engine, with fake players. */
@OptIn(ExperimentalCoroutinesApi::class)
abstract class BayaanPlaybackControllerTestBase {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    protected data class ControllerHarness(
        val controller: BayaanPlaybackController,
        val engine: FakePrimaryPlaybackEngine,
        val lockScreen: RecordingLockScreenSink,
        val ambientBackend: FakeAmbientAudioBackend,
        val ambientMixer: AmbientAudioMixer,
        val focusCoordinator: NoOpAudioFocusCoordinator,
    )

    protected fun TestScope.createControllerHarness(
        repo: BayaanRepository,
        autoReadyOnLoad: Boolean = true,
        timestampsCdnFetcher: TimestampsCdnFetcher? = null,
        timingVoteTimeoutMs: Long = BayaanPlaybackController.SET_CLASS_VOTE_TIMEOUT_MS,
        ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
        clockMs: () -> Long = { 10_000L },
        // @ai-start
        sessionHistory: PlaybackHistorySource? = null,
        playerText: PlayerTextLocalizer = PlayerTextLocalizer(repo),
        lockScreenArtwork: LockScreenArtworkResolver? = null,
        wordBackend: WordPlaybackBackend = NoOpWordPlaybackBackend,
        // @ai-end
    ): ControllerHarness {
        val engine = FakePrimaryPlaybackEngine(autoReadyOnLoad = autoReadyOnLoad)
        val lockScreen = RecordingLockScreenSink()
        val ambientBackend = FakeAmbientAudioBackend()
        val ambientMixer = AmbientAudioMixer(
            backend = ambientBackend,
            scope = backgroundScope,
            fadeDurationMs = 0L,
        )
        val focusCoordinator = NoOpAudioFocusCoordinator()
        val controller = BayaanPlaybackController(
            repository = repo,
            primaryEngine = engine,
            lockScreenSink = lockScreen,
            ambientMixer = ambientMixer,
            scope = backgroundScope,
            audioFocusCoordinator = focusCoordinator,
            timestampsCdnFetcher = timestampsCdnFetcher,
            pollIntervalMs = 50L,
            sleepTimerTickIntervalMs = 1_000L,
            timingVoteTimeoutMs = timingVoteTimeoutMs,
            ioDispatcher = ioDispatcher,
            clockMs = clockMs,
            // @ai-start
            sessionHistory = sessionHistory,
            playerText = playerText,
            lockScreenArtwork = lockScreenArtwork,
            wordBackend = wordBackend,
            // @ai-end
        )
        return ControllerHarness(
            controller = controller,
            engine = engine,
            lockScreen = lockScreen,
            ambientBackend = ambientBackend,
            ambientMixer = ambientMixer,
            focusCoordinator = focusCoordinator,
        )
    }

    /** Answers for downloads and addresses without a catalogue. */
    protected class DownloadsRepository(
        private val delegate: BayaanRepository,
        private val remoteUrl: String,
        var downloadedFile: String? = null,
    ) : BayaanRepository by delegate {
        override suspend fun resolveLocalSurahPath(reciterId: String, rewayatId: String?, surahId: Int): String? =
            downloadedFile

        override suspend fun buildSurahTrack(surahId: Int, reciterId: String, rewayahId: String?): AudioTrack =
            AudioTrack(
                id = "$reciterId:$rewayahId:$surahId",
                source = AudioSourceKind.MAIN,
                title = "",
                subtitle = "",
                artist = "",
                url = remoteUrl,
                surah = surahId,
                reciterId = reciterId,
                rewayahId = rewayahId,
            )
    }

    /** A catalogue with one reciter. */
    protected class OneReciterRepository(
        private val delegate: BayaanRepository,
        private val reciter: Reciter,
    ) : BayaanRepository by delegate {
        override suspend fun getReciter(reciterId: String): Reciter? = reciter.takeIf { it.id == reciterId }
    }

    protected suspend fun TestBayaanRepository.cacheTimings(
        folder: String,
        rewayatId: String,
        surah: Int,
        verses: Int,
        startMs: Long,
    ) {
        configureTimestampsCacheDb(File(tempFolder.newFolder(folder), "timestamps_v5.db").absolutePath)
        timestampsCacheSurahJson(rewayatId, surah, buildSurahTimestampsJson(verses, startMs, 1_000L), "r2")
    }

    protected fun repeatRequest(source: AudioSourceKind, surah: Int, from: Int, to: Int) = FfiRepeatStudioRequest(
        source = source.toFfi(),
        surah = surah.toUShort(),
        fromAyah = from.toUShort(),
        toAyah = to.toUShort(),
        verseRepeatCount = 2u,
        rangeRepeatCount = 1u,
        rewayatId = "alafasy-hafs",
        reciterRewayahName = "Hafs A'n Assem",
        mushafRewayah = RewayahId.HAFS.toFfi(),
        rawTimings = (1..10).map { ayah ->
            FfiRawAyahTiming(
                surah = surah.toUShort(),
                ayah = ayah.toUShort(),
                timestampFromMs = (ayah * 1_000L).toULong(),
                timestampToMs = (ayah * 1_000L + 1_000L).toULong(),
                durationMs = 1_000uL,
            )
        },
        seekToStart = true,
    )

    protected fun mushafRequest(rewayatId: String, surah: Int, startAyah: Int) = FfiMushafPlaybackRequest(
        rewayatId = rewayatId,
        reciterName = "Mishary Alafasy",
        serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
        surah = surah.toUShort(),
        startAyah = startAyah.toUShort(),
        rangeStartSurah = null,
        rangeStartAyah = null,
        rangeEndSurah = null,
        rangeEndAyah = null,
        verseRepeat = 1u,
        rangeRepeat = 1u,
        rate = 1.0f,
        reciterRewayahName = "Hafs A'n Assem",
        mushafRewayah = RewayahId.HAFS.toFfi(),
        reciterId = "alafasy",
    )

    protected fun sampleSurahTrack(
        surah: Int,
        source: AudioSourceKind,
        rewayahId: String = "alafasy-hafs",
        durationMs: Long = 45_000L,
    ): AudioTrack = AudioTrack(
        id = "${source.name.lowercase()}-surah-$surah",
        source = source,
        title = "Surah $surah",
        subtitle = "Hafs A'n Assem",
        artist = "Mishary Rashid Alafasy",
        url = "https://cdn.bayaan.app/audio/alafasy/${surah.toString().padStart(3, '0')}.mp3",
        durationMs = durationMs,
        surah = surah,
        ayah = 1,
        reciterId = "alafasy",
        rewayahId = rewayahId,
    )

    protected fun sampleAdhkarTrack(id: String, title: String): AudioTrack = AudioTrack(
        id = id,
        source = AudioSourceKind.ADHKAR,
        title = title,
        subtitle = "Morning Adhkar",
        artist = "Hisnul Muslim",
        url = "dhikr_$id.mp3",
        durationMs = 20_000L,
    )

    protected fun buildSurahTimestampsJson(
        verseCount: Int,
        firstAyahStartMs: Long,
        ayahStepMs: Long,
    ): String {
        val entries = (1..verseCount).joinToString(",") { ayah ->
            val start = firstAyahStartMs + (ayah - 1L) * ayahStepMs
            val end = start + ayahStepMs
            """{"ayah":$ayah,"timestamp_from":$start,"timestamp_to":$end}"""
        }
        return "[$entries]"
    }

    protected data class RecordedLockScreenUpdate(
        val metadata: LockScreenMetadata,
        val capabilities: RemoteCapabilities,
        val channel: FfiAudioChannel,
        val adhkarTrackControls: AdhkarTrackControls?,
        val carMode: Boolean,
    )

    protected class RecordingLockScreenSink : LockScreenSink {
        val updates = mutableListOf<RecordedLockScreenUpdate>()
        var clearCount: Int = 0
            private set

        override fun updateLockScreen(
            metadata: LockScreenMetadata,
            capabilities: RemoteCapabilities,
        ) {
            updates += RecordedLockScreenUpdate(
                metadata = metadata,
                capabilities = capabilities,
                channel = RemoteCapabilitiesMapper.sourceToChannel(metadata.source),
                adhkarTrackControls = null,
                carMode = false,
            )
        }

        override fun updateLockScreen(
            metadata: LockScreenMetadata,
            capabilities: RemoteCapabilities,
            channel: FfiAudioChannel,
            adhkarTrackControls: AdhkarTrackControls?,
            carMode: Boolean,
        ) {
            updates += RecordedLockScreenUpdate(
                metadata = metadata,
                capabilities = capabilities,
                channel = channel,
                adhkarTrackControls = adhkarTrackControls,
                carMode = carMode,
            )
        }

        override fun clearLockScreen() {
            clearCount++
        }

        fun clearRecordedHistory() {
            updates.clear()
            clearCount = 0
        }
    }

    protected class FakePrimaryPlaybackEngine(
        private val autoReadyOnLoad: Boolean = true,
    ) : PrimaryPlaybackEngine {
        private var listener: PrimaryPlaybackEngine.Listener? = null

        // @ai-start
        /** Reports buffering from inside the load call, as ExoPlayer does. */
        var buffersOnLoad: Boolean = false
        // @ai-end

        var simulatedPositionMs: Long = 0L
        var simulatedDurationMs: Long = 45_000L
        var playbackRate: Float = 1.0f
            private set
        var volume: Float = 1.0f
            private set

        // @ai-start
        val loadedTracks = mutableListOf<AudioTrack>()
        // @ai-end
        val loadedTrackIds = mutableListOf<String>()
        val loadedStartPositions = mutableListOf<Long>()
        val seeks = mutableListOf<Long>()
        val operationLog = mutableListOf<String>()

        var pauseCount: Int = 0
            private set
        var resumeCount: Int = 0
            private set
        var stopCount: Int = 0
            private set

        override val currentPositionMs: Long
            get() = simulatedPositionMs

        override val durationMs: Long
            get() = simulatedDurationMs

        override var isPlaying: Boolean = false
            private set

        override var wantsToPlay: Boolean = false
            private set

        // @ai-start
        override var hasEnded: Boolean = false
            private set
        // @ai-end

        override fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean) {
            // @ai-start
            loadedTracks += track
            // @ai-end
            loadedTrackIds += track.id
            loadedStartPositions += startPositionMs
            simulatedPositionMs = startPositionMs
            hasEnded = false
            simulatedDurationMs = track.durationMs ?: simulatedDurationMs
            wantsToPlay = autoPlay
            isPlaying = autoPlay && autoReadyOnLoad
            operationLog += "load:${track.id}:autoPlay=$autoPlay"
            // @ai-start
            if (buffersOnLoad) listener?.onBufferingChanged(true)
            // @ai-end
            if (autoReadyOnLoad) {
                listener?.onTrackReady(simulatedDurationMs)
            }
        }

        override fun pause() {
            pauseCount++
            wantsToPlay = false
            isPlaying = false
            operationLog += "pause"
        }

        override fun pauseAndResetToStart() {
            pause()
            seekTo(0L)
        }

        override fun resume() {
            resumeCount++
            hasEnded = false
            wantsToPlay = true
            isPlaying = true
            operationLog += "resume"
        }

        override fun seekTo(positionMs: Long) {
            seeks += positionMs
            hasEnded = false
            simulatedPositionMs = positionMs
            operationLog += "seek:$positionMs"
        }

        override fun stop() {
            stopCount++
            wantsToPlay = false
            isPlaying = false
            simulatedPositionMs = 0L
            operationLog += "stop"
        }

        override fun setPlaybackRate(rate: Float) {
            playbackRate = rate
            operationLog += "rate:$rate"
        }

        override fun setVolume(volume: Float) {
            this.volume = volume
            operationLog += "setVolume:$volume"
        }

        override fun setListener(listener: PrimaryPlaybackEngine.Listener?) {
            this.listener = listener
        }

        override fun release() {
            listener = null
        }

        fun emitTrackReady(durationMs: Long) {
            simulatedDurationMs = durationMs
            isPlaying = wantsToPlay
            listener?.onTrackReady(durationMs)
        }

        // @ai-start
        fun emitBufferingEnded() {
            listener?.onBufferingChanged(false)
        }
        // @ai-end

        fun emitTrackEnded() {
            hasEnded = true
            wantsToPlay = false
            isPlaying = false
            listener?.onTrackEnded()
        }

        // @ai-start
        fun emitExternalPause() {
            wantsToPlay = false
            isPlaying = false
            listener?.onExternalPause()
        }
        // @ai-end

        fun emitError(message: String) {
            wantsToPlay = false
            isPlaying = false
            listener?.onPlaybackError(message)
        }
    }

    protected class FakeAmbientAudioBackend : AmbientAudioBackend {
        var lastLoadedUri: String? = null
        var lastVolume: Float = 0f
        var pauseCount: Int = 0
        var resumeCount: Int = 0
        var stopCount: Int = 0

        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) {
            lastLoadedUri = uri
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
}
