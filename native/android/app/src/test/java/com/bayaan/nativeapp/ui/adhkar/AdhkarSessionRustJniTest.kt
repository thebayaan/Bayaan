// @ai-generated
package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Saving, restoring and dropping the adhkar session. */
class AdhkarSessionRustJniTest : AdhkarRustJniTestBase() {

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
    fun aPassageWithoutItsWordsIsReadAgain() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("late_words"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rust = RustAdhkarBackend(session.nativeEngine.engine)
            var mushafIsOpen = false
            val backend = object : AdhkarBackend by rust {
                override fun resolvedQuranPassages(dhikrId: String) = rust.resolvedQuranPassages(dhikrId)?.let {
                    if (mushafIsOpen) it else it.copy(resolvedTexts = it.resolvedTexts.map { "" })
                }
            }
            val cache = AdhkarQuranPassagesCache()
            // 75 is Ayat al-Kursi, 78 quotes no verse.
            cache.prefetchBlocking(listOf("75", "78"), backend)
            assertFalse(cache.contains("75"))
            assertTrue(cache.contains("78"))

            mushafIsOpen = true
            cache.prefetchBlocking(listOf("75", "78"), backend)
            assertTrue(cache.get("75")!!.resolvedTexts.all { it.isNotEmpty() })
        }
    }
}
