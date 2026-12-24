package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.core.ffi.FfiSuperCategorySection
import com.bayaan.core.models.AudioSourceKind as FfiAudioSourceKind
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.media.AmbientAudioBackend
import com.bayaan.nativeapp.media.AmbientAudioMixer
import com.bayaan.nativeapp.media.BayaanPlaybackController
import com.bayaan.nativeapp.media.NoOpLockScreenSink
import com.bayaan.nativeapp.media.PrimaryPlaybackEngine
import java.io.File
import java.util.Calendar
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Authentic live host-JNI verification of the Rust-backed Adhkar & Tasbeeh domain:
 * - Verified v9 catalog: **29 super-categories** (13 Main + 16 Other), **134 subcategories**,
 *   **412 adhkar items**
 * - All **58 dark/light illustration PNGs** (`adhkar-images/<superId>-{dark,light}.png`)
 * - All **425 bundled MP3s** (`406` regular + `19` evening) and **13 active evening overrides**
 * - Tasbeeh increment / target completion / reset & Morning-vs-Evening count key isolation
 *   persisted strictly in Rust `UserDb` (zero `SharedPreferences`)
 * - Saved Adhkar toggle & Play-All queue persisted strictly in Rust `UserDb`
 * - Play-All & single-card audio session transitions, manual swipe switching, `PlaybackStatus.ENDED`,
 *   `LOADING -> PLAYING` transitions, seek persistence, per-dhikr repeat isolation, and live
 *   [BayaanPlaybackController] Quran vs Adhkar channel isolation
 * - Canonical Rust/iOS RN-v2 migration JSON schemas (`adhkar-settings-v1` & `adhkar-session-v1`)
 * - Multi-segment Arabic Quran block separation & Latin translation/transliteration spacing
 */
class AdhkarRustJniTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @After
    fun tearDown() {
        AdhkarSessionRuntime.clearForTesting()
    }

    private class RecordingPlayerBridge : PlayerBridge {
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

    private object TestNoOpAmbientBackend : AmbientAudioBackend {
        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) = Unit
        override fun setVolume(volume: Float) = Unit
        override fun pause() = Unit
        override fun resume() = Unit
        override fun stop() = Unit
        override fun release() = Unit
    }

    private class FakePrimaryPlaybackEngine : PrimaryPlaybackEngine {
        private var listener: PrimaryPlaybackEngine.Listener? = null
        override var currentPositionMs: Long = 0L
        override var durationMs: Long = 30_000L
        override var isPlaying: Boolean = false
        var lastLoadedTrack: AudioTrack? = null
        var stopCount: Int = 0

        override fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean) {
            lastLoadedTrack = track
            currentPositionMs = startPositionMs
            durationMs = 30_000L
            isPlaying = autoPlay
        }

        fun emitReady() {
            listener?.onTrackReady(durationMs)
        }

        override fun pause() {
            isPlaying = false
            listener?.onPlaybackStateChanged(PlaybackStatus.PAUSED, durationMs)
        }

        override fun resume() {
            isPlaying = true
            listener?.onPlaybackStateChanged(PlaybackStatus.PLAYING, durationMs)
        }

        override fun seekTo(positionMs: Long) {
            currentPositionMs = positionMs
        }

        override fun stop() {
            stopCount += 1
            isPlaying = false
            listener?.onPlaybackStateChanged(PlaybackStatus.IDLE, 0L)
        }

        override fun setPlaybackRate(rate: Float) = Unit

        override fun setListener(listener: PrimaryPlaybackEngine.Listener?) {
            this.listener = listener
        }

        override fun release() {
            isPlaying = false
            listener = null
        }

        fun emitTrackEnded() {
            isPlaying = false
            listener?.onTrackEnded()
        }
    }

    @Test
    fun catalogHydratesExact29SuperCategories134Subcategories412ItemsAnd58Illustrations() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_catalog_counts"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)

            assertTrue("Adhkar catalog must match verified v9 SHA-256", backend.isVerifiedV9())

            val allSuper = backend.listSuperCategories()
            val main = backend.bentoInterleaved(FfiSuperCategorySection.MAIN)
            val other = backend.bentoInterleaved(FfiSuperCategorySection.OTHER)

            assertEquals("Expected 29 super-categories", 29, allSuper.size)
            assertEquals("Expected 13 Main super-categories", 13, main.size)
            assertEquals("Expected 16 Other super-categories", 16, other.size)

            val uniqueSubcategoryIds = LinkedHashSet<String>()
            val uniqueDhikrIds = LinkedHashSet<String>()
            for (sc in allSuper) {
                val bundle = backend.getAdhkarForSuperCategory(sc.id)
                assertTrue("Super-category ${sc.id} must have items", bundle.totalItems > 0u)
                for (group in bundle.categoryGroups) {
                    uniqueSubcategoryIds += group.categoryId
                    for (item in group.adhkar) {
                        uniqueDhikrIds += item.id
                    }
                }
            }

            assertEquals("Expected exact 134 subcategories across 29 super-categories", 134, uniqueSubcategoryIds.size)
            assertEquals("Expected exact 412 unique adhkar items", 412, uniqueDhikrIds.size)

            val illustrations = backend.allIllustrations()
            assertEquals("Expected 29 illustration pairs (58 dark/light PNGs)", 29, illustrations.size)
            val allKeys = illustrations.flatMap { listOf(it.darkKey, it.lightKey) }.toSet()
            assertEquals("Expected 58 distinct dark/light illustration keys", 58, allKeys.size)

            val imagesDir = File(session.assetsDir, "adhkar-images")
            assertTrue("Staged adhkar-images directory must exist: ${imagesDir.absolutePath}", imagesDir.isDirectory)
            for (key in allKeys) {
                val png = File(imagesDir, "$key.png")
                assertTrue("Missing bundled Bento PNG: ${png.absolutePath}", png.isFile && png.length() > 0L)
            }
        }
    }

    @Test
    fun bundledAudioAuditCovers425Mp3sAnd13ActiveEveningOverrides() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_audio_audit"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)

            val audit = backend.auditBundledAudio()
            assertEquals("Expected 425 total bundled MP3s", 425u, audit.totalBundledMp3s)
            assertEquals("Expected 406 regular MP3s", 406u, audit.regularMp3s)
            assertEquals("Expected 19 evening MP3s", 19u, audit.eveningMp3s)
            assertEquals("Expected 13 active evening overrides", 13u, audit.activeEveningOverrides)
            assertTrue(
                "Zero unbundled referenced files expected: ${audit.unbundledReferencedFiles}",
                audit.unbundledReferencedFiles.isEmpty(),
            )

            val eveningBundle = backend.getAdhkarForSuperCategory("evening-adhkar")
            val eveningItems = eveningBundle.categoryGroups.flatMap { it.adhkar }
            assertEquals(21, eveningItems.size)

            var verifiedOverrides = 0
            val audioDir = File(session.assetsDir, "audio/adhkar")
            assertTrue("Staged audio/adhkar dir must exist", audioDir.isDirectory)

            for (item in eveningItems) {
                val detailedEvening = backend.resolveAudioDetailed("evening-adhkar", item.id)
                assertNotNull("Evening audio must resolve for ${item.id}", detailedEvening)
                val resolved = detailedEvening!!
                if (resolved.isOverride) {
                    verifiedOverrides += 1
                    assertTrue("Override must be flagged as evening file", resolved.isEveningFile)
                    assertTrue("Override must be bundled", resolved.isBundled)
                    val fileName = resolved.audioFile
                    assertNotNull(fileName)
                    assertTrue(
                        "Evening override must use adhkar_evening_*.mp3, got $fileName",
                        fileName!!.startsWith("adhkar_evening_"),
                    )
                    val morningRef = backend.resolveAudioDetailed("morning-adhkar", item.id)
                    assertNotEquals(
                        "Evening override audio must differ from Morning audio for ${item.id}",
                        morningRef?.audioFile,
                        fileName,
                    )
                    assertTrue(
                        "Evening override MP3 must be staged on disk: $fileName",
                        File(audioDir, fileName).isFile,
                    )
                }
            }
            assertEquals("Expected 13 active evening overrides resolved in evening-adhkar", 13, verifiedOverrides)
        }
    }

    @Test
    fun tasbeehCounterPersistsIncrementTargetCompletionResetAndWidgetCallbackInRustUserDb() = runBlocking {
        val fixedNowMs = 1_760_000_000_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_tasbeeh_userdb"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val bridge = RecordingPlayerBridge()
            val widgetUpdates = mutableListOf<Triple<String, Int, Int>>()
            val store = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                onWidgetProgressChanged = { superId, completed, total ->
                    widgetUpdates += Triple(superId, completed, total)
                },
                ioDispatcher = Dispatchers.Unconfined,
            )
            store.hydrate(LanguageCode.EN, heroSeed = 7L)

            val morningBundle = store.loadSuperCategory("morning-adhkar")
            assertNotNull(morningBundle)
            val multiRepeatDhikr = morningBundle!!.categoryGroups
                .flatMap { it.adhkar }
                .first { it.repeatCount.toInt() >= 3 }
            val target = multiRepeatDhikr.repeatCount.toInt()

            // Morning and Evening count keys must stay strictly isolated in Rust
            val morningKey = store.countKeyFor(multiRepeatDhikr.id, "morning-adhkar")
            val eveningKey = store.countKeyFor(multiRepeatDhikr.id, "evening-adhkar")
            assertNotEquals("Morning and evening must use distinct Rust count keys", morningKey, eveningKey)

            assertEquals(0, store.countFor(multiRepeatDhikr.id, "morning-adhkar"))

            // Increment all the way to target completion
            val firstCount = store.incrementTasbeeh(multiRepeatDhikr.id, "morning-adhkar", target)
            assertEquals(1, firstCount)
            for (step in 2..target) {
                val nextCount = store.incrementTasbeeh(multiRepeatDhikr.id, "morning-adhkar", target)
                assertEquals(step, nextCount)
            }
            assertEquals(target, store.countFor(multiRepeatDhikr.id, "morning-adhkar"))
            assertEquals(0, store.countFor(multiRepeatDhikr.id, "evening-adhkar"))
            assertTrue("Widget progress callback must fire for Morning Adhkar", widgetUpdates.isNotEmpty())
            assertTrue("Completed item count must reflect target completion", widgetUpdates.last().second >= 1)

            // Verify persisted completion in UserDb via fresh AdhkarStore instance
            val reloadedStore = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            reloadedStore.hydrate(LanguageCode.EN, heroSeed = 7L)
            assertEquals(
                "Persisted Tasbeeh count must survive reload from Rust UserDb",
                target,
                reloadedStore.countFor(multiRepeatDhikr.id, "morning-adhkar"),
            )
            val summaryCompleted = backend.getAdhkarDailySummary(AdhkarLocalTime.now(fixedNowMs))
            assertTrue(
                "Reaching target count must mark completed = true in UserDb",
                summaryCompleted.entries.firstOrNull { it.dhikrKey == morningKey }?.completed == true,
            )

            // Reset clears count to 0 in Rust UserDb
            reloadedStore.resetTasbeeh(multiRepeatDhikr.id, "morning-adhkar")
            assertEquals(0, reloadedStore.countFor(multiRepeatDhikr.id, "morning-adhkar"))
            val summary = backend.getAdhkarDailySummary(AdhkarLocalTime.now(fixedNowMs))
            val persistedRow = summary.entries.firstOrNull { it.dhikrKey == morningKey }
            assertEquals(0u, persistedRow?.count ?: 0u)

            store.disposeUiMirror()
            reloadedStore.disposeUiMirror()
        }
    }

    @Test
    fun savedAdhkarToggleAndPlayAllQueuePersistStrictlyInRustUserDb() = runBlocking {
        val fixedNowMs = 1_760_000_100_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_saved_userdb"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val bridge = RecordingPlayerBridge()
            val store = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            store.hydrate(LanguageCode.EN, heroSeed = 11L)

            val morningItems = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }
            val firstId = morningItems[0].id
            val secondId = morningItems[1].id

            assertEquals(0, store.state.value.savedCount)
            assertTrue(store.toggleFavorite(firstId))
            assertTrue(store.toggleFavorite(secondId))
            assertEquals(2, store.state.value.savedCount)
            assertTrue(backend.isFavoriteDhikr(firstId))
            assertTrue(backend.isFavoriteDhikr(secondId))

            val savedQueue = backend.buildPlayAllQueueForSaved()
            assertEquals(SAVED_ADHKAR_LIST_ID, savedQueue.listId)
            assertEquals(2, savedQueue.items.size)

            // Reload fresh store from UserDb
            val reloaded = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            reloaded.hydrate(LanguageCode.EN, heroSeed = 11L)
            assertEquals(2, reloaded.state.value.savedCount)
            assertEquals(2, reloaded.loadSavedAdhkar().size)

            // Toggle first off
            assertFalse(reloaded.toggleFavorite(firstId))
            assertEquals(1, reloaded.state.value.savedCount)
            assertFalse(backend.isFavoriteDhikr(firstId))

            store.disposeUiMirror()
            reloaded.disposeUiMirror()
        }
    }

    @Test
    fun playAllSwipeEndedLoadingRecoverySeekAndPerDhikrRepeatIsolation() = runBlocking {
        val fixedNowMs = 1_760_000_200_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_playback_session"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val bridge = RecordingPlayerBridge()
            val store = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            store.hydrate(LanguageCode.EN, heroSeed = 13L)

            assertEquals(FfiPlayAllButtonState.IDLE, store.playAllButtonState("evening-adhkar"))

            // 1. Start Play-All on evening-adhkar -> dispatches StartAdhkarSession with evening MP3 overrides
            store.pressPlayAll(listId = "evening-adhkar", isSaved = false, artistLabel = "Adhkar")
            val startCmd = bridge.commands.filterIsInstance<AudioCommand.StartAdhkarSession>().lastOrNull()
            assertNotNull("Expected AudioCommand.StartAdhkarSession dispatch", startCmd)
            assertEquals("evening-adhkar", startCmd!!.categoryId)
            assertTrue(startCmd.autoPlay)
            assertTrue(startCmd.items.all { it.track.source == FfiAudioSourceKind.ADHKAR })
            assertTrue(startCmd.items.any { it.track.url.startsWith("adhkar_evening_") })
            assertEquals(FfiAdhkarPlaybackMode.ALL, store.state.value.session?.mode)
            assertEquals(FfiPlayAllButtonState.PLAYING, store.playAllButtonState("evening-adhkar"))

            val firstDhikrId = store.state.value.session!!.items[0].dhikrId
            val secondDhikrId = store.state.value.session!!.items[1].dhikrId
            val thirdDhikrId = store.state.value.session!!.items[2].dhikrId

            // Emit PLAYING on Media3 -> transitions LOADING -> PLAYING
            bridge.setState(
                PlayerUiState(
                    activeSource = AudioSourceKind.ADHKAR,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = AudioTrack(
                        id = "adhkar:$firstDhikrId",
                        source = AudioSourceKind.ADHKAR,
                        title = "Evening Adhkar",
                        subtitle = "",
                        artist = "Adhkar",
                        url = "adhkar_evening_1.mp3",
                    ),
                    positionMs = 4_000L,
                    durationMs = 20_000L,
                ),
            )
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.state.value.session?.status)

            // 2. Manual swipe during Play-All MUST dispatch StartAdhkarSession with autoPlay = true for swiped dhikr!
            bridge.commands.clear()
            store.onSwipedTo("evening-adhkar", thirdDhikrId, artistLabel = "Adhkar")
            val swipeCmd = bridge.commands.filterIsInstance<AudioCommand.StartAdhkarSession>().lastOrNull()
            assertNotNull("Swiping during Play-All must dispatch StartAdhkarSession", swipeCmd)
            assertTrue("Swiping while playing must keep autoPlay = true", swipeCmd!!.autoPlay)
            assertEquals(thirdDhikrId, store.state.value.session!!.items[store.state.value.session!!.index.toInt()].dhikrId)

            // Switching directly between two PLAYING tracks keeps playerState.status == PLAYING ->
            // coordinator MUST still deliver PlayStarted without gating on status != prevStatus!
            bridge.setState(
                PlayerUiState(
                    activeSource = AudioSourceKind.ADHKAR,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = AudioTrack(
                        id = "adhkar:$thirdDhikrId",
                        source = AudioSourceKind.ADHKAR,
                        title = "Evening Adhkar",
                        subtitle = "",
                        artist = "Adhkar",
                        url = "adhkar_evening_3.mp3",
                    ),
                    positionMs = 500L,
                    durationMs = 20_000L,
                ),
            )
            assertEquals(
                "LOADING -> PLAYING must complete even when Media3 status stayed PLAYING across tracks",
                FfiAdhkarPlaybackStatus.PLAYING,
                store.state.value.session?.status,
            )

            // 3. Natural track completion (PlaybackStatus.ENDED) must emit TrackEnded and advance Play-All!
            bridge.commands.clear()
            bridge.setState(
                bridge.uiState.value.copy(status = PlaybackStatus.ENDED),
            )
            val advanceIndex = store.state.value.session!!.index.toInt()
            assertTrue("TrackEnded during Play-All must advance index past 2, got $advanceIndex", advanceIndex > 2)
            assertNotNull(
                "TrackEnded advancement must dispatch StartAdhkarSession for the next item",
                bridge.commands.filterIsInstance<AudioCommand.StartAdhkarSession>().lastOrNull(),
            )
            val advancedDhikrId = store.state.value.session!!.items[advanceIndex].dhikrId
            bridge.setState(
                PlayerUiState(
                    activeSource = AudioSourceKind.ADHKAR,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = AudioTrack(
                        id = "adhkar:$advancedDhikrId",
                        source = AudioSourceKind.ADHKAR,
                        title = "Evening Adhkar",
                        subtitle = "",
                        artist = "Adhkar",
                        url = "adhkar_evening_4.mp3",
                    ),
                    positionMs = 1_000L,
                    durationMs = 20_000L,
                ),
            )
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.state.value.session?.status)

            // 4. Seek persists PositionSaved; pause + swipe while paused cues with autoPlay = false
            store.seekToMs(8_500L)
            assertEquals(8.5, store.state.value.session!!.positionSec, 0.05)

            bridge.commands.clear()
            store.pressPlayAll(listId = "evening-adhkar", isSaved = false, artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.state.value.session?.status)
            assertTrue(bridge.commands.any { it is AudioCommand.Pause })

            bridge.commands.clear()
            store.onSwipedTo("evening-adhkar", secondDhikrId, artistLabel = "Adhkar")
            val pausedSwipeCmd = bridge.commands.filterIsInstance<AudioCommand.StartAdhkarSession>().lastOrNull()
            assertNotNull("Swiping while paused on Adhkar channel must cue target dhikr", pausedSwipeCmd)
            assertFalse("Swiping while paused must set autoPlay = false", pausedSwipeCmd!!.autoPlay)

            // 5. Stop clears session AND removes `adhkar-session-v1` from UserDb!
            store.stopSession()
            assertNull(store.state.value.session)
            assertNull(backend.getPreference(ADHKAR_SESSION_PREF_KEY))

            // 6. Per-dhikr armed repeat isolation (`R1-BLOCKER-2`): arming card B must NOT affect card A or C!
            assertFalse(store.isRepeatActive("evening-adhkar", firstDhikrId))
            assertFalse(store.isRepeatActive("evening-adhkar", secondDhikrId))
            store.toggleRepeat("evening-adhkar", secondDhikrId)
            assertTrue(store.isRepeatActive("evening-adhkar", secondDhikrId))
            assertFalse("Arming repeat on card B must NOT bleed onto card A", store.isRepeatActive("evening-adhkar", firstDhikrId))
            assertFalse("Arming repeat on card B must NOT bleed onto card C", store.isRepeatActive("evening-adhkar", thirdDhikrId))

            // Pressing Play on armed card B transfers loopSingle = true into Rust session & Media3 RepeatMode.ONE
            bridge.commands.clear()
            store.pressCard("evening-adhkar", secondDhikrId, isSaved = false, artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackMode.SINGLE, store.state.value.session?.mode)
            assertTrue(store.state.value.session?.loopSingle == true)
            assertTrue(store.isRepeatActive("evening-adhkar", secondDhikrId))
            assertFalse(store.isRepeatActive("evening-adhkar", firstDhikrId))
            assertTrue(bridge.commands.any { it is AudioCommand.SetRepeatMode && it.mode == RepeatMode.ONE })

            // Toggling repeat on active card B turns loopSingle OFF without affecting other cards
            bridge.commands.clear()
            store.toggleRepeat("evening-adhkar", secondDhikrId)
            assertFalse(store.isRepeatActive("evening-adhkar", secondDhikrId))
            assertTrue(bridge.commands.any { it is AudioCommand.SetRepeatMode && it.mode == RepeatMode.OFF })

            store.disposeUiMirror()
        }
    }

    @Test
    fun rnV2MigratedJsonSchemasDecodeLosslesslyForAdhkarSettingsAndSession() = runBlocking {
        val fixedNowMs = 1_760_000_300_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_migration_schemas"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)

            // 1. Canonical Rust A10 migration JSON for `adhkar-settings-v1` (`engine_helpers.rs:1556-1643`)
            val migratedSettingsJson = """
                {
                  "readingAidsByLanguage": {
                    "en": {"showTranslation": false, "showTransliteration": true},
                    "ar": {"showTranslation": true, "showTransliteration": false}
                  },
                  "arabicFontSize": 34.0,
                  "translationFontSize": 22.0,
                  "transliterationFontSize": 18.0
                }
            """.trimIndent()
            backend.setPreference(AdhkarLayoutSettings.PREF_KEY, migratedSettingsJson, fixedNowMs)

            val enLoaded = AdhkarLayoutSettingsPersistence.load(backend, LanguageCode.EN)
            assertEquals(7, enLoaded.arabicFontStep)
            assertEquals(34f, enLoaded.arabicFontSizeSp, 0.01f)
            assertEquals(4, enLoaded.translationFontStep)
            assertEquals(3, enLoaded.transliterationFontStep)
            assertFalse("EN translation override from RN v2 migration must survive", enLoaded.showTranslation)
            assertTrue("EN transliteration override from RN v2 migration must survive", enLoaded.showTransliteration)

            val arLoaded = AdhkarLayoutSettingsPersistence.load(backend, LanguageCode.AR)
            assertTrue("AR translation override must stay isolated from EN", arLoaded.showTranslation)
            assertFalse("AR transliteration must stay OFF", arLoaded.showTransliteration)

            // Re-encoding emits canonical `arabicFontSize` & `readingAidsByLanguage` (never legacy `*FontStep`)
            val updatedEn = enLoaded.withShowTranslation(LanguageCode.EN, true)
            val reEncoded = Json.parseToJsonElement(updatedEn.toJson()).jsonObject
            assertEquals(34.0, reEncoded["arabicFontSize"]!!.jsonPrimitive.double, 0.01)
            assertEquals(22.0, reEncoded["translationFontSize"]!!.jsonPrimitive.double, 0.01)
            assertEquals(18.0, reEncoded["transliterationFontSize"]!!.jsonPrimitive.double, 0.01)
            assertTrue(reEncoded.containsKey("readingAidsByLanguage"))
            val arEntry = reEncoded["readingAidsByLanguage"]!!.jsonObject["ar"]!!.jsonObject
            assertTrue("Editing EN must never mutate AR entry", arEntry["showTranslation"]!!.jsonPrimitive.boolean)

            // 2. Canonical Rust A10 migration JSON for `adhkar-session-v1` (`user_migrate.rs:6294-6396`, lowercase enums!)
            val queue = backend.buildPlayAllQueueForSuperCategory("morning-adhkar")
            val firstItem = queue.items.first()
            val migratedSessionJson = """
                {
                  "listId": "morning-adhkar",
                  "listTitle": "Morning Adhkar",
                  "index": 0,
                  "mode": "all",
                  "loopSingle": false,
                  "status": "paused",
                  "positionSec": 12.5,
                  "durationSec": 45.0,
                  "lastActiveAtMs": $fixedNowMs,
                  "items": [
                    {
                      "index": 0,
                      "dhikrId": "${firstItem.dhikrId}",
                      "categoryId": "${firstItem.categoryId}",
                      "audioFile": "${firstItem.audioFile ?: ""}",
                      "playable": true,
                      "repeatCount": ${firstItem.repeatCount},
                      "preview": "Ayat al-Kursi"
                    }
                  ]
                }
            """.trimIndent()
            backend.setPreference(ADHKAR_SESSION_PREF_KEY, migratedSessionJson, fixedNowMs)

            val bridge = RecordingPlayerBridge()
            val coordinator = AdhkarSessionRuntime.forBridge(
                playerBridge = bridge,
                backend = backend,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            val restored = coordinator.hydrateSessionIfNeeded()
            assertNotNull("Lowercase RN v2 migrated adhkar-session-v1 must restore cleanly", restored)
            assertEquals("morning-adhkar", restored!!.listId)
            assertEquals(FfiAdhkarPlaybackMode.ALL, restored.mode)
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, restored.status)
            assertEquals(12.5, restored.positionSec, 0.01)

            // Re-encoding emits lowercase `"all"` / `"paused"` compatible with Rust & iOS
            val encodedJson = Json.parseToJsonElement(AdhkarSessionJson.encode(restored)).jsonObject
            assertEquals("all", encodedJson["mode"]!!.jsonPrimitive.content)
            assertEquals("paused", encodedJson["status"]!!.jsonPrimitive.content)

            // Resuming restored session dispatches StartAdhkarSession + SeekTo(12_500ms)
            coordinator.toggleSessionPlayback(artistLabel = "Adhkar", localizedListTitle = "Morning Adhkar")
            assertTrue(bridge.commands.any { it is AudioCommand.StartAdhkarSession && it.autoPlay })
            assertTrue(bridge.commands.any { it is AudioCommand.SeekTo && it.positionMs == 12_500L })
        }
    }

    @Test
    fun arabicAndTranslationSegmentationPreserveSpacesAndQuranBlockBoundaries() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_segmentation_parity"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val morningItems = backend.getAdhkarForSuperCategory("morning-adhkar")
                .categoryGroups
                .flatMap { it.adhkar }

            // 1. Dhikr #75 (Ayat al-Kursi) and #76 (Three Quls) must split prose & Quran into separate blocks
            for (targetId in listOf("75", "76")) {
                val dhikr = morningItems.firstOrNull { it.id == targetId }
                assertNotNull("Expected morning dhikr id=$targetId", dhikr)
                val passages = backend.resolvedQuranPassages(dhikr!!.id)
                assertNotNull("Expected resolved Quran passages for dhikr id=$targetId", passages)
                val segments = backend.parseArabicSegments(dhikr.arabic, passages!!.ranges)
                val blocks = buildAdhkarArabicBlocks(segments, passages.resolvedTexts)

                assertTrue(
                    "dhikr id=$targetId must contain at least one standalone QuranBlock",
                    blocks.any { it is AdhkarArabicBlock.QuranBlock },
                )
                assertTrue(
                    "dhikr id=$targetId must contain prose TextBlock(s) separated from QuranBlock",
                    blocks.any { it is AdhkarArabicBlock.TextBlock },
                )
                for (block in blocks) {
                    if (block is AdhkarArabicBlock.TextBlock) {
                        val joined = joinArabicTextBlockSegments(block.segments)
                        assertFalse("Joined prose must never concatenate Bismillah directly onto Qul", joined.contains("الرحيمقُلْ"))
                        assertFalse("Joined prose must never concatenate Isti'adhah directly onto Allahu", joined.contains("الرّجيمِاللَّهُ"))
                    }
                }
            }

            // 2. Multi-segment translation must insert ' ' between segments and '\n' before non-numeric REFERENCE labels
            val dhikr76 = morningItems.first { it.id == "76" }
            val trSegments = backend.segmentTranslation(dhikr76.translation)
            assertTrue("Expected multiple translation segments for dhikr 76", trSegments.size > 2)
            val joinedTranslation = joinAdhkarTranslationSegments(trSegments)
            assertFalse(
                "Translation segments must never glue without spaces (e.g. 'Al-Ikhlas112' or 'ofAl-Falaq')",
                joinedTranslation.contains(")In") || joinedTranslation.contains(".Say"),
            )
            val nonNumericRefIdx = trSegments.indexOfFirst { seg ->
                seg.kind == com.bayaan.core.ffi.FfiAdhkarTranslationSegmentKind.REFERENCE &&
                    !(seg.text.isNotEmpty() && seg.text.all { it in '0'..'9' })
            }
            if (nonNumericRefIdx > 0) {
                assertTrue(
                    "Non-numeric REFERENCE segment must start on a new line",
                    joinedTranslation.contains("\n${trSegments[nonNumericRefIdx].text}"),
                )
            }
        }
    }

    @Test
    fun liveBayaanPlaybackControllerEndToEndAdhkarLifecycleAndQuranTakeover() = runBlocking {
        val fixedNowMs = 1_760_000_400_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_live_controller"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val controllerScope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
            try {
                val fakeEngine = FakePrimaryPlaybackEngine()
                val controller = BayaanPlaybackController(
                    repository = session.repository,
                    primaryEngine = fakeEngine,
                    lockScreenSink = NoOpLockScreenSink,
                    ambientMixer = AmbientAudioMixer(
                        backend = TestNoOpAmbientBackend,
                        scope = controllerScope,
                        fadeDurationMs = 0L,
                    ),
                    scope = controllerScope,
                    audioFocusCoordinator = NoOpAudioFocusCoordinator(),
                    ioDispatcher = Dispatchers.Unconfined,
                    clockMs = { fixedNowMs },
                )
                val backend = RustAdhkarBackend(session.nativeEngine.engine)
                val store = AdhkarStore(
                    backend = backend,
                    playerBridge = controller,
                    clockMs = { fixedNowMs },
                    ioDispatcher = Dispatchers.Unconfined,
                )
                store.hydrate(LanguageCode.EN, heroSeed = 21L)

                // Start Play-All on Morning Adhkar via real BayaanPlaybackController
                store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar", localizedListTitle = "Morning Adhkar")
                fakeEngine.emitReady()
                assertEquals(AudioSourceKind.ADHKAR, controller.uiState.value.activeSource)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.state.value.session?.status)
                assertTrue(store.coordinator.isSessionActivelyPlaying())

                // Home summary must strip `adhkar:` prefix and localize title cleanly for Arabic RTL
                val arSummary = store.coordinator.activeSummaryForHome(isRtl = true, savedLabel = "المحفوظة")
                assertNotNull(arSummary)
                assertFalse("Home summary dhikrId must never include adhkar: prefix", arSummary!!.dhikrId.startsWith("adhkar:"))
                assertTrue("Arabic Home summary must use Arabic super-category title", arSummary.listTitle.any { it in '\u0600'..'\u06FF' })

                // Start Quran playback (MAIN) on the live controller -> Adhkar pauses cleanly via OtherAudioStarted
                val quranTrack = AudioTrack(
                    id = "main:alafasy:hafs:1",
                    source = AudioSourceKind.MAIN,
                    title = "Al-Fatihah",
                    subtitle = "Hafs",
                    artist = "Alafasy",
                    url = "https://cdn.thebayaan.com/001.mp3",
                    surah = 1,
                    reciterId = "alafasy",
                    rewayahId = "hafs",
                )
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(quranTrack), startIndex = 0, autoPlay = true),
                )
                fakeEngine.emitReady()
                assertEquals(AudioSourceKind.MAIN, controller.uiState.value.activeSource)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                assertEquals(
                    "Starting Quran must pause Adhkar session via OtherAudioStarted",
                    FfiAdhkarPlaybackStatus.PAUSED,
                    store.state.value.session?.status,
                )
                assertFalse(
                    "Adhkar card must NEVER report isPlaying while Quran MAIN is playing",
                    store.coordinator.isSessionActivelyPlaying(),
                )

                // Stopping Adhkar while Quran plays clears `adhkar-session-v1` WITHOUT stopping Quran!
                val stopsBefore = fakeEngine.stopCount
                store.stopSession()
                assertNull(store.state.value.session)
                assertNull(backend.getPreference(ADHKAR_SESSION_PREF_KEY))
                assertEquals(
                    "Stopping dismissed Adhkar session must NEVER stop active Quran playback",
                    stopsBefore,
                    fakeEngine.stopCount,
                )
                assertEquals(AudioSourceKind.MAIN, controller.uiState.value.activeSource)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)

                store.disposeUiMirror()
            } finally {
                controllerScope.cancel()
            }
        }
    }

    @Test
    fun all134SubcategoriesAnd412AdhkarLocalizeToArabicWithZeroEnglishLeaks() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_ar_all_short_titles"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val allSuperCategories = backend.listSuperCategories()
            val enStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            ).strings.value

            assertEquals(
                "Morning & Evening",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Words of remembrance for morning and evening",
                    shortTitle = "Morning & Evening",
                    strings = enStrings,
                ),
            )
            assertEquals(
                "Wedding Night",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "The groom\u2019s supplication on the wedding night or when buying an animal",
                    shortTitle = "Wedding Night",
                    strings = enStrings,
                ),
            )

            val arStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.AR,
            ).strings.value

            assertEquals(
                "أذكار الصباح والمساء",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Words of remembrance for morning and evening",
                    shortTitle = "Morning & Evening",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "دعاء الاستفتاح",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Invocations for the beginning of the prayer",
                    shortTitle = "Opening Prayer",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "في الركوع",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Invocations during Ruki' (bowing in prayer)",
                    shortTitle = "During Ruku",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "قبل النوم",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "What to say before sleeping",
                    shortTitle = "Before Sleep",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "دخول المنزل",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "What to say when entering the home",
                    shortTitle = "Entering Home",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "قبل الطعام",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Invocations before eating",
                    shortTitle = "Before Eating",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "دعاء السفر",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Invocation for traveling",
                    shortTitle = "Starting Travel",
                    strings = arStrings,
                ),
            )

            var checkedGroups = 0
            var checkedDhikrs = 0
            for (superCat in allSuperCategories) {
                val bundle = backend.getAdhkarForSuperCategory(superCat.id)
                for (group in bundle.categoryGroups) {
                    checkedGroups++
                    val arGroup = localizedAdhkarCategoryShortTitle(
                        rawTitle = group.categoryTitle,
                        shortTitle = group.shortTitle,
                        strings = arStrings,
                        categoryId = group.categoryId,
                        superCategory = superCat,
                        allCategories = allSuperCategories,
                    )
                    assertTrue(
                        "Arabic section title for super=${superCat.id} cat=${group.categoryId} ('${group.categoryTitle}') must contain Arabic script, got '$arGroup'",
                        arGroup.any { it in '\u0600'..'\u06FF' },
                    )
                    for (dhikr in group.adhkar) {
                        checkedDhikrs++
                        val englishShort = backend.shortenCategoryTitle(dhikr.categoryName)
                        val arHeader = localizedAdhkarCategoryShortTitle(
                            rawTitle = dhikr.categoryName,
                            shortTitle = englishShort,
                            strings = arStrings,
                            categoryId = dhikr.categoryId,
                            superCategory = superCat,
                            allCategories = allSuperCategories,
                        )
                        assertTrue(
                            "Arabic reader header for dhikr=${dhikr.id} ('${dhikr.categoryName}') must contain Arabic script, got '$arHeader'",
                            arHeader.any { it in '\u0600'..'\u06FF' },
                        )
                    }
                }
            }
            assertTrue("Expected >= 134 subcategory groups verified in Arabic", checkedGroups >= 134)
            assertTrue("Expected >= 412 adhkar reader headers verified in Arabic", checkedDhikrs >= 412)
        }
    }

    @Test
    fun transientOpenFastRestoreFailurePreservesPersistedSessionAndConcurrentHydrationNeverClobbers() = runBlocking {
        val fixedNowMs = 1_760_000_500_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_openfast_retry"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val realBackend = RustAdhkarBackend(session.nativeEngine.engine)
            val queue = realBackend.buildPlayAllQueueForSuperCategory("morning-adhkar")
            val firstItem = queue.items.first()
            val seededJson = """
                {
                  "listId": "morning-adhkar",
                  "listTitle": "Morning",
                  "index": 0,
                  "mode": "all",
                  "loopSingle": false,
                  "status": "paused",
                  "positionSec": 19.5,
                  "durationSec": 45.0,
                  "lastActiveAtMs": $fixedNowMs,
                  "items": [
                    {
                      "index": 0,
                      "dhikrId": "${firstItem.dhikrId}",
                      "categoryId": "${firstItem.categoryId}",
                      "audioFile": "${firstItem.audioFile ?: ""}",
                      "playable": true,
                      "repeatCount": ${firstItem.repeatCount},
                      "preview": "Ayat al-Kursi"
                    }
                  ]
                }
            """.trimIndent()
            realBackend.setPreference(ADHKAR_SESSION_PREF_KEY, seededJson, fixedNowMs)

            // 1. Simulate Phase 1 `openFast()` throwing DatabaseNotOpen("adhkar.json")
            val catalogReady = AtomicBoolean(false)
            val gatedBackend = object : AdhkarBackend by realBackend {
                override fun listSuperCategories(): List<com.bayaan.core.ffi.FfiAdhkarSuperCategory> {
                    if (!catalogReady.get()) throw IllegalStateException("DatabaseNotOpen: adhkar.json")
                    return realBackend.listSuperCategories()
                }

                override fun restoreSession(
                    session: com.bayaan.core.ffi.FfiAdhkarPlaybackSession,
                    tzOffsetSeconds: Int,
                    nowMs: Long,
                ): com.bayaan.core.ffi.FfiAdhkarPlaybackSession? {
                    if (!catalogReady.get()) throw IllegalStateException("DatabaseNotOpen: adhkar.json")
                    return realBackend.restoreSession(session, tzOffsetSeconds, nowMs)
                }
            }

            val bridge = RecordingPlayerBridge()
            val coordinator = AdhkarPlaybackCoordinator(
                backend = gatedBackend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )

            // Phase 1 pre-hydration attempt fails transiently -> MUST NOT delete `adhkar-session-v1`!
            val firstAttempt = coordinator.hydrateSessionIfNeeded()
            assertNull(firstAttempt)
            assertNotNull(
                "Transient DatabaseNotOpen during openFast MUST NOT delete adhkar-session-v1",
                realBackend.getPreference(ADHKAR_SESSION_PREF_KEY),
            )
            assertTrue(coordinator.categoriesById.value.isEmpty())

            // Phase 2 catalog becomes ready -> retry restores session AND populates all 29 super-categories!
            catalogReady.set(true)
            val secondAttempt = coordinator.hydrateSessionIfNeeded()
            assertNotNull("Retry after catalog hydration must restore persisted session", secondAttempt)
            assertEquals("morning-adhkar", secondAttempt!!.listId)
            assertEquals(19.5, secondAttempt.positionSec, 0.01)
            assertEquals(29, coordinator.categoriesById.value.size)

            // 2. Concurrent hydrateSessionIfNeeded callers must BOTH receive the restored session (never null)
            //    and AdhkarStore.hydrate() must never clobber coordinator.session!
            val restoreEntered = CompletableDeferred<Unit>()
            val allowRestoreComplete = CompletableDeferred<Unit>()
            val slowBackend = object : AdhkarBackend by realBackend {
                override fun restoreSession(
                    session: com.bayaan.core.ffi.FfiAdhkarPlaybackSession,
                    tzOffsetSeconds: Int,
                    nowMs: Long,
                ): com.bayaan.core.ffi.FfiAdhkarPlaybackSession? {
                    restoreEntered.complete(Unit)
                    runBlocking { allowRestoreComplete.await() }
                    return realBackend.restoreSession(session, tzOffsetSeconds, nowMs)
                }
            }
            val bridge2 = RecordingPlayerBridge()
            val concurrentCoord = AdhkarPlaybackCoordinator(
                backend = slowBackend,
                playerBridge = bridge2,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.IO,
            )
            val callerA = async(Dispatchers.Default) { concurrentCoord.hydrateSessionIfNeeded() }
            restoreEntered.await()
            val callerB = async(Dispatchers.Default) { concurrentCoord.hydrateSessionIfNeeded() }
            allowRestoreComplete.complete(Unit)
            val resA = callerA.await()
            val resB = callerB.await()
            assertNotNull("First concurrent caller must receive restored session", resA)
            assertNotNull("Second concurrent caller must await mutex and receive restored session (never null)", resB)
            assertEquals(resA!!.listId, resB!!.listId)

            val store = AdhkarStore(
                backend = realBackend,
                playerBridge = bridge2,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
                coordinator = concurrentCoord,
            )
            store.hydrate(LanguageCode.EN, heroSeed = 7L)
            assertNotNull("AdhkarStore.hydrate must preserve restored session", store.state.value.session)
            assertEquals(19.5, store.state.value.session!!.positionSec, 0.01)

            // Verify off-main Quran passage cache populates on loadSuperCategory (`R2-MINOR-2`)
            val morningBundle = store.loadSuperCategory("morning-adhkar")
            assertNotNull(morningBundle)
            assertTrue("Dhikr #75 Quran passages must be pre-cached on loadSuperCategory", store.quranPassagesCache.contains("75"))
            assertNotNull(store.quranPassagesCache.get("75"))
            assertTrue("Dhikr #76 Quran passages must be pre-cached on loadSuperCategory", store.quranPassagesCache.contains("76"))
            assertNotNull(store.quranPassagesCache.get("76"))

            store.disposeUiMirror()
            coordinator.close()
            concurrentCoord.close()
        }
    }

    @Test
    fun inAppPauseAndQuranTakeoverPersistPositionSavedInUserDbAndRestoreAccurately() = runBlocking {
        val fixedNowMs = 1_760_000_600_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_pause_position_saved"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val bridge = RecordingPlayerBridge()
            val store = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            store.hydrate(LanguageCode.EN, heroSeed = 13L)

            // 1. Start Play-All on morning-adhkar, advance live Media3 player to 18s / 45s
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar", localizedListTitle = "Morning")
            val activeDhikrId = store.state.value.session!!.items.first().dhikrId
            val adhkarTrack = AudioTrack(
                id = "adhkar:$activeDhikrId",
                source = AudioSourceKind.ADHKAR,
                title = "Morning",
                subtitle = "Ayat al-Kursi",
                artist = "Adhkar",
                url = "file:///adhkar.mp3",
            )
            bridge.setState(
                PlayerUiState(
                    status = PlaybackStatus.PLAYING,
                    activeSource = AudioSourceKind.ADHKAR,
                    currentTrack = adhkarTrack,
                    positionMs = 18_000L,
                    durationMs = 45_000L,
                ),
            )
            store.syncFromPlayerState(bridge.uiState.value)
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.state.value.session?.status)

            // 2. Pause via in-app toggleSessionPlayback -> MUST dispatch PositionSaved(18.0, 45.0) & persist!
            store.toggleSessionPlayback(artistLabel = "Adhkar", localizedListTitle = "Morning")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.state.value.session?.status)
            assertEquals(18.0, store.state.value.session!!.positionSec, 0.01)
            assertEquals(45.0, store.state.value.session!!.durationSec!!, 0.01)

            val persistedAfterToggle = backend.getPreference(ADHKAR_SESSION_PREF_KEY)
            assertNotNull(persistedAfterToggle)
            val toggleJson = Json.parseToJsonElement(persistedAfterToggle!!).jsonObject
            assertEquals(18.0, toggleJson["positionSec"]!!.jsonPrimitive.double, 0.01)
            assertEquals(45.0, toggleJson["durationSec"]!!.jsonPrimitive.double, 0.01)

            // 3. Resume, advance to 27s / 45s, and pause via pressCard -> MUST persist 27.0 / 45.0!
            store.pressCard("morning-adhkar", activeDhikrId, isSaved = false, artistLabel = "Adhkar", localizedListTitle = "Morning")
            bridge.setState(
                PlayerUiState(
                    status = PlaybackStatus.PLAYING,
                    activeSource = AudioSourceKind.ADHKAR,
                    currentTrack = adhkarTrack,
                    positionMs = 27_000L,
                    durationMs = 45_000L,
                ),
            )
            store.syncFromPlayerState(bridge.uiState.value)
            store.pressCard("morning-adhkar", activeDhikrId, isSaved = false, artistLabel = "Adhkar", localizedListTitle = "Morning")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.state.value.session?.status)
            assertEquals(27.0, store.state.value.session!!.positionSec, 0.01)
            assertEquals(45.0, store.state.value.session!!.durationSec!!, 0.01)

            // 4. Resume, advance to 31s / 45s, and pause via pressPlayAll -> MUST persist 31.0 / 45.0!
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar", localizedListTitle = "Morning")
            bridge.setState(
                PlayerUiState(
                    status = PlaybackStatus.PLAYING,
                    activeSource = AudioSourceKind.ADHKAR,
                    currentTrack = adhkarTrack,
                    positionMs = 31_000L,
                    durationMs = 45_000L,
                ),
            )
            store.syncFromPlayerState(bridge.uiState.value)
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar", localizedListTitle = "Morning")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.state.value.session?.status)
            assertEquals(31.0, store.state.value.session!!.positionSec, 0.01)
            assertEquals(45.0, store.state.value.session!!.durationSec!!, 0.01)

            // 5. Cold-start restoration recovers exact 31.0s / 45.0s saved position & duration
            val freshBridge = RecordingPlayerBridge()
            val freshCoord = AdhkarPlaybackCoordinator(
                backend = backend,
                playerBridge = freshBridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            val restored = freshCoord.hydrateSessionIfNeeded()
            assertNotNull(restored)
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, restored!!.status)
            assertEquals(31.0, restored.positionSec, 0.01)
            assertEquals(45.0, restored.durationSec!!, 0.01)

            store.disposeUiMirror()
            freshCoord.close()
        }
    }

    @Test
    fun phase1OpenFastDatabaseNotOpenStaysLoadingUntilReloadAssetsDirHydrates() = runBlocking {
        val stagedAssetsDir = StagedRustTestHarness.resolveStagedAssetsDir()
        val stagedAdhkarJson = listOf(
            File(stagedAssetsDir, "data/adhkar.json"),
            File(stagedAssetsDir, "catalogs/adhkar.json"),
            File(stagedAssetsDir, "adhkar.json"),
        ).firstOrNull { it.isFile }
            ?: error("Staged adhkar.json not found under ${stagedAssetsDir.absolutePath}")

        val phase1Dir = tempFolder.newFolder("adhkar_phase1_empty_assets")
        val docsDir = tempFolder.newFolder("adhkar_phase1_docs")
        val userDbFile = File(docsDir, "bayaan_user.db")

        val rawEngine = BayaanEngine.openFast(
            assetsDir = phase1Dir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        val nativeEngine = UniFfiBayaanNativeEngine(
            initialEngine = rawEngine,
            assetsRootDir = phase1Dir,
        )
        val bridge = RecordingPlayerBridge()
        val store = AdhkarStore(
            backend = RustAdhkarBackend { nativeEngine.engine },
            playerBridge = bridge,
            clockMs = { 1_760_000_700_000L },
            ioDispatcher = Dispatchers.Unconfined,
        )
        try {
            // 1. Phase 1 before AssetBootstrapManager extracts adhkar.json:
            //    Rust returns BayaanException.DatabaseNotOpen("adhkar.json"), which MUST keep
            //    AdhkarStore in loading state (`isLoaded = false`, `hasLoadError = false`) while awaitingHydration == true.
            assertFalse(nativeEngine.isHydrated.value)
            store.hydrate(language = LanguageCode.EN, heroSeed = 17L, awaitingHydration = true)
            assertFalse("Phase 1 DatabaseNotOpen must keep isLoaded == false", store.state.value.isLoaded)
            assertFalse("Phase 1 DatabaseNotOpen must NOT latch hasLoadError", store.state.value.hasLoadError)
            assertNull("Phase 1 DatabaseNotOpen must NOT latch errorMessage", store.state.value.errorMessage)
            assertTrue(store.state.value.allCategories.isEmpty())

            // 2. If hydration finishes WITHOUT adhkar.json (genuine missing asset), awaitingHydration == false
            //    MUST surface `hasLoadError = true` so the user gets localized error + Retry.
            nativeEngine.hydrateBackground(null)
            assertTrue(nativeEngine.isHydrated.value)
            store.hydrate(language = LanguageCode.EN, heroSeed = 17L, awaitingHydration = false)
            assertTrue("Post-hydration missing catalog must finish loading", store.state.value.isLoaded)
            assertTrue("Post-hydration missing catalog must surface hasLoadError", store.state.value.hasLoadError)
            assertTrue(store.state.value.allCategories.isEmpty())

            // 3. Stage real adhkar.json and run reloadAssetsDir() -> subsequent hydrate recovers cleanly to 29 categories.
            val targetAdhkar = File(phase1Dir, "data/adhkar.json")
            targetAdhkar.parentFile?.mkdirs()
            stagedAdhkarJson.copyTo(targetAdhkar, overwrite = true)
            val report = nativeEngine.reloadAssetsDir(null)
            assertNotNull(report)
            assertTrue(report!!.adhkarLoaded)
            assertTrue(nativeEngine.isHydrated.value)

            store.hydrate(language = LanguageCode.EN, heroSeed = 17L, awaitingHydration = false)
            assertTrue(store.state.value.isLoaded)
            assertFalse("Recovery hydrate must clear hasLoadError", store.state.value.hasLoadError)
            assertNull("Recovery hydrate must clear errorMessage", store.state.value.errorMessage)
            assertEquals(29, store.state.value.allCategories.size)
        } finally {
            store.disposeUiMirror()
            runCatching { nativeEngine.close() }
        }
    }

    // @ai-start
    private fun localMs(dayOffset: Int, hour: Int): Long = Calendar.getInstance().apply {
        timeInMillis = 1_760_000_000_000L
        set(Calendar.HOUR_OF_DAY, hour)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
        add(Calendar.DAY_OF_MONTH, dayOffset)
    }.timeInMillis

    /** Runs [block] on a hydrated store whose clock reads `clock[0]`. */
    private fun withClockedStore(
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

    private fun RecordingPlayerBridge.emit(status: PlaybackStatus, dhikrId: String) = setState(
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

    @Test
    fun expiredPausedSessionIsDroppedWhileTheProcessLives() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_stale_paused", clock) { store, backend, bridge ->
            store.pressPlayAll(listId = "morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            val dhikrId = store.state.value.session!!.items[0].dhikrId
            bridge.emit(PlaybackStatus.PLAYING, dhikrId)
            bridge.emit(PlaybackStatus.PAUSED, dhikrId)
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.coordinator.session.value?.status)

            clock[0] = localMs(0, 14)
            store.coordinator.dropStaleSession()
            assertNotNull("Still the morning window at 14:00", store.coordinator.session.value)
            assertNotNull(store.coordinator.hydrateSessionIfNeeded())

            clock[0] = localMs(0, 17)
            val coordinator = AdhkarSessionRuntime.existingForBridge(bridge)
            assertEquals(store.coordinator, coordinator)
            coordinator!!.dropStaleSession()
            assertNull(store.coordinator.session.value)
            assertNull(store.state.value.session)
            assertNull(backend.getPreference(ADHKAR_SESSION_PREF_KEY))
            assertTrue(bridge.commands.last() is AudioCommand.Stop)
        }
    }

    @Test
    fun hydratingAgainAfterExpiryReturnsNoSession() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_stale_rehydrate", clock) { store, backend, bridge ->
            store.pressPlayAll(listId = "morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            val dhikrId = store.state.value.session!!.items[0].dhikrId
            bridge.emit(PlaybackStatus.PLAYING, dhikrId)
            bridge.emit(PlaybackStatus.PAUSED, dhikrId)
            clock[0] = localMs(0, 17)
            assertNull(store.coordinator.hydrateSessionIfNeeded())
            assertNull(backend.getPreference(ADHKAR_SESSION_PREF_KEY))
        }
    }

    @Test
    fun playingSessionIsNeverDroppedAsStale() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_stale_playing", clock) { store, _, bridge ->
            store.pressPlayAll(listId = "morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            bridge.emit(PlaybackStatus.PLAYING, store.state.value.session!!.items[0].dhikrId)
            clock[0] = localMs(0, 17)
            store.onResume()
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.coordinator.session.value?.status)
        }
        val unknownBridge = RecordingPlayerBridge()
        assertNull("The lookup must not create a coordinator", AdhkarSessionRuntime.existingForBridge(unknownBridge))
    }

    @Test
    fun firstTasbeehTapOfANewDayStartsFromZero() {
        val clock = longArrayOf(localMs(0, 22))
        withClockedStore("adhkar_midnight_tap", clock) { store, backend, _ ->
            val ids = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }.map { it.id }
            for (step in 1..33) {
                assertEquals(step, store.incrementTasbeeh(ids[0], "morning-adhkar", 33))
            }
            store.incrementTasbeeh(ids[1], "morning-adhkar", 3)

            clock[0] = localMs(1, 7)
            assertEquals(1, store.incrementTasbeeh(ids[0], "morning-adhkar", 33))
            assertEquals(1, store.countFor(ids[0], "morning-adhkar"))
            assertEquals(0, store.countFor(ids[1], "morning-adhkar"))
            val key = store.countKeyFor(ids[0], "morning-adhkar")
            val today = backend.getAdhkarDailySummary(AdhkarLocalTime.now(clock[0]))
            assertEquals(1u, today.entries.first { it.dhikrKey == key }.count)
            assertEquals(2, store.incrementTasbeeh(ids[0], "morning-adhkar", 33))
        }
    }

    @Test
    fun resumeOnANewDayLoadsThatDaysTasbeehCounts() {
        val clock = longArrayOf(localMs(0, 22))
        withClockedStore("adhkar_midnight_resume", clock) { store, backend, _ ->
            val ids = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }.map { it.id }
            store.incrementTasbeeh(ids[0], "morning-adhkar", 3)
            store.refreshCountsForToday()
            assertEquals("Same day keeps the counts", 1, store.countFor(ids[0], "morning-adhkar"))

            clock[0] = localMs(1, 7)
            // Counted by the widget while the screen was in the background.
            backend.incrementAdhkarProgress(
                store.countKeyFor(ids[1], "morning-adhkar"),
                AdhkarLocalTime.now(clock[0]),
                3u,
            )
            store.refreshCountsForToday()
            assertEquals(0, store.countFor(ids[0], "morning-adhkar"))
            assertEquals(1, store.countFor(ids[1], "morning-adhkar"))

            clock[0] = localMs(2, 7)
            store.resetTasbeeh(ids[0], "morning-adhkar")
            assertEquals("A reset also starts the new day", 0, store.countFor(ids[1], "morning-adhkar"))
        }
    }

    private fun RecordingPlayerBridge.emitAdhkar(
        dhikrId: String,
        positionMs: Long,
        status: PlaybackStatus = PlaybackStatus.PLAYING,
    ) {
        emit(status, dhikrId)
        setState(uiState.value.copy(positionMs = positionMs, durationMs = 45_000L))
    }

    private fun RecordingPlayerBridge.emitQuran(status: PlaybackStatus, positionMs: Long) = setState(
        PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            status = status,
            currentTrack = AudioTrack(
                id = "main:alafasy:hafs:1",
                source = AudioSourceKind.MAIN,
                title = "Al-Fatihah",
                subtitle = "Hafs",
                artist = "Alafasy",
                url = "https://cdn.thebayaan.com/001.mp3",
            ),
            positionMs = positionMs,
            durationMs = 45_000L,
        ),
    )

    private val RecordingPlayerBridge.starts: List<AudioCommand.StartAdhkarSession>
        get() = commands.filterIsInstance<AudioCommand.StartAdhkarSession>()

    private fun AudioCommand.StartAdhkarSession.startTrackId(): String = items[startIndex].track.id

    private fun AdhkarStore.currentDhikrId(): String? =
        coordinator.session.value?.let { it.items[it.index.toInt()].dhikrId }

    private fun AdhkarStore.sessionStatus(): FfiAdhkarPlaybackStatus? = coordinator.session.value?.status

    private fun freshCoordinator(backend: AdhkarBackend, bridge: PlayerBridge, clock: LongArray) =
        AdhkarPlaybackCoordinator(
            backend = backend,
            playerBridge = bridge,
            clockMs = { clock[0] },
            ioDispatcher = Dispatchers.Unconfined,
        )

    @Test
    fun widgetPlayStartsPlayAllAtTheDhikrWithEachClipOnce() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_widget_start", clock) { store, _, bridge ->
            assertTrue(store.coordinator.playFromWidget("morning-adhkar", "91"))
            val start = bridge.starts.last()
            assertEquals("adhkar:91", start.startTrackId())
            assertTrue(start.autoPlay)
            assertTrue("The clip itself holds the repeats", start.items.all { it.repeatCount.toInt() == 1 })
            val session = store.state.value.session!!
            assertEquals("morning-adhkar", session.listId)
            assertEquals(FfiAdhkarPlaybackMode.ALL, session.mode)
            assertEquals("91", store.currentDhikrId())

            // Already playing that dhikr: nothing to do.
            bridge.emitAdhkar("91", 5_000L)
            bridge.commands.clear()
            assertTrue(store.coordinator.playFromWidget("morning-adhkar", "91"))
            assertTrue(bridge.commands.isEmpty())
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.sessionStatus())

            // Another list replaces the session; without a dhikr it plays from the start.
            assertTrue(store.coordinator.playFromWidget("evening-adhkar", null))
            assertEquals("evening-adhkar", store.state.value.session!!.listId)
            assertEquals(0, store.state.value.session!!.index.toInt())
            assertEquals("evening-adhkar", bridge.starts.single().categoryId)

            assertFalse(store.coordinator.playFromWidget("no-such-list", null))
        }
    }

    @Test
    fun widgetPlayResumesAPausedSessionOfItsListAtItsPlace() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_widget_resume", clock) { store, backend, bridge ->
            store.coordinator.playFromWidget("morning-adhkar", "91")
            bridge.emitAdhkar("91", 18_000L)
            store.toggleSessionPlayback(artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())

            // The app was killed; the widget starts a new process.
            val coldBridge = RecordingPlayerBridge()
            val cold = freshCoordinator(backend, coldBridge, clock)
            assertTrue(cold.playFromWidget("morning-adhkar", "91"))
            assertEquals("adhkar:91", coldBridge.starts.single().startTrackId())
            assertTrue(coldBridge.commands.contains(AudioCommand.SeekTo(18_000L)))
            cold.close()

            // Alive and paused: the loaded clip simply goes on.
            bridge.commands.clear()
            assertTrue(store.coordinator.playFromWidget("morning-adhkar", "91"))
            assertEquals(listOf<AudioCommand>(AudioCommand.Play), bridge.commands)
        }
    }

    @Test
    fun widgetPlaySkipsADhikrWithoutAudioAndNeverWraps() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_widget_silent", clock) { _, backend, _ ->
            val silent = object : AdhkarBackend by backend {
                override fun buildPlayAllQueueForSuperCategory(superId: String) =
                    backend.buildPlayAllQueueForSuperCategory(superId).let { queue ->
                        queue.copy(
                            items = queue.items.mapIndexed { i, item ->
                                if (i == 2 || i == queue.items.lastIndex) item.copy(playable = false) else item
                            },
                        )
                    }
            }
            val items = silent.buildPlayAllQueueForSuperCategory("morning-adhkar").items
            val bridge = RecordingPlayerBridge()
            val coordinator = freshCoordinator(silent, bridge, clock)
            assertFalse(coordinator.playFromWidget("morning-adhkar", items.last().dhikrId))
            assertTrue(bridge.commands.isEmpty())
            assertTrue(coordinator.playFromWidget("morning-adhkar", items[2].dhikrId))
            assertEquals("adhkar:${items[3].dhikrId}", bridge.starts.single().startTrackId())
            coordinator.close()
        }
    }

    @Test
    fun dhikrUnsavedInTheSavedReaderCanStillBePausedAndPlayed() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_unsaved_card", clock) { store, backend, bridge ->
            store.toggleFavorite("75")
            store.toggleFavorite("76")
            store.pressCard(SAVED_ADHKAR_LIST_ID, "75", isSaved = true, artistLabel = "Adhkar")
            bridge.emitAdhkar("75", 9_000L)
            store.toggleFavorite("75")

            store.pressCard(SAVED_ADHKAR_LIST_ID, "75", isSaved = true, artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
            assertEquals(9.0, store.state.value.session!!.positionSec, 0.01)
            assertEquals(AudioCommand.Pause, bridge.commands.last())

            // No session at all: the card's own dhikr is played.
            store.stopSession()
            bridge.setState(PlayerUiState())
            bridge.commands.clear()
            store.pressCard(SAVED_ADHKAR_LIST_ID, "75", isSaved = true, artistLabel = "Adhkar")
            assertTrue("Unknown without the card's dhikr", bridge.commands.isEmpty())
            val dhikr = backend.getAdhkarByIds(listOf("75")).single()
            store.pressCard(
                SAVED_ADHKAR_LIST_ID,
                "75",
                isSaved = true,
                artistLabel = "Adhkar",
                fallbackDhikr = dhikr,
            )
            assertEquals("adhkar:75", bridge.starts.single().startTrackId())
            assertEquals(SAVED_ADHKAR_LIST_ID, store.state.value.session!!.listId)
        }
    }

    @Test
    fun dhikrUnsavedDuringSavedPlayAllIsStillReachableFromItsCard() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_unsaved_play_all", clock) { store, _, bridge ->
            listOf("75", "76", "77").forEach { store.toggleFavorite(it) }
            store.pressPlayAll(SAVED_ADHKAR_LIST_ID, isSaved = true, artistLabel = "Adhkar")
            val current = store.currentDhikrId()!!
            val other = store.state.value.session!!.items.last().dhikrId
            assertNotEquals(current, other)
            bridge.emitAdhkar(current, 1_000L)
            store.toggleFavorite(other)
            store.pressCard(SAVED_ADHKAR_LIST_ID, other, isSaved = true, artistLabel = "Adhkar")
            assertEquals(other, store.currentDhikrId())
            assertEquals(FfiAdhkarPlaybackMode.ALL, store.state.value.session!!.mode)
            assertEquals(3, store.state.value.session!!.items.size)
        }
    }

    @Test
    fun stoppingThePlayerFromOutsidePausesTheSessionAtItsPlace() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_outside_stop", clock) { store, _, bridge ->
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            bridge.emitAdhkar(store.currentDhikrId()!!, 18_000L)
            bridge.setState(PlayerUiState())
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
            assertEquals(18.0, store.state.value.session!!.positionSec, 0.01)

            bridge.commands.clear()
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            assertEquals("The first tap plays again", 1, bridge.starts.size)
            assertTrue(bridge.commands.contains(AudioCommand.SeekTo(18_000L)))
        }
    }

    @Test
    fun idlePlayerDoesNotPauseASessionThatIsStillStarting() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_idle_start", clock) { store, _, bridge ->
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            store.syncFromPlayerState(PlayerUiState())
            assertEquals(FfiAdhkarPlaybackStatus.LOADING, store.sessionStatus())

            // The idle state after our own stop belongs to the old session.
            bridge.emitAdhkar(store.currentDhikrId()!!, 1_000L)
            store.stopSession()
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            bridge.setState(PlayerUiState())
            assertEquals(FfiAdhkarPlaybackStatus.LOADING, store.sessionStatus())
        }
    }

    @Test
    fun quranTicksDoNotPauseADhikrThatIsStillStarting() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_quran_ticks", clock) { store, _, bridge ->
            bridge.emitQuran(PlaybackStatus.PLAYING, 1_000L)
            store.pressCard("morning-adhkar", "91", isSaved = false, artistLabel = "Adhkar")
            bridge.emitQuran(PlaybackStatus.PLAYING, 1_050L)
            assertEquals(FfiAdhkarPlaybackStatus.LOADING, store.sessionStatus())
            bridge.emitAdhkar("91", 100L)
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.sessionStatus())

            // A real takeover still pauses, and the first adhkar state after it resumes.
            bridge.emitQuran(PlaybackStatus.LOADING, 0L)
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
            bridge.emitQuran(PlaybackStatus.PLAYING, 0L)
            bridge.emitAdhkar("91", 200L)
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.sessionStatus())
        }
    }

    @Test
    fun quranResumedWhileADhikrIsStartingPausesTheDhikr() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_quran_resumed", clock) { store, _, bridge ->
            bridge.emitQuran(PlaybackStatus.PAUSED, 1_000L)
            store.pressCard("morning-adhkar", "91", isSaved = false, artistLabel = "Adhkar")
            bridge.emitQuran(PlaybackStatus.PLAYING, 1_000L)
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
        }
    }

    @Test
    fun quickPlayThenPauseSendsThePauseAfterTheStart() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_quick_pause", clock) { store, _, bridge ->
            store.pressCard("morning-adhkar", "91", isSaved = false, artistLabel = "Adhkar")
            store.pressCard("morning-adhkar", "91", isSaved = false, artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
            assertTrue(bridge.commands.first() is AudioCommand.StartAdhkarSession)
            assertEquals(1, bridge.starts.size)
            assertEquals(AudioCommand.Pause, bridge.commands.last())
        }
    }

    @Test
    fun aPauseWaitsForThePlayThatIsStillBeingSaved() = runBlocking {
        val clock = longArrayOf(localMs(0, 8))
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_intent_order"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val real = RustAdhkarBackend(session.nativeEngine.engine)
            val saving = CompletableDeferred<Unit>()
            val allowSave = CompletableDeferred<Unit>()
            val slow = object : AdhkarBackend by real {
                override fun setPreference(key: String, value: String, updatedAtMs: Long) {
                    if (saving.complete(Unit)) runBlocking { allowSave.await() }
                    real.setPreference(key, value, updatedAtMs)
                }
            }
            val bridge = RecordingPlayerBridge()
            val coordinator = AdhkarPlaybackCoordinator(slow, bridge, { clock[0] }, Dispatchers.IO)
            coordinator.pressCard("morning-adhkar", "91", isSaved = false, artistLabel = "Adhkar")
            saving.await()
            coordinator.toggleSessionPlayback(artistLabel = "Adhkar")
            assertTrue(bridge.commands.isEmpty())
            allowSave.complete(Unit)
            withTimeout(10_000L) {
                coordinator.session.first { it?.status == FfiAdhkarPlaybackStatus.PAUSED }
                while (bridge.commands.lastOrNull() != AudioCommand.Pause) delay(5L)
            }
            assertTrue(bridge.commands.first() is AudioCommand.StartAdhkarSession)
            coordinator.close()
        }
    }

    @Test
    fun placeInAPlayingDhikrIsSavedEveryTenSeconds() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_periodic_save", clock) { store, backend, bridge ->
            fun savedSec(): Double = Json.parseToJsonElement(backend.getPreference(ADHKAR_SESSION_PREF_KEY)!!)
                .jsonObject["positionSec"]!!.jsonPrimitive.double

            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            val dhikrId = store.currentDhikrId()!!
            bridge.emitAdhkar(dhikrId, 5_000L)
            clock[0] += 9_000L
            bridge.emitAdhkar(dhikrId, 14_000L)
            assertEquals("Not on every tick", 0.0, savedSec(), 0.01)
            clock[0] += 1_000L
            bridge.setState(bridge.uiState.value.copy(positionMs = 15_000L))
            assertEquals(15.0, savedSec(), 0.01)
            clock[0] += 1_000L
            bridge.setState(bridge.uiState.value.copy(positionMs = 16_000L))
            assertEquals(15.0, savedSec(), 0.01)
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.sessionStatus())
        }
    }

    @Test
    fun restoredSavedSessionIsDroppedWhenItsDhikrWasUnsaved() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_restore_unsaved", clock) { store, backend, bridge ->
            listOf("75", "76", "77").forEach { store.toggleFavorite(it) }
            store.pressCard(SAVED_ADHKAR_LIST_ID, "76", isSaved = true, artistLabel = "Adhkar")
            bridge.emitAdhkar("76", 6_000L)
            store.toggleSessionPlayback(artistLabel = "Adhkar")

            store.toggleFavorite("77")
            val kept = freshCoordinator(backend, RecordingPlayerBridge(), clock)
            val restored = kept.hydrateSessionIfNeeded()!!
            assertEquals("76", restored.items[restored.index.toInt()].dhikrId)
            assertEquals(6.0, restored.positionSec, 0.01)
            kept.close()

            store.toggleFavorite("76")
            val dropped = freshCoordinator(backend, RecordingPlayerBridge(), clock)
            assertNull(dropped.hydrateSessionIfNeeded())
            assertNull(backend.getPreference(ADHKAR_SESSION_PREF_KEY))
            dropped.close()
        }
    }

    @Test
    fun repeatEndsWithItsSessionAndWithTheReader() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_repeat_scope", clock) { store, _, _ ->
            val list = "morning-adhkar"
            store.pressCard(list, "91", isSaved = false, artistLabel = "Adhkar")
            store.toggleRepeat(list, "91")
            assertTrue(store.isRepeatActive(list, "91"))
            store.pressCard(list, "93", isSaved = false, artistLabel = "Adhkar")
            assertFalse(store.isRepeatActive(list, "91"))
            assertFalse(store.isRepeatActive(list, "93"))

            store.toggleRepeat(list, "96")
            assertTrue(store.isRepeatActive(list, "96"))
            store.clearArmedRepeat()
            assertFalse(store.isRepeatActive(list, "96"))
            assertTrue(store.state.value.armedRepeatDhikrIds.isEmpty())
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun lockScreenPlaceCountsTheWholeListAlsoForOneDhikr() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_list_position", clock) { store, backend, bridge ->
            val ids = backend.buildPlayAllQueueForSuperCategory("morning-adhkar").items.map { it.dhikrId }
            assertNull(store.coordinator.listPosition("morning-adhkar", "adhkar:${ids[3]}"))

            store.pressCard("morning-adhkar", ids[3], isSaved = false, artistLabel = "Adhkar")
            val start = bridge.starts.single()
            assertEquals("The player holds one clip", 1, start.items.size)
            assertEquals(
                4 to ids.size,
                store.coordinator.listPosition(start.categoryId, start.items[0].track.id),
            )
            assertNull(store.coordinator.listPosition("evening-adhkar", start.items[0].track.id))
            assertNull(store.coordinator.listPosition("morning-adhkar", "adhkar:no-such-dhikr"))
            assertNull(store.coordinator.listPosition("morning-adhkar", null))

            // Play All leaves out a row without audio; the place still counts it.
            val silent = object : AdhkarBackend by backend {
                override fun buildPlayAllQueueForSuperCategory(superId: String) =
                    backend.buildPlayAllQueueForSuperCategory(superId).let { queue ->
                        queue.copy(
                            items = queue.items.mapIndexed { i, item ->
                                if (i == 1) item.copy(playable = false) else item
                            },
                        )
                    }
            }
            val silentBridge = RecordingPlayerBridge()
            val coordinator = freshCoordinator(silent, silentBridge, clock)
            coordinator.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            val all = silentBridge.starts.single()
            assertEquals(ids.size - 1, all.items.size)
            assertEquals(3 to ids.size, coordinator.listPosition("morning-adhkar", all.items[1].track.id))
            coordinator.close()
        }
    }
    // @ai-end
}
