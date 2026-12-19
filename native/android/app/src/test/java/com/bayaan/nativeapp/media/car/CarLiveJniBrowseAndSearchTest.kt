package com.bayaan.nativeapp.media.car

import android.app.Application
import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.provider.MediaStore
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaConstants
import androidx.media3.session.SessionError
import androidx.media3.session.SessionResult
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiCarPlayRequest
import com.bayaan.core.ffi.FfiCarReciter
import com.bayaan.core.ffi.FfiCarRewayah
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.ui.uploads.UserUpload
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Authentic live-JNI + Robolectric integration tests executing against the real compiled Rust
 * `BayaanEngine` (`libbayaan_ffi.so`) + real staged Quran/Reciters/i18n assets:
 * - [CarSnapshotStore] `carBuildSnapshot`, `carValidateSnapshotCoverage`, atomic `snapshot.json`,
 *   6-item search recents cap, `audioSetCarMode`, and localized `audioSetCarAyahLabel` (EN + AR).
 * - [CarBrowseTree] exact 4 root tabs (`tab:home`, `tab:library`, `tab:reciters`, `tab:surahs`),
 *   grid/list styles, 250-reciter cap, 114 surahs grouped across Juz 1–30, download & completion
 *   extras, `MAX_CHILDREN = 500` slicing, `onGetItem`, and `play:` ID round-trip codec.
 * - [CarSearch] live Rust `carVoiceSearch` (surah+reciter, phonetic folding, Levenshtein fuzz,
 *   Arabic & surah numbers, list aliases `loved`/`downloads`, blank-query resume, max 10 cap).
 * - [CarPlaybackExecutor] & [CarMediaLibraryCallback] executing custom commands (`bayaan.cycleRate`,
 *   `bayaan.toggleLove`, `bayaan.cycleRepeat`) and play requests directly against Rust + [PlayerBridge].
 */
