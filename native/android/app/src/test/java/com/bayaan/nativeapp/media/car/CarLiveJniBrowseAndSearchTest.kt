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
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionError
import androidx.media3.session.SessionResult
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiCarItem
import com.bayaan.core.ffi.FfiCarItemAction
import com.bayaan.core.ffi.FfiCarPlayRequest
import com.bayaan.core.ffi.FfiCarReciter
import com.bayaan.core.ffi.FfiCarRewayah
import com.bayaan.core.ffi.FfiCarSnapshot
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimeContext
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.ui.uploads.UserUpload
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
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
            // The car shows one card per reciter, so each entry needs its own.
            firstSnapshot.reciters.take(8).forEachIndexed { i, reciter ->
                val idx = i + 1
                rawEngine.recordListeningHistory(
                    entry = FfiListeningHistoryEntry(
                        id = "hist-$idx",
                        reciterId = reciter.id,
                        rewayatId = reciter.rewayat.first().id,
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
    fun carPlaybackExecutorUsesCanonicalUploadIdAndLeavesUploadsOutOfLovedAndPlaylists() {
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

            // 3. The car's Loved list hides uploads, so a library of loved uploads has nothing to play
            assertFalse(executor.execute(FfiCarPlayRequest.Loved(shuffle = false, startIndex = 0u)))
            assertEquals(UserUpload.trackIdFor(uploadId), bridge.uiState.value.currentTrack?.id)

            // 4. The same rule applies to a playlist that holds only uploads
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
            assertFalse(executor.execute(FfiCarPlayRequest.Playlist("pl-car-uploads", system = false, startIndex = 0u)))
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

    // @ai-start
    /** Every row the car shows in [listId], with the queue that tapping it starts. */
    private fun tapEveryRow(
        store: CarSnapshotStore,
        executor: CarPlaybackExecutor,
        bridge: InMemoryPlayerBridge,
        listId: String,
    ): List<Pair<FfiCarItem, PlayerUiState>> {
        val rows = store.latestSnapshot!!.lists.first { it.id == listId }.items
        return rows.map { row ->
            val request = (row.action as FfiCarItemAction.Play).request
            assertTrue("Expected ${row.id} to play", executor.execute(request))
            row to bridge.uiState.value
        }
    }

    private fun assertRowsPlayWhatTheySay(taps: List<Pair<FfiCarItem, PlayerUiState>>) {
        for ((row, state) in taps) {
            val track = state.currentTrack!!
            assertEquals(row.id, (row.artwork as FfiCarArtwork.Surah).surahId.toInt(), track.surah)
            assertEquals(row.id, row.subtitle, track.artist)
        }
    }

    private fun upload(id: String, createdAtMs: Long) = FfiUserUpload(
        id = id,
        localPath = "/tmp/$id.mp3",
        originalFilename = "$id.mp3",
        title = null,
        reciterId = null,
        customReciterId = null,
        surahNumber = 36u,
        startVerse = null,
        endVerse = null,
        durationMs = 95_000uL,
        uploadType = null,
        category = null,
        rewayah = null,
        style = null,
        recordingType = null,
        isPersonal = true,
        createdAtMs = createdAtMs,
        updatedAtMs = createdAtMs,
    )

    private fun heard(reciterId: String, rewayatId: String, surah: UShort, atMs: Long) = FfiListeningHistoryEntry(
        id = "heard-$reciterId-$rewayatId-$surah",
        reciterId = reciterId,
        rewayatId = rewayatId,
        surahNumber = surah,
        positionMs = 45_000uL,
        durationMs = 180_000uL,
        isUserUpload = false,
        userRecitationId = null,
        titleOverride = null,
        artistOverride = null,
        playCount = 1u,
        updatedAtMs = atMs,
    )

    private fun download(reciterId: String, rewayatId: String, surah: UShort, atMs: Long) = FfiDownloadedSurah(
        reciterId = reciterId,
        rewayatId = rewayatId,
        surahNumber = surah,
        localPath = "/tmp/$surah.mp3",
        fileSizeBytes = 100_000uL,
        downloadedAtMs = atMs,
    )

    @Test
    fun tappedLovedPlaylistAndDownloadRowsPlayTheirOwnSurah() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_row_alignment"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val (first, second) = port.carBuildSnapshot(fridayAfternoon).reciters
                .filter { r -> r.rewayat.first().surahIds.size == 114 }
                .take(2)
            val firstRw = first.rewayat.first().id
            val secondRw = second.rewayat.first().id
            rawEngine.upsertUserUpload(upload("row-upload", createdAtMs = 1L))

            rawEngine.toggleFavoriteSurah(18u, first.id, firstRw, null, 1_000L)
            rawEngine.toggleFavoriteSurah(36u, second.id, secondRw, null, 2_000L)
            rawEngine.toggleFavoriteSurah(36u, null, null, "row-upload", 3_000L)

            rawEngine.createPlaylist(
                FfiUserPlaylist(
                    id = "pl-mixed",
                    name = "Mixed",
                    description = null,
                    color = "#22C55E",
                    createdAtMs = 1L,
                    updatedAtMs = 1L,
                    itemCount = 0u,
                ),
            )
            fun addToPlaylist(id: String, surah: UShort, reciterId: String, rewayatId: String?, uploadId: String?, order: UInt) =
                rawEngine.addPlaylistTrack(
                    FfiPlaylistTrack(
                        id = id,
                        playlistId = "pl-mixed",
                        surahNumber = surah,
                        reciterId = reciterId,
                        rewayatId = rewayatId,
                        userRecitationId = uploadId,
                        orderIndex = order,
                        addedAtMs = 1L,
                    ),
                )
            addToPlaylist("i0", 36u, "upload", null, "row-upload", 0u)
            addToPlaylist("i1", 55u, first.id, firstRw, null, 1u)
            addToPlaylist("i2", 67u, second.id, secondRw, null, 2u)

            rawEngine.upsertDownloadedSurah(download(first.id, firstRw, 1u, 1_000L))
            rawEngine.upsertDownloadedSurah(download(second.id, secondRw, 2u, 2_000L))
            store.refresh()

            // The phone's library moves on while the car still shows the lists above.
            rawEngine.toggleFavoriteSurah(56u, first.id, firstRw, null, 4_000L)
            rawEngine.upsertDownloadedSurah(download(first.id, firstRw, 3u, 3_000L))

            val loved = tapEveryRow(store, executor, bridge, "loved")
            assertEquals(2, loved.size)
            assertRowsPlayWhatTheySay(loved)

            val playlist = tapEveryRow(store, executor, bridge, "playlist:pl-mixed")
            assertEquals(2, playlist.size)
            assertRowsPlayWhatTheySay(playlist)

            val downloads = tapEveryRow(store, executor, bridge, "downloads")
            assertEquals(2, downloads.size)
            assertRowsPlayWhatTheySay(downloads)
            for ((row, state) in downloads) {
                val surah = (row.artwork as FfiCarArtwork.Surah).surahId
                assertEquals("/tmp/$surah.mp3", state.currentTrack?.localPath)
            }

            // A spoken request names no row, so it plays the library as it is now.
            assertTrue(executor.execute(FfiCarPlayRequest.Loved(shuffle = null, startIndex = 0u), spoken = true))
            assertEquals(listOf<Int?>(56, 36, 18), bridge.uiState.value.queue.map { it.surah })
            store.close()
        }
    }

    @Test
    fun systemPlaylistRowsPlayInTheRewayahLastHeardOrTheFullestOne() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_system_rewayah"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciters = port.carBuildSnapshot(fridayAfternoon).reciters

            fun assertSystemPlaylistsPlayIn(reciterId: String, rewayatId: String): Int {
                val systemLists = store.refresh()!!.lists.filter { it.id.startsWith("system:") }
                for (list in systemLists) {
                    val taps = tapEveryRow(store, executor, bridge, list.id)
                    assertRowsPlayWhatTheySay(taps)
                    val shown = list.items.map { (it.artwork as FfiCarArtwork.Surah).surahId.toInt() }
                    for ((_, state) in taps) {
                        assertEquals(list.id, shown, state.queue.map { it.surah })
                        assertTrue(state.queue.all { it.reciterId == reciterId && it.rewayahId == rewayatId })
                    }
                }
                return systemLists.sumOf { it.items.size }
            }

            // A short first rewayah must not take over the surahs it happens to hold.
            val shortFirst = reciters.first { r ->
                r.rewayat.first().surahIds.size < 114 && r.rewayat.drop(1).any { it.surahIds.size == 114 }
            }
            val full = shortFirst.rewayat.first { it.surahIds.size == 114 }
            rawEngine.recordListeningHistory(heard(shortFirst.id, full.id, 1u, 1_000L), incrementPlays = true)
            val fullCount = assertSystemPlaylistsPlayIn(shortFirst.id, full.id)

            rawEngine.recordListeningHistory(heard(shortFirst.id, "gone-from-catalog", 2u, 2_000L), incrementPlays = true)
            assertSystemPlaylistsPlayIn(shortFirst.id, full.id)

            // A partial reciter: missing surahs are neither listed nor queued.
            val partial = reciters.first { r ->
                r.rewayat.size == 1 && 114.toUShort() in r.rewayat[0].surahIds && 18.toUShort() !in r.rewayat[0].surahIds
            }
            val partialRw = partial.rewayat[0]
            rawEngine.recordListeningHistory(
                heard(partial.id, partialRw.id, partialRw.surahIds.first(), 3_000L),
                incrementPlays = true,
            )
            val partialCount = assertSystemPlaylistsPlayIn(partial.id, partialRw.id)
            assertTrue(partialCount in 1 until fullCount)

            // Listening on after the lists were built does not change what they play.
            val twoFull = reciters.first { r -> r.rewayat.count { it.surahIds.size == 114 } >= 2 }
            val (shownRw, laterRw) = twoFull.rewayat.filter { it.surahIds.size == 114 }
            rawEngine.recordListeningHistory(heard(twoFull.id, shownRw.id, 1u, 4_000L), incrementPlays = true)
            val shownList = store.refresh()!!.lists.first { it.id.startsWith("system:") }
            rawEngine.recordListeningHistory(heard(twoFull.id, laterRw.id, 1u, 5_000L), incrementPlays = true)
            for ((_, state) in tapEveryRow(store, executor, bridge, shownList.id)) {
                assertTrue(state.queue.all { it.reciterId == twoFull.id && it.rewayahId == shownRw.id })
            }
            store.close()
        }
    }

    @Test
    fun voiceRequestsThatNameTheReciterResolveWhenAssistantAlsoSendsTheArtist() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_voice_artist"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val port = UniFfiCarEnginePort(session.nativeEngine.engine)
            val search = CarSearch(engine = port, timeProvider = { fridayAfternoon })
            val mishary = port.carBuildSnapshot(fridayAfternoon).reciters
                .first { it.name.contains("Mishary", ignoreCase = true) }
            val artist = Bundle().apply { putString(MediaStore.EXTRA_MEDIA_ARTIST, mishary.name) }
            fun spoken(query: String) = MediaItem.Builder()
                .setRequestMetadata(
                    MediaItem.RequestMetadata.Builder().setSearchQuery(query).setExtras(artist).build(),
                )
                .build()

            val byName = search.resolvePlayRequest(spoken(mishary.name)) as FfiCarPlayRequest.Surah
            assertEquals(mishary.id, byName.reciterId)

            // The surah alone still honours the artist extra.
            for (query in listOf("Al-Kahf by ${mishary.name}", "Al-Kahf")) {
                val kahf = search.resolvePlayRequest(spoken(query)) as FfiCarPlayRequest.Surah
                assertEquals(query, 18.toUShort(), kahf.surahId)
                assertEquals(query, mishary.id, kahf.reciterId)
            }
            assertTrue(search.searchMediaItems("Al-Kahf by ${mishary.name}", extras = artist).isNotEmpty())
        }
    }

    @Test
    fun scheduledRefreshCannotBeHeldBackAndOnlyReportsRealChanges() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_debounce"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            var builds = 0
            val live = UniFfiCarEnginePort(rawEngine)
            val port = object : CarEnginePort by live {
                override fun carBuildSnapshot(time: FfiLocalTimeContext): FfiCarSnapshot {
                    builds++
                    return live.carBuildSnapshot(time)
                }
            }
            val store = CarSnapshotStore(
                engine = port,
                snapshotDir = tempFolder.newFolder("car_debounce_disk"),
                scope = backgroundScope,
                ioDispatcher = StandardTestDispatcher(testScheduler),
                timeProvider = { fridayAfternoon.copy(nowUnixMs = fridayAfternoon.nowUnixMs + builds) },
                elapsedMs = { testScheduler.currentTime },
            )
            store.refresh()
            var reports = 0
            store.addSnapshotListener { reports++ }

            repeat(7) {
                store.scheduleRefresh()
                advanceTimeBy(1_500L)
            }
            runCurrent()
            assertEquals("10.5 s of steady updates must rebuild once", 2, builds)
            assertEquals("A rebuild that changes only its own time is not a change", 0, reports)

            val reciter = store.latestSnapshot!!.reciters.first()
            rawEngine.toggleFavoriteSurah(18u, reciter.id, reciter.rewayat.first().id, null, 1_000L)
            store.scheduleRefresh()
            advanceTimeBy(10_001L)
            assertEquals(1, reports)
            store.close()
        }
    }

    @Test
    fun libraryChangesAndPlaybackProgressRefreshTheCarOnlyWhileConnected() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_live_updates"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            var builds = 0
            val live = UniFfiCarEnginePort(session.nativeEngine.engine)
            val port = object : CarEnginePort by live {
                override fun carBuildSnapshot(time: FfiLocalTimeContext): FfiCarSnapshot {
                    builds++
                    return live.carBuildSnapshot(time)
                }
            }
            val dispatcher = StandardTestDispatcher(testScheduler)
            val store = CarSnapshotStore(
                engine = port,
                scope = backgroundScope,
                ioDispatcher = dispatcher,
                timeProvider = { fridayAfternoon },
                elapsedMs = { testScheduler.currentTime },
            )
            val events = MutableSharedFlow<FfiEngineEvent>()
            val bridge = InMemoryPlayerBridge(PlayerUiState(durationMs = 100_000L))
            val callback = CarMediaLibraryCallback(
                ownPackage = context.packageName,
                snapshotStore = store,
                carSearch = CarSearch(engine = port, timeProvider = { fridayAfternoon }),
                playbackExecutor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge }),
                playerBridgeProvider = { bridge },
                scope = backgroundScope,
                ioDispatcher = dispatcher,
                engineEventsProvider = { events },
            )
            backgroundScope.launch { callback.refreshOnChangesWhileConnected() }
            runCurrent()

            suspend fun buildsAfter(change: suspend () -> Unit): Int {
                val before = builds
                change()
                advanceTimeBy(2_500L)
                return builds - before
            }
            val loved = FfiEngineEvent.UserDataChanged(listOf(FfiUserDataDomain.LOVED_TRACKS))

            assertEquals(0, buildsAfter { events.emit(loved) })
            assertEquals("Connecting refreshes once", 1, buildsAfter { store.setCarConnected(true) })
            assertEquals(1, buildsAfter { events.emit(loved) })
            assertEquals(
                0,
                buildsAfter { events.emit(FfiEngineEvent.UserDataChanged(listOf(FfiUserDataDomain.NOTES))) },
            )
            assertEquals(0, buildsAfter { bridge.dispatch(AudioCommand.SeekTo(9_000L)) })
            assertEquals(1, buildsAfter { bridge.dispatch(AudioCommand.SeekTo(11_000L)) })
            store.setCarConnected(false)
            runCurrent()
            assertEquals(0, buildsAfter { events.emit(loved) })
            store.close()
        }
    }

    private val dhikr = AudioTrack(
        id = "dhikr-1",
        source = AudioSourceKind.ADHKAR,
        title = "Morning adhkar",
        subtitle = "",
        artist = "",
        url = "file:///dhikr.mp3",
    )

    @Test
    fun jumpBackInRowsContinueFromWhereTheListenerIsNow() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_live_position"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciter = port.carBuildSnapshot(fridayAfternoon).reciters
                .first { r -> r.rewayat.count { it.surahIds.size == 114 } >= 2 }
            val (rw, otherRw) = reciter.rewayat.filter { it.surahIds.size == 114 }
            fun startOf(rewayatId: String, startAt: Double?): Long {
                assertTrue(executor.execute(FfiCarPlayRequest.Surah(reciter.id, rewayatId, 18u, startAt)))
                assertEquals(rewayatId, bridge.uiState.value.currentTrack?.rewayahId)
                return bridge.uiState.value.positionMs
            }

            assertEquals("Nothing newer is known", 30_000L, startOf(rw.id, 30.0))
            bridge.dispatch(AudioCommand.SeekTo(900_000L))
            assertEquals("The player holds this surah", 900_000L, startOf(rw.id, 30.0))
            assertEquals("Another rewayah is another recitation", 30_000L, startOf(otherRw.id, 30.0))

            rawEngine.recordListeningHistory(
                heard(reciter.id, rw.id, 18u, 1_000L).copy(positionMs = 600_000uL, durationMs = 1_800_000uL),
                incrementPlays = true,
            )
            assertEquals("The saved place is newer than the row", 600_000L, startOf(rw.id, 30.0))
            assertEquals("A plain surah starts at the beginning", 0L, startOf(rw.id, null))
            store.close()
        }
    }

    @Test
    fun resumePlaysTheRecitationItsCardShows() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_resume_card"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciter = port.carBuildSnapshot(fridayAfternoon).reciters
                .first { it.rewayat.first().surahIds.size == 114 }
            val rw = reciter.rewayat.first().id
            rawEngine.recordListeningHistory(heard(reciter.id, rw, 18u, 1_000L), incrementPlays = true)
            // The newest entry belongs to an upload that has been deleted.
            rawEngine.recordListeningHistory(
                heard("upload", "", 36u, 2_000L).copy(id = "upload-gone", isUserUpload = true, userRecitationId = "gone"),
                incrementPlays = true,
            )

            bridge.dispatch(AudioCommand.LoadQueue(source = AudioSourceKind.ADHKAR, tracks = listOf(dhikr)))
            assertTrue(executor.execute(FfiCarPlayRequest.Resume(null)))
            val resumed = bridge.uiState.value
            assertEquals(AudioSourceKind.MAIN, resumed.activeSource)
            assertEquals(18, resumed.currentTrack?.surah)
            assertEquals(45_000L, resumed.positionMs)

            // Already loaded: carry on with the user's own queue.
            bridge.dispatch(
                AudioCommand.LoadQueue(source = AudioSourceKind.MAIN, tracks = listOf(resumed.currentTrack!!)),
            )
            bridge.dispatch(AudioCommand.SeekTo(70_000L))
            bridge.dispatch(AudioCommand.Pause)
            assertTrue(executor.execute(FfiCarPlayRequest.Resume(null)))
            assertTrue(bridge.uiState.value.isActivelyPlaying)
            assertEquals(1, bridge.uiState.value.queue.size)
            assertEquals(70_000L, bridge.uiState.value.positionMs)

            assertFalse("A deleted upload has nothing to resume", executor.execute(FfiCarPlayRequest.Resume("gone")))
            store.close()
        }
    }

    @Test
    fun uploadsPlayInTheCarAndResumeOnTheirOwn() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_upload_history"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            rawEngine.upsertCustomReciter(
                FfiCustomReciter(id = "custom-1", name = "Grandfather", imageUri = null, createdAtMs = 1L),
            )
            rawEngine.upsertUserUpload(upload("one", createdAtMs = 1L))
            rawEngine.upsertUserUpload(
                upload("two", createdAtMs = 2L).copy(
                    title = "taraweeh",
                    uploadType = FfiUserUploadType.SURAH,
                    customReciterId = "custom-1",
                ),
            )
            rawEngine.upsertUserUpload(upload("three", createdAtMs = 3L).copy(surahNumber = null))

            val rows = store.refresh()!!.lists.first { it.id == "uploads" }.items
            val index = rows.indexOfFirst { it.id == "upload:two" }
            assertTrue(executor.execute(FfiCarPlayRequest.Uploads(startIndex = index.toUInt())))
            val played = bridge.uiState.value
            assertEquals(3, played.queue.size)
            assertEquals(port.surah(36u)?.name, played.currentTrack?.title)
            assertEquals("Grandfather", played.currentTrack?.artist)
            assertEquals("three", played.queue.first { it.id == UserUpload.trackIdFor("three") }.title)
            // @ai-start
            assertEquals(
                port.translate("content:uploads.unknownReciter"),
                played.queue.first { it.id == UserUpload.trackIdFor("three") }.artist,
            )
            // @ai-end

            // The player writes this entry when it starts the track.
            rawEngine.recordListeningHistory(
                FfiListeningHistoryEntry(
                    id = UserUpload.trackIdFor("two"),
                    reciterId = "custom-1",
                    rewayatId = null,
                    surahNumber = 36u,
                    positionMs = 40_000uL,
                    durationMs = 0uL,
                    isUserUpload = true,
                    userRecitationId = "two",
                    titleOverride = played.currentTrack?.title,
                    artistOverride = "Grandfather",
                    playCount = 1u,
                    updatedAtMs = 1L,
                ),
                incrementPlays = true,
            )
            val jumpBackIn = store.refresh()!!.homeSections.flatMap { it.items }.map { it.id }
            assertTrue("recent:upload:two" in jumpBackIn)

            bridge.dispatch(AudioCommand.LoadQueue(source = AudioSourceKind.ADHKAR, tracks = listOf(dhikr)))
            assertTrue(executor.execute(FfiCarPlayRequest.Resume("two")))
            assertEquals(listOf(UserUpload.trackIdFor("two")), bridge.uiState.value.queue.map { it.id })
            assertEquals(40_000L, bridge.uiState.value.positionMs)
            store.close()
        }
    }

    @Test
    fun surpriseMeUsesTheHomeCardsPicks() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_random"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(
                engine = port,
                snapshotStore = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon }),
                playerBridgeProvider = { bridge },
                clockMs = { 1_234_567L },
            )
            assertTrue(executor.execute(FfiCarPlayRequest.Random))
            assertEquals(
                rawEngine.pickRandomRecitations(15u, 1_234_567L)
                    .map { Triple<String?, String?, Int?>(it.reciterId, it.rewayatId, it.surahId.toInt()) },
                bridge.uiState.value.queue.map { Triple(it.reciterId, it.rewayahId, it.surah) },
            )
        }
    }

    @Test
    fun surahRequestsNeverQueueARecordingThatDoesNotExist() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_missing_surah"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val port = UniFfiCarEnginePort(session.nativeEngine.engine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciters = port.carBuildSnapshot(fridayAfternoon).reciters

            // An unknown rewayah falls back to the fullest one, not to a short first one.
            val shortFirst = reciters.first { r ->
                r.rewayat.first().surahIds.size < 114 && r.rewayat.drop(1).any { it.surahIds.size == 114 }
            }
            val held = shortFirst.rewayat.first().surahIds.first()
            assertTrue(executor.execute(FfiCarPlayRequest.Surah(shortFirst.id, "gone-from-catalog", held, null)))
            assertEquals(
                shortFirst.rewayat.first { it.surahIds.size == 114 }.id,
                bridge.uiState.value.currentTrack?.rewayahId,
            )

            val partial = reciters.first { r -> r.rewayat.size == 1 && r.rewayat[0].surahIds.size < 114 }
            val missing = (1..114).map { it.toUShort() }.first { it !in partial.rewayat[0].surahIds }
            assertFalse(executor.execute(FfiCarPlayRequest.Surah(partial.id, partial.rewayat[0].id, missing, null)))
            store.close()
        }
    }

    @Test
    fun phoneControlsSkipTenSecondsAndTheCarKeepsItsOwnButtons() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_button_sets"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { harness ->
            harness.nativeEngine.engine.setLanguage(FfiLanguageCode.EN)
            val port = UniFfiCarEnginePort(harness.nativeEngine.engine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val callback = CarMediaLibraryCallback(
                ownPackage = context.packageName,
                snapshotStore = store,
                carSearch = CarSearch(engine = port, timeProvider = { fridayAfternoon }),
                playbackExecutor = executor,
                playerBridgeProvider = { bridge },
                scope = backgroundScope,
                ioDispatcher = Dispatchers.Unconfined,
                defaultDispatcher = Dispatchers.Unconfined,
                engineEventsProvider = { null },
            )
            val exo = ExoPlayer.Builder(context).build()
            val session = MediaLibrarySession.Builder(context, exo, callback).setId("car-buttons").build()
            fun buttons(): List<String?> {
                runCurrent()
                return session.mediaButtonPreferences.map { it.sessionCommand?.customAction }
            }
            val skip = listOf(CarSessionCommands.ACTION_SEEK_BACK, CarSessionCommands.ACTION_SEEK_FORWARD)
            try {
                callback.attachSession(session)
                assertTrue(buttons().isEmpty())

                bridge.dispatch(
                    AudioCommand.LoadQueue(
                        source = AudioSourceKind.MAIN,
                        tracks = listOf(dhikr.copy(source = AudioSourceKind.MAIN)),
                    ),
                )
                assertEquals(skip, buttons())
                assertEquals("Back 10 seconds", session.mediaButtonPreferences.first().displayName.toString())

                bridge.dispatch(AudioCommand.SeekTo(25_000L))
                callback.executeCustomAction(CarSessionCommands.ACTION_SEEK_BACK)
                assertEquals(15_000L, bridge.uiState.value.positionMs)
                callback.executeCustomAction(CarSessionCommands.ACTION_SEEK_FORWARD)
                assertEquals(25_000L, bridge.uiState.value.positionMs)

                store.setCarConnected(true)
                assertEquals(
                    listOf(
                        CarSessionCommands.ACTION_CYCLE_RATE,
                        CarSessionCommands.ACTION_CYCLE_REPEAT,
                        CarSessionCommands.ACTION_TOGGLE_LOVE,
                    ),
                    buttons(),
                )
                store.setCarConnected(false)
                assertEquals(skip, buttons())

                bridge.dispatch(AudioCommand.LoadQueue(source = AudioSourceKind.ADHKAR, tracks = listOf(dhikr)))
                assertTrue("Adhkar has no 10-second skips", buttons().isEmpty())
            } finally {
                callback.detachSession()
                session.release()
                exo.release()
                store.close()
            }
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun systemPlaylistsPlayInTheRewayahTheSnapshotNames() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_named_rewayah"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val live = UniFfiCarEnginePort(rawEngine)
            var named: String? = null
            val port = object : CarEnginePort by live {
                override fun carBuildSnapshot(time: FfiLocalTimeContext): FfiCarSnapshot {
                    val built = live.carBuildSnapshot(time)
                    return named?.let { built.copy(topRewayatId = it) } ?: built
                }
            }
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciter = live.carBuildSnapshot(fridayAfternoon).reciters
                .first { r -> r.rewayat.count { it.surahIds.size == 114 } >= 2 }
            val (heardRw, namedRw) = reciter.rewayat.filter { it.surahIds.size == 114 }
            rawEngine.recordListeningHistory(heard(reciter.id, heardRw.id, 1u, 1_000L), incrementPlays = true)

            fun rewayatPlayed(): Set<String?> {
                val list = store.refresh()!!.lists.first { it.id.startsWith("system:") }
                return tapEveryRow(store, executor, bridge, list.id)
                    .flatMap { (_, state) -> state.queue.map { it.rewayahId } }
                    .toSet()
            }

            named = namedRw.id
            assertEquals(setOf<String?>(namedRw.id), rewayatPlayed())
            named = "gone-from-catalog"
            assertEquals(setOf<String?>(heardRw.id), rewayatPlayed())
            store.close()
        }
    }

    @Test
    fun resumeKeepsTheLoadedTrackWhenNoHistoryIsLeft() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_resume_no_history"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val port = UniFfiCarEnginePort(session.nativeEngine.engine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val loaded = dhikr.copy(id = "loaded", source = AudioSourceKind.MAIN)
            bridge.dispatch(AudioCommand.LoadQueue(source = AudioSourceKind.MAIN, tracks = listOf(loaded)))
            bridge.dispatch(AudioCommand.SeekTo(30_000L))
            bridge.dispatch(AudioCommand.Pause)

            assertTrue(executor.execute(FfiCarPlayRequest.Resume(null)))
            assertEquals(listOf("loaded"), bridge.uiState.value.queue.map { it.id })
            assertTrue(bridge.uiState.value.isActivelyPlaying)
            assertEquals(30_000L, bridge.uiState.value.positionMs)
            store.close()
        }
    }

    @Test
    fun resumeFindsAnUploadAsFarBackAsTheSnapshotReads() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_resume_old_upload"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciter = port.carBuildSnapshot(fridayAfternoon).reciters
                .first { it.rewayat.first().surahIds.size == 114 }
            rawEngine.upsertUserUpload(upload("old", createdAtMs = 1L))
            rawEngine.recordListeningHistory(
                heard("upload", "", 36u, 1_000L).copy(id = "upload-old", isUserUpload = true, userRecitationId = "old"),
                incrementPlays = true,
            )
            for (surah in 1..60) {
                rawEngine.recordListeningHistory(
                    heard(reciter.id, reciter.rewayat.first().id, surah.toUShort(), 2_000L + surah),
                    incrementPlays = true,
                )
            }

            assertTrue(executor.execute(FfiCarPlayRequest.Resume("old")))
            assertEquals(listOf(UserUpload.trackIdFor("old")), bridge.uiState.value.queue.map { it.id })
            assertEquals(45_000L, bridge.uiState.value.positionMs)

            // An upload without a history row plays from the start.
            rawEngine.upsertUserUpload(upload("unheard", createdAtMs = 2L))
            assertTrue(executor.execute(FfiCarPlayRequest.Resume("unheard")))
            assertEquals(listOf(UserUpload.trackIdFor("unheard")), bridge.uiState.value.queue.map { it.id })
            assertEquals(0L, bridge.uiState.value.positionMs)
            assertFalse(executor.execute(FfiCarPlayRequest.Resume("deleted")))
            store.close()
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun aResumeThatStartsTheAppWaitsForTheSavedQueue() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_cold_resume"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { harness ->
            val port = UniFfiCarEnginePort(harness.nativeEngine.engine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val saved = dhikr.copy(id = "saved", source = AudioSourceKind.MAIN)
            val player = InMemoryPlayerBridge()
            val bridge = object : PlayerBridge by player {
                override suspend fun awaitRestoredSession(): Boolean {
                    delay(1_000L)
                    player.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(saved), autoPlay = false))
                    return true
                }
            }
            val callback = CarMediaLibraryCallback(
                ownPackage = context.packageName,
                snapshotStore = store,
                carSearch = CarSearch(engine = port, timeProvider = { fridayAfternoon }),
                playbackExecutor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge }),
                playerBridgeProvider = { bridge },
                scope = backgroundScope,
                ioDispatcher = StandardTestDispatcher(testScheduler),
                engineEventsProvider = { null },
            )
            val exo = ExoPlayer.Builder(context).build()
            val session = MediaLibrarySession.Builder(context, exo, callback).setId("car-resume").build()
            try {
                callback.onPlaybackResumption(session, testController())
                advanceTimeBy(2_000L)
                runCurrent()
                assertEquals(listOf("saved"), player.uiState.value.queue.map { it.id })
                assertTrue(player.uiState.value.isActivelyPlaying)
            } finally {
                session.release()
                exo.release()
            }
        }
    }

    private fun testController(): MediaSession.ControllerInfo = MediaSession.ControllerInfo.createTestOnlyControllerInfo(
        "test.car",
        0,
        0,
        0,
        0,
        true,
        android.os.Bundle.EMPTY,
    )
    // @ai-end
}