@OptIn(ExperimentalCoroutinesApi::class)
@androidx.annotation.OptIn(UnstableApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class CarLiveJniBrowseAndSearchTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var context: Context

    // Friday 2026-12-11 14:00 UTC -> weekday = 6 (Friday) triggers Friday Al-Kahf situational card!
    private val fridayAfternoon = FfiLocalTimeContext(
        nowUnixMs = 1_796_997_600_000L,
        localYmd = "2026-12-11",
        localHour = 14u,
        localWeekday = 6u,
        tzOffsetMinutes = 0,
    )

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        CarBrand.init(context)
        CarArtworkProvider.resetForTest()
        CarArtworkProvider.configureAuthority(context.packageName)
        CarSnapshotStore.clearDiskCacheForTest()
        CarSnapshotStore.active = null
    }

    @After
    fun tearDown() {
        CarArtworkProvider.resetForTest()
        CarSnapshotStore.clearDiskCacheForTest()
        CarSnapshotStore.active = null
    }

    @Test
    fun liveRustSnapshotBuildsAll4TabsJuzGroupingCoverageAndAtomicDiskCache() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_tabs"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val snapshotDir = tempFolder.newFolder("bayaan_car_disk")
            val store = CarSnapshotStore(
                engine = port,
                snapshotDir = snapshotDir,
                timeProvider = { fridayAfternoon },
            )

            // Seed real user data via Rust UserDb using a real reciter from the live catalog!
            val firstSnapshot = store.refresh(fridayAfternoon, forceNotify = true)
            assertNotNull("Expected live Rust carBuildSnapshot", firstSnapshot)
            val sampleReciter = firstSnapshot!!.reciters.first()
            val sampleRewayah = sampleReciter.rewayat.first()

            rawEngine.toggleFavoriteReciter(sampleReciter.id, sampleRewayah.id, 1_700_000_001L)
            rawEngine.toggleFavoriteSurah(18u, sampleReciter.id, sampleRewayah.id, null, 1_700_000_002L)
            rawEngine.upsertDownloadedSurah(
                FfiDownloadedSurah(
                    reciterId = sampleReciter.id,
                    rewayatId = sampleRewayah.id,
                    surahNumber = 18u,
                    localPath = "/tmp/018_${sampleReciter.id}.mp3",
                    fileSizeBytes = 12_345_678uL,
                    downloadedAtMs = 1_700_000_003L,
                ),
            )
            // Seed 8 listening history items to verify Rust caps searchRecents strictly at 6!
            for (idx in 1..8) {
                rawEngine.recordListeningHistory(
                    entry = FfiListeningHistoryEntry(
                        id = "hist-$idx",
                        reciterId = sampleReciter.id,
                        rewayatId = sampleRewayah.id,
                        surahNumber = idx.toUShort(),
                        positionMs = 45_000uL,
                        durationMs = 180_000uL,
                        isUserUpload = false,
                        userRecitationId = null,
                        titleOverride = null,
                        artistOverride = null,
                        playCount = 1u,
                        updatedAtMs = 1_700_000_100L + idx * 1000L,
                    ),
                    incrementPlays = true,
                )
            }
            rawEngine.createPlaylist(
                FfiUserPlaylist(
                    id = "pl-commute",
                    name = "Morning Commute",
                    description = null,
                    color = "#22C55E",
                    createdAtMs = 1_700_000_010L,
                    updatedAtMs = 1_700_000_010L,
                    itemCount = 1u,
                ),
            )
            rawEngine.addPlaylistTrack(
                FfiPlaylistTrack(
                    id = "pt-1",
                    playlistId = "pl-commute",
                    surahNumber = 36u,
                    reciterId = sampleReciter.id,
                    rewayatId = sampleRewayah.id,
                    userRecitationId = null,
                    orderIndex = 0u,
                    addedAtMs = 1_700_000_011L,
                ),
            )

            // Rebuild snapshot with seeded user data and validate coverage report from Rust.
            val snapshot = store.refresh(fridayAfternoon, forceNotify = true)!!
            val coverage = store.validateCoverage(fridayAfternoon)
            assertTrue("Rust coverage errors: ${coverage.errors}", coverage.isValid)
            assertEquals(4, coverage.rootTabs.size)
            assertEquals(114u, coverage.surahsCount)
            assertTrue(coverage.juzSpanComplete)
            assertEquals(30u, coverage.juz30Count)
            assertTrue(coverage.recitersCount <= CarBrowseTree.MAX_RECITERS.toUInt())
            assertTrue(coverage.voiceAliasesPresent)
            assertEquals(CarArtworkKeys.DEFAULT_SURAH_BASE, snapshot.surahArtworkBase)
            assertEquals(CarSnapshotStore.MAX_SEARCH_RECENTS, snapshot.searchRecents.size)
            assertEquals(CarSnapshotStore.MAX_SEARCH_RECENTS, store.searchRecents.value.size)

            // Verify atomic snapshot.json written to disk and parseable for cold artwork startup.
            val persisted = File(snapshotDir, CarSnapshotStore.SNAPSHOT_FILENAME)
            assertTrue("Expected atomic snapshot.json on disk", persisted.isFile && persisted.length() > 100L)
            val diskMeta = CarArtworkKeys.extractDiskSnapshotMetadata(persisted.readText())
            assertNotNull(diskMeta)
            assertEquals(CarArtworkKeys.DEFAULT_SURAH_BASE, diskMeta!!.surahArtworkBase)

            // Verify voice aliases present in Rust snapshot metadata.
            val aliases = snapshot.voiceSearch?.listAliases.orEmpty()
            assertTrue(aliases.containsKey("loved"))
            assertTrue(aliases.containsKey("downloads"))
            assertTrue(aliases.containsKey("uploads"))

            // ── Tab Root: Strictly 4 Root Tabs (Home, Library, Reciters, Surahs) ──
            val rootItem = CarBrowseTree.root()
            assertEquals(CarBrowseTree.ROOT_ID, rootItem.mediaId)
            assertTrue(rootItem.mediaMetadata.isBrowsable == true)

            val rootTabs = CarBrowseTree.children(CarBrowseTree.ROOT_ID, snapshot)
            assertEquals(
                listOf("tab:home", "tab:library", "tab:reciters", "tab:surahs"),
                rootTabs.map { it.mediaId },
            )
            assertEquals(
                listOf("Home", "Library", "Reciters", "Surahs"),
                rootTabs.map { it.mediaMetadata.title.toString() },
            )
            // Grid style on Home, Library, Reciters; List style on Surahs.
            assertEquals(
                MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM,
                rootTabs[0].mediaMetadata.extras?.getInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_BROWSABLE),
            )
            assertEquals(
                MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM,
                rootTabs[1].mediaMetadata.extras?.getInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_BROWSABLE),
            )
            assertEquals(
                MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM,
                rootTabs[2].mediaMetadata.extras?.getInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_BROWSABLE),
            )
            assertEquals(
                MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_LIST_ITEM,
                rootTabs[3].mediaMetadata.extras?.getInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_BROWSABLE),
            )

            // ── Tab 1: Home (situational Friday Al-Kahf, Jump back in progress, grid single-item hint) ──
            val homeItems = CarBrowseTree.children(CarBrowseTree.TAB_HOME, snapshot)
            assertTrue("Home tab must not be empty", homeItems.isNotEmpty())
            val jumpBackInPlayable = homeItems.firstOrNull { item ->
                item.mediaMetadata.extras?.getString(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_GROUP_TITLE) == "Jump back in"
            }
            assertNotNull("Expected Jump back in items on Home", jumpBackInPlayable)
            assertEquals(
                MediaConstants.EXTRAS_VALUE_CONTENT_STYLE_GRID_ITEM,
                jumpBackInPlayable!!.mediaMetadata.extras?.getInt(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_SINGLE_ITEM),
            )
            assertEquals(
                MediaConstants.EXTRAS_VALUE_COMPLETION_STATUS_PARTIALLY_PLAYED,
                jumpBackInPlayable.mediaMetadata.extras?.getInt(MediaConstants.EXTRAS_KEY_COMPLETION_STATUS),
            )
            val pct = jumpBackInPlayable.mediaMetadata.extras?.getDouble(MediaConstants.EXTRAS_KEY_COMPLETION_PERCENTAGE)
            assertNotNull(pct)
            assertTrue("Expected partial completion ~0.25, got $pct", pct!! in 0.2..0.3)

            // ── Tab 2: Library & drill-down into Loved / Downloads / Playlists ──
            val libraryItems = CarBrowseTree.children(CarBrowseTree.TAB_LIBRARY, snapshot)
            val libraryIds = libraryItems.map { it.mediaId }
            assertTrue(libraryIds.contains("list:loved"))
            assertTrue(libraryIds.contains("list:playlists"))
            assertTrue(libraryIds.contains("list:downloads"))

            val downloadedItems = CarBrowseTree.children("list:downloads", snapshot)
            assertEquals(1, downloadedItems.size)
            assertEquals(
                CarBrowseTree.STATUS_DOWNLOADED,
                downloadedItems.first().mediaMetadata.extras?.getLong(CarBrowseTree.DOWNLOAD_STATUS_EXTRA),
            )

            // ── Tab 3: Reciters (favorites-first, <= 250 cap) ──
            val reciterItems = CarBrowseTree.children(CarBrowseTree.TAB_RECITERS, snapshot)
            assertTrue(reciterItems.isNotEmpty())
            assertTrue(reciterItems.size <= CarBrowseTree.MAX_RECITERS)
            assertEquals("reciter:${sampleReciter.id}", reciterItems.first().mediaId)
            assertEquals(
                "Favorite reciters",
                reciterItems.first().mediaMetadata.extras?.getString(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_GROUP_TITLE),
            )

            // ── Tab 4: Surahs (all 114 surahs grouped across Juz 1..30) ──
            val surahItems = CarBrowseTree.children(CarBrowseTree.TAB_SURAHS, snapshot)
            assertEquals(114, surahItems.size)
            assertEquals("surah:1", surahItems.first().mediaId)
            assertEquals("surah:114", surahItems.last().mediaId)
            val firstJuzGroup = surahItems.first().mediaMetadata.extras?.getString(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_GROUP_TITLE)
            val lastJuzGroup = surahItems.last().mediaMetadata.extras?.getString(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_GROUP_TITLE)
            assertTrue("First surah must be in Juz 1, got $firstJuzGroup", firstJuzGroup?.startsWith("Juz 1") == true)
            assertEquals("Juz 30", lastJuzGroup)

            // Drilling into Surah 18 offers playable reciter items & onGetItem resolves nodes cleanly.
            val surah18Reciters = CarBrowseTree.children("surah:18", snapshot)
            assertTrue(surah18Reciters.isNotEmpty())
            assertTrue(surah18Reciters.all { it.mediaMetadata.isPlayable == true })

            val resolvedSurah18 = CarBrowseTree.getItem("surah:18", snapshot)
            assertNotNull(resolvedSurah18)
            assertEquals("surah:18", resolvedSurah18!!.mediaId)
            assertTrue(resolvedSurah18.mediaMetadata.artworkUri.toString().endsWith("/surah-18"))
            assertNotNull(CarBrowseTree.getItem(surah18Reciters.first().mediaId, snapshot))
            assertNull(CarBrowseTree.getItem("nonexistent:node", snapshot))
        }
    }

    @Test
    fun browseTreeStrictlyCapsRecitersAt250AndSlicesAt500() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_reciter_cap"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val base = UniFfiCarEnginePort(session.nativeEngine.engine).carBuildSnapshot(fridayAfternoon)
            val synthetic310 = (1..310).map { i ->
                FfiCarReciter(
                    id = "r-$i",
                    name = "Reciter $i",
                    artwork = FfiCarArtwork.Monogram("R$i", "#0F766E"),
                    isFavorite = i > 305, // last 5 are favorites -> must float to top!
                    rewayat = listOf(FfiCarRewayah("hafs", "Hafs", "hafs", listOf(1u, 18u))),
                )
            }
            val bloatedSnapshot = base.copy(reciters = synthetic310)
            val recitersTab = CarBrowseTree.children(CarBrowseTree.TAB_RECITERS, bloatedSnapshot)

            assertEquals("Reciters tab must strictly cap at 250", 250, recitersTab.size)
            for (idx in 0 until 5) {
                assertEquals(
                    "Favorites must appear first in Reciters tab",
                    "Favorite reciters",
                    recitersTab[idx].mediaMetadata.extras?.getString(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_GROUP_TITLE),
                )
            }
            assertEquals(
                "All reciters",
                recitersTab[5].mediaMetadata.extras?.getString(MediaConstants.EXTRAS_KEY_CONTENT_STYLE_GROUP_TITLE),
            )

            // Pagination slicing safety & MAX_CHILDREN = 500 cap.
            val big = (1..2000).toList()
            assertEquals(500, CarBrowseTree.slice(big, 0, Int.MAX_VALUE).size)
            assertEquals(listOf(1, 2, 3, 4), CarBrowseTree.slice((1..10).toList(), 0, 4))
            assertEquals(listOf(9, 10), CarBrowseTree.slice((1..10).toList(), 2, 4))
            assertTrue(CarBrowseTree.slice((1..10).toList(), -1, 4).isEmpty())
            assertTrue(CarBrowseTree.slice((1..10).toList(), 0, 0).isEmpty())
            assertTrue(CarBrowseTree.slice((1..10).toList(), Int.MAX_VALUE, Int.MAX_VALUE).isEmpty())
        }
    }

    @Test
    fun playIdCodecRoundTripsAll7RequestsWithArabicAndTildes() {
        val requests = listOf(
            FfiCarPlayRequest.Surah("alafasy", "hafs", 18u, 42.5),
            FfiCarPlayRequest.Playlist("a~b ق/ر?x=1&y", system = false, startIndex = 2u),
            FfiCarPlayRequest.Loved(shuffle = true, startIndex = 0u),
            FfiCarPlayRequest.Downloads(startIndex = 1u),
            FfiCarPlayRequest.Uploads(startIndex = 0u),
            FfiCarPlayRequest.Resume("rec-1"),
            FfiCarPlayRequest.Random,
        )
        requests.forEach { req ->
            val id = CarBrowseTree.playId(req, key = "key~with~tildes")
            assertEquals(req, CarBrowseTree.playRequestFromPlayId(id))
        }
        val kahf = CarBrowseTree.surahRequest("r1", "hafs", 18)
        assertNotEquals(
            CarBrowseTree.playId(kahf, "now:kahf"),
            CarBrowseTree.playId(kahf, "more:r1:18"),
        )
        assertNull(CarBrowseTree.playRequestFromPlayId("tab:home"))
    }

    @Test
    fun liveRustVoiceSearchHandlesSurahsRecitersPhoneticsAliasesResumeAndMax10() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_voice_search"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val initial = port.carBuildSnapshot(fridayAfternoon)
            val mishary = initial.reciters.firstOrNull { it.name.contains("Mishary", ignoreCase = true) }
                ?: initial.reciters.first()
            val rw = mishary.rewayat.first()

            // Seed loved, download, and listening history so list aliases & blank resume return real hits.
            rawEngine.toggleFavoriteSurah(18u, mishary.id, rw.id, null, 1_700_000_001L)
            rawEngine.upsertDownloadedSurah(
                FfiDownloadedSurah(
                    reciterId = mishary.id,
                    rewayatId = rw.id,
                    surahNumber = 36u,
                    localPath = "/tmp/036.mp3",
                    fileSizeBytes = 100_000uL,
                    downloadedAtMs = 1_700_000_002L,
                ),
            )
            rawEngine.recordListeningHistory(
                entry = FfiListeningHistoryEntry(
                    id = "resume-1",
                    reciterId = mishary.id,
                    rewayatId = rw.id,
                    surahNumber = 2u,
                    positionMs = 90_000uL,
                    durationMs = 300_000uL,
                    isUserUpload = false,
                    userRecitationId = null,
                    titleOverride = null,
                    artistOverride = null,
                    playCount = 1u,
                    updatedAtMs = 1_700_000_003L,
                ),
                incrementPlays = true,
            )

            val search = CarSearch(engine = port, timeProvider = { fridayAfternoon })

            // 1. Surah + Reciter split ("al kahf by mishary")
            val kahfByMishary = search.searchMatches("al kahf by ${mishary.name.substringBefore(' ')}")
            assertTrue("Expected match for kahf by reciter", kahfByMishary.isNotEmpty())
            val req1 = kahfByMishary.first().request as FfiCarPlayRequest.Surah
            assertEquals(18.toUShort(), req1.surahId)

            // 2. Phonetic folding ("Yaseen" -> Surah 36), translation ("the cave" -> 18), number ("18"), Arabic ("الكهف"), fuzzy ("surat al kahaf")
            assertEquals(36.toUShort(), (search.searchMatches("Yaseen").first().request as FfiCarPlayRequest.Surah).surahId)
            assertEquals(18.toUShort(), (search.searchMatches("the cave").first().request as FfiCarPlayRequest.Surah).surahId)
            assertEquals(18.toUShort(), (search.searchMatches("18").first().request as FfiCarPlayRequest.Surah).surahId)
            assertEquals(18.toUShort(), (search.searchMatches("الكهف").first().request as FfiCarPlayRequest.Surah).surahId)
            assertEquals(18.toUShort(), (search.searchMatches("surat al kahaf").first().request as FfiCarPlayRequest.Surah).surahId)

            // 3. List aliases ("favorites" -> Loved, "offline" -> Downloads)
            val favMatch = search.searchMatches("my favorites", shuffle = true).first()
            val lovedReq = favMatch.request as FfiCarPlayRequest.Loved
            assertEquals(true, lovedReq.shuffle)

            val offlineMatch = search.searchMatches("offline").first()
            assertTrue(offlineMatch.request is FfiCarPlayRequest.Downloads)

            // 4. Blank query resumes via Jump back in
            val resumeMatches = search.searchMatches("")
            assertTrue(resumeMatches.firstOrNull()?.request is FfiCarPlayRequest.Resume)

            // 5. MediaItem mapping & Android Assistant extras hint extraction + max 10 cap
            val extras = Bundle().apply {
                putString(MediaStore.EXTRA_MEDIA_ARTIST, mishary.name)
                putString(MediaStore.EXTRA_MEDIA_FOCUS, "vnd.android.cursor.item/playlist")
                putBoolean(CarSearch.EXTRA_SHUFFLE, true)
            }
            val hints = CarSearch.extractSearchHints(extras)
            assertEquals(mishary.name, hints.artistHint)
            assertTrue(hints.wantsPlaylist)
            assertTrue(hints.shuffle)

            val mediaItems = search.searchMediaItems("Surah Kahf", maxResults = 50)
            assertTrue(mediaItems.isNotEmpty() && mediaItems.size <= CarSearch.MAX_RESULTS)
            assertTrue(mediaItems.first().mediaMetadata.isPlayable == true)
            assertTrue(mediaItems.first().mediaId.startsWith(CarBrowseTree.PREFIX_PLAY))

            // 6. Voice-play MediaItem resolution (blank query -> Resume)
            val blankVoiceItem = MediaItem.Builder()
                .setMediaId("")
                .setRequestMetadata(MediaItem.RequestMetadata.Builder().setSearchQuery("").build())
                .build()
            assertEquals(FfiCarPlayRequest.Resume(null), search.resolvePlayRequest(blankVoiceItem))
        }
    }

    @Test
    fun carModeAyahLabelCustomCommandsAndPlayExecutionIntegrateWithRust() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_commands"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val transitions = mutableListOf<FfiUnifiedAudioTransition>()
            val store = CarSnapshotStore(
                engine = port,
                snapshotDir = tempFolder.newFolder("bayaan_car_cmd"),
                timeProvider = { fridayAfternoon },
                onAudioTransition = { transitions += it },
            )
            val bridge = InMemoryPlayerBridge(PlayerUiState(playbackRate = 1.0f, repeatMode = RepeatMode.OFF))
            val executor = CarPlaybackExecutor(
                engine = port,
                snapshotStore = store,
                playerBridgeProvider = { bridge },
            )
            val search = CarSearch(engine = port, timeProvider = { fridayAfternoon })
            val callback = CarMediaLibraryCallback(
                ownPackage = context.packageName,
                snapshotStore = store,
                carSearch = search,
                playbackExecutor = executor,
                playerBridgeProvider = { bridge },
                scope = backgroundScope,
                ioDispatcher = Dispatchers.Unconfined,
            )

            // 1. Connecting car enables Rust audioSetCarMode(true)
            store.setCarConnected(true)
            assertTrue(store.isCarConnected.value)
            assertTrue("Expected Rust audioSetCarMode(true) transition", transitions.any { it.carMode })

            // 2. Localized Car Ayah Label via Rust i18n key `player:car.ayahOf` (EN & AR)
            rawEngine.setLanguage(FfiLanguageCode.EN)
            val enLabel = store.updateCarAyahLabel(12, 110)
            assertEquals("Ayah 12 of 110", enLabel)

            rawEngine.setLanguage(FfiLanguageCode.AR)
            val arLabel = store.updateCarAyahLabel(12, 110)
            assertEquals("الآية ١٢ من ١١٠", arLabel)
            rawEngine.setLanguage(FfiLanguageCode.EN)

            // 3. Execute a Surah play request -> loads queue into PlayerBridge
            val snapshot = store.ensureLoaded()!!
            val reciter = snapshot.reciters.first()
            val rw = reciter.rewayat.first()
            assertTrue(executor.execute(FfiCarPlayRequest.Surah(reciter.id, rw.id, 18u, 30.0)))
            assertEquals(18, bridge.uiState.value.currentTrack?.surah)
            assertEquals(30_000L, bridge.uiState.value.positionMs)

            // 4. Custom command: bayaan.cycleRate cycles via Rust carNextPlaybackRate (1.0 -> 1.25 -> 1.5 -> 0.75 -> 1.0)
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_RATE).resultCode)
            assertEquals(1.25f, bridge.uiState.value.playbackRate, 0.001f)
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_RATE).resultCode)
            assertEquals(1.5f, bridge.uiState.value.playbackRate, 0.001f)
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_RATE).resultCode)
            assertEquals(0.75f, bridge.uiState.value.playbackRate, 0.001f)
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_RATE).resultCode)
            assertEquals(1.0f, bridge.uiState.value.playbackRate, 0.001f)

            // 5. Custom command: bayaan.toggleLove persists in real Rust UserDb
            assertFalse(executor.isCurrentTrackLoved())
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_TOGGLE_LOVE).resultCode)
            assertTrue(executor.isCurrentTrackLoved())

            // 6. Custom command: bayaan.cycleRepeat & unsupported command rejection
            assertEquals(SessionResult.RESULT_SUCCESS, callback.executeCustomAction(CarSessionCommands.ACTION_CYCLE_REPEAT).resultCode)
            assertEquals(RepeatMode.ALL, bridge.uiState.value.repeatMode)
            assertEquals(SessionError.ERROR_NOT_SUPPORTED, callback.executeCustomAction("bayaan.unknown").resultCode)

            // 7. Disconnecting car disables Rust audioSetCarMode(false)
            store.setCarConnected(false)
            assertFalse(store.isCarConnected.value)
            assertFalse("Expected final Rust carMode == false", transitions.last().carMode)

            store.close()
        }
    }

    @Test
    fun carArtworkForwardingPlayerRewritesRemoteArtworkToContentUriOnlyInCarMode() {
        val realExo = ExoPlayer.Builder(context).build()
        var carMode = false
        val remoteUrl = "https://cdn.thebayaan.com/reciters/alafasy.png"
        val currentArtwork = FfiCarArtwork.Url(remoteUrl)
        val observedMetadata = mutableListOf<MediaMetadata>()

        val decorator = CarArtworkForwardingPlayer(
            player = realExo,
            isCarModeActive = { carMode },
            nowPlayingArtworkProvider = { currentArtwork },
            isLightArtworkProvider = { false },
        )
        val listener = object : Player.Listener {
            override fun onMediaMetadataChanged(mediaMetadata: MediaMetadata) {
                observedMetadata += mediaMetadata
            }
        }
        decorator.addListener(listener)

        try {
            realExo.setMediaItem(
                MediaItem.Builder()
                    .setMediaId("surah:alafasy:hafs:18")
                    .setUri("https://cdn.thebayaan.com/audio/018.mp3")
                    .setMediaMetadata(
                        MediaMetadata.Builder()
                            .setTitle("Al-Kahf")
                            .setArtworkUri(Uri.parse(remoteUrl))
                            .build(),
                    )
                    .build(),
            )

            // Disconnected from Android Auto: remote HTTPS URI passes through untouched.
            assertEquals(remoteUrl, decorator.mediaMetadata.artworkUri?.toString())

            // Connected to Android Auto: remote HTTPS URI is rewritten to content://<pkg>.bayaancar.artwork/...
            carMode = true
            val rewrittenUri = decorator.mediaMetadata.artworkUri
            assertNotNull("Expected content:// artwork URI in car mode", rewrittenUri)
            assertEquals("content", rewrittenUri!!.scheme)
            assertTrue(rewrittenUri.authority!!.endsWith(CarArtworkProvider.AUTHORITY_SUFFIX))

            // Emitting notifyCarMetadataChanged pushes rewritten content:// metadata to Media3 listeners.
            observedMetadata.clear()
            decorator.notifyCarMetadataChanged()
            assertEquals(1, observedMetadata.size)
            assertEquals("content", observedMetadata.single().artworkUri?.scheme)

            // Disconnecting restores original metadata cleanly.
            carMode = false
            assertEquals(remoteUrl, decorator.mediaMetadata.artworkUri?.toString())
        } finally {
            decorator.removeListener(listener)
            realExo.release()
        }
    }

    @Test
    fun carPlaybackExecutorUsesCanonicalUploadIdAndResolvesUploadsInLovedAndPlaylists() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_uploads_parity"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(
                engine = port,
                snapshotStore = store,
                playerBridgeProvider = { bridge },
            )
            val uploadFile = File(tempFolder.newFolder("car_up_files"), "my_yasin.mp3").apply {
                writeBytes(ByteArray(512) { 0x66 })
            }
            val uploadId = "upload-car-36"
            rawEngine.upsertUserUpload(
                FfiUserUpload(
                    id = uploadId,
                    localPath = uploadFile.absolutePath,
                    originalFilename = "my_yasin.mp3",
                    title = "My Ya-Sin Recording",
                    reciterId = null,
                    customReciterId = null,
                    surahNumber = 36u,
                    startVerse = null,
                    endVerse = null,
                    durationMs = 95_000uL,
                    uploadType = null,
                    category = null,
                    rewayah = "Hafs",
                    style = null,
                    recordingType = null,
                    isPersonal = true,
                    createdAtMs = 1_700_000_001L,
                    updatedAtMs = 1_700_000_001L,
                ),
            )

            // 1. playUploads loads canonical UserUpload.trackIdFor(id) ("upload-<id>")
            assertTrue(executor.execute(FfiCarPlayRequest.Uploads(startIndex = 0u)))
            assertEquals(UserUpload.trackIdFor(uploadId), bridge.uiState.value.currentTrack?.id)
            assertEquals(uploadFile.absolutePath, bridge.uiState.value.currentTrack?.localPath)

            // 2. toggleCurrentTrackLove & isCurrentTrackLoved support user uploads via userRecitationId
            assertFalse(executor.isCurrentTrackLoved())
            assertEquals(true, executor.toggleCurrentTrackLove())
            assertTrue(executor.isCurrentTrackLoved())
            assertTrue(rawEngine.listFavoriteSurahs().any { it.userRecitationId == uploadId })

            // 3. playLoved resolves loved user upload tracks cleanly
            assertTrue(executor.execute(FfiCarPlayRequest.Loved(shuffle = false, startIndex = 0u)))
            assertEquals(UserUpload.trackIdFor(uploadId), bridge.uiState.value.currentTrack?.id)

            // 4. playPlaylist resolves user upload tracks inside custom playlists cleanly
            rawEngine.createPlaylist(
                FfiUserPlaylist(
                    id = "pl-car-uploads",
                    name = "Car Uploads",
                    description = null,
                    color = "#22C55E",
                    createdAtMs = 1_700_000_010L,
                    updatedAtMs = 1_700_000_010L,
                    itemCount = 1u,
                ),
            )
            rawEngine.addPlaylistTrack(
                FfiPlaylistTrack(
                    id = "pt-car-up-1",
                    playlistId = "pl-car-uploads",
                    surahNumber = 36u,
                    reciterId = "upload",
                    rewayatId = null,
                    userRecitationId = uploadId,
                    orderIndex = 0u,
                    addedAtMs = 1_700_000_011L,
                ),
            )
            assertTrue(executor.execute(FfiCarPlayRequest.Playlist("pl-car-uploads", system = false, startIndex = 0u)))
            assertEquals(UserUpload.trackIdFor(uploadId), bridge.uiState.value.currentTrack?.id)

            // 5. Arabic localization of Android Auto 4 root tabs via CarBrowseTree.localizedTabTitle
            rawEngine.setLanguage(FfiLanguageCode.AR)
            val snap = store.refresh(fridayAfternoon)!!
            val arTabs = CarBrowseTree.children(
                parentId = CarBrowseTree.ROOT_ID,
                snapshot = snap,
                tabTitleResolver = { tab ->
                    CarBrowseTree.localizedTabTitle(tab, rawEngine::translate)
                },
            )
            assertEquals(listOf("الرئيسية", "مكتبتي", "القرّاء", "السور"), arTabs.map { it.mediaMetadata.title.toString() })
            rawEngine.setLanguage(FfiLanguageCode.EN)
            store.close()
        }
    }
}
