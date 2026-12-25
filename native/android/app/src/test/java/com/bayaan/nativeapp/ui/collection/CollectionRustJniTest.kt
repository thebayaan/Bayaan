package com.bayaan.nativeapp.ui.collection

import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiUploadRecordingType
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadCategory
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.core.models.VerseNote
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.BayaanDownloadsBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.media.BayaanAudioUrlResolver
import com.bayaan.nativeapp.ui.uploads.UserUpload
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI CRUD & DownloadCoordinator verification suite for Android A7A Collection,
 * running against the real staged parity assets (`BAYAAN_TEST_ASSETS_DIR`) and real Rust
 * `BayaanEngine` (`UserDb` + `DownloadCoordinator`) via [StagedRustTestHarness].
 */
class CollectionRustJniTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private class RecordingWorkScheduler : DownloadWorkScheduler {
        val enqueuedTaskIds = mutableListOf<String>()
        val cancelledTaskIds = mutableListOf<String>()

        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) {
            enqueuedTaskIds += spec.taskId
        }

        override fun cancel(taskId: String) {
            cancelledTaskIds += taskId
        }
    }

    private fun withController(
        name: String,
        block: suspend (
            session: StagedRustSession,
            controller: RustCollectionController,
            executor: BayaanDownloadExecutor,
            scheduler: RecordingWorkScheduler,
        ) -> Unit,
    ) = runBlocking {
        val root = tempFolder.newFolder(name)
        val cachesDir = File(root, "cache").apply { mkdirs() }
        StagedRustTestHarness.openHydratedSession(
            tempRoot = root,
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val scheduler = RecordingWorkScheduler()
            val executor = BayaanDownloadExecutor(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                cachesDir = cachesDir,
                scheduler = scheduler,
                okHttpClient = OkHttpClient(),
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val bridge = BayaanDownloadsBridge(
                downloadExecutor = executor,
                nativeEngine = session.nativeEngine,
            )
            var now = 1_700_000_000_000L
            val controller = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                downloadExecutor = executor,
                downloadsController = bridge,
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
                clockMs = { now += 1_000L; now },
            )
            try {
                controller.refreshAll()
                block(session, controller, executor, scheduler)
            } finally {
                controller.close()
                bridge.close()
                executor.close()
            }
        }
    }

    @Test
    fun flatBookmarksCrudAndNonHafsAttributionAndZeroFolders() = withController("flat_bookmarks") { _, controller, _, _ ->
        val insertedFirst = controller.addFlatBookmark(
            surahNumber = 1,
            ayahNumber = 1,
            pageNumber = 1,
            rewayahId = FfiRewayahId.HAFS,
        )
        assertTrue("First flat bookmark insert should succeed", insertedFirst)

        // Flat bookmarks are deduplicated by anchor (zero folders).
        val insertedDup = controller.addFlatBookmark(
            surahNumber = 1,
            ayahNumber = 1,
            pageNumber = 1,
            rewayahId = FfiRewayahId.HAFS,
        )
        assertFalse("Duplicate anchor should be idempotent", insertedDup)

        val insertedWarsh = controller.addFlatBookmark(
            surahNumber = 2,
            ayahNumber = 255,
            pageNumber = 42,
            rewayahId = FfiRewayahId.WARSH,
        )
        assertTrue(insertedWarsh)
        assertTrue(controller.isFlatBookmarked("1:1"))
        assertTrue(controller.isFlatBookmarked("2:255"))

        val state = controller.uiState.value
        assertEquals(2u, state.counts.bookmarks)
        assertEquals(2, state.bookmarks.size)

        val warshBm = state.bookmarks.first { it.verseKey == "2:255" }
        assertEquals(FfiRewayahId.WARSH, warshBm.rewayahId)
        assertTrue(warshBm.rewayahShortLabel.isNotBlank())
        assertTrue(warshBm.arabicPreview.isNotBlank())
        assertEquals(42, warshBm.pageNumber)

        val removed = controller.removeFlatBookmark("1:1")
        assertTrue(removed)
        assertFalse(controller.isFlatBookmarked("1:1"))
        assertEquals(1u, controller.uiState.value.counts.bookmarks)
        assertEquals(1, controller.uiState.value.bookmarks.size)
    }

    @Test
    fun fiveColorHighlightsCrudAndFilterPalette() = withController("five_color_highlights") { _, controller, _, _ ->
        val palette = controller.uiState.value.highlightPalette
        assertEquals("Rust palette must provide exactly 5 highlight colors", 5, palette.size)
        assertEquals(
            setOf(
                FfiHighlightColor.YELLOW,
                FfiHighlightColor.GREEN,
                FfiHighlightColor.BLUE,
                FfiHighlightColor.ORANGE,
                FfiHighlightColor.PURPLE,
            ),
            palette.map { it.color }.toSet(),
        )

        controller.upsertHighlight(1, 1, FfiHighlightColor.YELLOW, pageNumber = 1)
        controller.upsertHighlight(1, 2, FfiHighlightColor.GREEN, pageNumber = 1)
        controller.upsertHighlight(2, 255, FfiHighlightColor.BLUE, pageNumber = 42)
        controller.upsertHighlight(18, 10, FfiHighlightColor.ORANGE, pageNumber = 294)
        controller.upsertHighlight(112, 1, FfiHighlightColor.PURPLE, pageNumber = 604)

        val afterInsert = controller.uiState.value
        assertEquals(5, afterInsert.highlights.size)
        assertEquals(1, afterInsert.highlights.count { it.color == FfiHighlightColor.BLUE })
        assertTrue(afterInsert.highlights.all { it.arabicPreview.isNotBlank() })

        // Re-highlighting the same anchor updates its color in Rust UserDb.
        controller.upsertHighlight(1, 1, FfiHighlightColor.PURPLE, pageNumber = 1)
        val afterRecolor = controller.uiState.value
        assertEquals(5, afterRecolor.highlights.size)
        assertEquals(FfiHighlightColor.PURPLE, afterRecolor.highlights.first { it.verseKey == "1:1" }.color)
        assertEquals(2, afterRecolor.highlights.count { it.color == FfiHighlightColor.PURPLE })

        val removed = controller.removeHighlight("2:255")
        assertTrue(removed)
        assertEquals(4, controller.uiState.value.highlights.size)
        assertTrue(controller.uiState.value.highlights.none { it.verseKey == "2:255" })
    }

    @Test
    fun multiVerseNotesCrudAndRangePreservation() = withController("multi_verse_notes") { _, controller, _, _ ->
        val singleId = controller.addMultiVerseNote(
            surahNumber = 1,
            startAyah = 1,
            endAyah = 1,
            content = "Opening mercy reflection",
        )
        assertNotNull(singleId)

        val rangeId = controller.addMultiVerseNote(
            surahNumber = 2,
            startAyah = 255,
            endAyah = 257,
            content = "Ayat al-Kursi and no compulsion in religion",
        )
        assertNotNull(rangeId)

        val blankRejected = controller.addMultiVerseNote(1, 2, 2, "   ")
        assertNull("Blank note must be rejected", blankRejected)

        val state = controller.uiState.value
        assertEquals(2u, state.counts.notes)
        val rangeNote = state.notes.first { it.id == rangeId }
        assertTrue(rangeNote.isMultiVerse)
        assertEquals(listOf("2:255", "2:256", "2:257"), rangeNote.verseKeys)
        assertTrue(rangeNote.arabicPreview.isNotBlank())

        val updated = controller.updateNote(rangeId!!, "Updated multi-verse tadabbur note")
        assertTrue(updated)
        assertEquals(
            "Updated multi-verse tadabbur note",
            controller.uiState.value.notes.first { it.id == rangeId }.content,
        )

        val deleted = controller.deleteNote(singleId!!)
        assertTrue(deleted)
        assertEquals(1u, controller.uiState.value.counts.notes)
        assertEquals(1, controller.uiState.value.notes.size)
    }

    @Test
    fun favoriteRecitersCrudBatchAndRustRanking() = withController("favorite_reciters") { _, controller, _, _ ->
        val catalog = controller.uiState.value.catalogReciters
        assertTrue("Catalog must contain at least 3 reciters", catalog.size >= 3)
        val r1 = catalog[0]
        val r2 = catalog[1]
        val r3 = catalog[2]

        val added = controller.toggleFavoriteReciter(r1.id)
        assertTrue(added)
        assertEquals(1u, controller.uiState.value.counts.favoriteReciters)
        assertTrue(r1.id in controller.uiState.value.favoriteReciterIds)

        // Batch replace atomically persists exact selection in Rust UserDb.
        controller.setFavoriteRecitersBatch(listOf(r2.id, r3.id))
        val afterBatch = controller.uiState.value
        assertEquals(2u, afterBatch.counts.favoriteReciters)
        assertEquals(setOf(r2.id, r3.id), afterBatch.favoriteReciterIds)

        // Rust reciter search ranks matching candidates.
        val queryToken = r2.name.split(" ").first { it.length >= 3 }
        val ranked = controller.rankReciters(queryToken, listOf(r2, r3))
        assertTrue("Rust rankReciters should match ${r2.name}", ranked.any { it.id == r2.id })

        val removed = controller.removeFavoriteReciter(r2.id)
        assertTrue(removed)
        assertEquals(setOf(r3.id), controller.uiState.value.favoriteReciterIds)
        assertEquals(1u, controller.uiState.value.counts.favoriteReciters)
    }

    // @ai-start
    @Test
    fun aFavouriteIsFoundThoughAnotherReciterMatchesBetter() = withController("rank_within") { session, controller, _, _ ->
        val engine = session.nativeEngine.engine
        val catalog = controller.uiState.value.catalogReciters
        // Another reciter has the whole query in the name, the favourite only a part of it.
        val (query, favourite) = catalog.asSequence().filter { ' ' in it.name.trim() }.firstNotNullOf { other ->
            val inCatalog = engine.rankReciters(other.name, null, null).map { it.reciterId }.toSet()
            engine.rankRecitersWithin(other.name, catalog.map { it.id }.filterNot { it in inCatalog }).firstOrNull()
                ?.let { id -> other.name to catalog.first { it.id == id } }
        }
        assertEquals(listOf(favourite.id), controller.rankReciters(query, listOf(favourite)).map { it.id })
    }
    // @ai-end

    @Test
    fun lovedSurahsUploadIsolationAndClearAll() = withController("loved_surahs") { session, controller, _, _ ->
        val reciter = controller.uiState.value.catalogReciters.first()
        val rewayatId = reciter.rewayat.first().id

        // Seed a local upload row in Rust UserDb so upload isolation is verified live.
        val uploadId = "upload-iso-001"
        session.nativeEngine.engine.upsertUserUpload(
            FfiUserUpload(
                id = uploadId,
                localPath = "sample_upload.mp3",
                originalFilename = "sample_upload.mp3",
                title = "Personal Fajr Recitation",
                reciterId = reciter.id,
                customReciterId = null,
                surahNumber = 1u,
                startVerse = 1u,
                endVerse = 7u,
                durationMs = 45_000uL,
                uploadType = FfiUserUploadType.SURAH,
                category = FfiUserUploadCategory.OTHER,
                rewayah = "Hafs",
                style = "murattal",
                recordingType = FfiUploadRecordingType.STUDIO,
                isPersonal = true,
                createdAtMs = 1_700_000_000_000L,
                updatedAtMs = 1_700_000_000_000L,
            ),
        )

        val lovedCatalog = controller.toggleLovedRecitation(
            surahNumber = 1,
            reciterId = reciter.id,
            rewayatId = rewayatId,
            userRecitationId = null,
        )
        val lovedUpload = controller.toggleLovedRecitation(
            surahNumber = 1,
            reciterId = reciter.id,
            rewayatId = null,
            userRecitationId = uploadId,
        )
        assertTrue(lovedCatalog)
        assertTrue(lovedUpload)
        assertEquals(2u, controller.uiState.value.counts.lovedSurahs)
        assertTrue(controller.isLovedRecitation(1, reciter.id, rewayatId, null))
        assertTrue(controller.isLovedRecitation(1, reciter.id, null, uploadId))

        // Unloving catalog surah MUST NOT unlove the isolated upload row.
        val catalogStillLoved = controller.toggleLovedRecitation(1, reciter.id, rewayatId, null)
        assertFalse(catalogStillLoved)
        assertFalse(controller.isLovedRecitation(1, reciter.id, rewayatId, null))
        assertTrue(controller.isLovedRecitation(1, reciter.id, null, uploadId))
        assertEquals(1u, controller.uiState.value.counts.lovedSurahs)

        val remainingTrack = controller.uiState.value.lovedTracks.single()
        assertTrue(remainingTrack.isUpload)
        // @ai-start
        // An upload filed as a surah is named after it, as in RN, whatever title it still holds.
        assertEquals("Al-Fatihah", remainingTrack.uploadTitle)
        // @ai-end

        val cleared = controller.clearAllLovedSurahs()
        assertEquals(1, cleared)
        assertEquals(0u, controller.uiState.value.counts.lovedSurahs)
    }

    @Test
    fun playlistsCrudAddDedupReorderAndDelete() = withController("playlists_crud") { _, controller, _, _ ->
        val reciter = controller.uiState.value.catalogReciters.first()
        val rewayatId = reciter.rewayat.first().id

        // Blank name rejected by Rust validatePlaylistName.
        assertNull(controller.createPlaylist("   "))

        val firstColor = controller.pickNextPlaylistColor()
        assertTrue(firstColor in CANONICAL_PLAYLIST_COLORS)

        val created = controller.createPlaylist("Morning Adhkar & Surahs", firstColor)
        assertNotNull(created)
        val playlistId = created!!.id
        assertEquals("Morning Adhkar & Surahs", created.name)
        assertEquals(1u, controller.uiState.value.counts.playlists)

        val renamed = controller.updatePlaylist(playlistId, "Fajr Favorites", "#10B981")
        assertTrue(renamed)
        val updatedPlaylist = controller.uiState.value.playlists.single { it.id == playlistId }
        assertEquals("Fajr Favorites", updatedPlaylist.name)
        assertEquals("#10B981", updatedPlaylist.colorHex)

        // Add 3 tracks + confirm Rust deduplication.
        assertTrue(controller.addTrackToPlaylist(playlistId, 1, reciter.id, rewayatId))
        assertFalse("Duplicate track should be deduplicated by Rust", controller.addTrackToPlaylist(playlistId, 1, reciter.id, rewayatId))
        assertTrue(controller.addTrackToPlaylist(playlistId, 18, reciter.id, rewayatId))
        assertTrue(controller.addTrackToPlaylist(playlistId, 36, reciter.id, rewayatId))

        // Rust UserDb queries playlist_items newest-first (ORDER BY order_index DESC, added_at_ms DESC)
        // matching origin/develop DatabaseService.ts.
        val initialTracks = controller.loadPlaylistTracks(playlistId)
        assertEquals(listOf(36, 18, 1), initialTracks.map { it.surahNumber })

        // Drag-to-reorder persisted in Rust: move Surah 1 to front -> [1, 36, 18]
        val reorderedIds = listOf(initialTracks[2].id, initialTracks[0].id, initialTracks[1].id)
        controller.reorderPlaylistTracks(playlistId, reorderedIds)

        val afterReorder = controller.loadPlaylistTracks(playlistId)
        assertEquals(listOf(1, 36, 18), afterReorder.map { it.surahNumber })
        assertEquals(listOf(2, 1, 0), afterReorder.map { it.orderIndex })

        // Remove middle track (Surah 36) -> [1, 18]
        assertTrue(controller.removePlaylistTrack(afterReorder[1].id))
        assertEquals(listOf(1, 18), controller.loadPlaylistTracks(playlistId).map { it.surahNumber })

        // Delete playlist
        assertTrue(controller.deletePlaylist(playlistId))
        assertEquals(0u, controller.uiState.value.counts.playlists)
        assertTrue(controller.uiState.value.playlists.isEmpty())
    }

    @Test
    fun downloadsGroupingOfflineQueuesPauseResumeCancelAndFileDeletion() =
        withController("downloads_grouping") { session, controller, _, scheduler ->
            val reciters = controller.uiState.value.catalogReciters
                .filter { r -> r.rewayat.any { it.surahList.size >= 3 && it.serverUrl.isNotBlank() } }
            assertTrue("Expected at least 2 catalog reciters with surahs", reciters.size >= 2)
            val reciterA = reciters[0]
            val rewayatA = reciterA.rewayat.first { it.surahList.size >= 3 && it.serverUrl.isNotBlank() }
            val reciterB = reciters[1]
            val rewayatB = reciterB.rewayat.first { it.surahList.size >= 2 && it.serverUrl.isNotBlank() }

            val surahA1 = rewayatA.surahList[0].toInt()
            val surahA2 = rewayatA.surahList[2].toInt()
            val surahB1 = rewayatB.surahList[0].toInt()
            val surahB2 = rewayatB.surahList[1].toInt()

            fun writeStubAudio(relativePath: String, byteCount: Int): File {
                val file = File(session.documentsDir, relativePath)
                file.parentFile?.mkdirs()
                file.writeBytes(ByteArray(byteCount) { 0x55 })
                return file
            }

            val relA2 = "downloads/${reciterA.id}_${rewayatA.id}_${surahA2.toString().padStart(3, '0')}.mp3"
            val relA1 = "downloads/${reciterA.id}_${rewayatA.id}_${surahA1.toString().padStart(3, '0')}.mp3"
            val relB1 = "downloads/${reciterB.id}_${rewayatB.id}_${surahB1.toString().padStart(3, '0')}.mp3"
            val fileA2 = writeStubAudio(relA2, 4096)
            val fileA1 = writeStubAudio(relA1, 2048)
            val fileB1 = writeStubAudio(relB1, 1024)

            val engine = session.nativeEngine.engine
            engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciterA.id, rewayatA.id, surahA2.toUShort(), relA2, 4096uL, 1_700_000_001_000L),
            )
            engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciterA.id, rewayatA.id, surahA1.toUShort(), relA1, 2048uL, 1_700_000_002_000L),
            )
            engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciterB.id, rewayatB.id, surahB1.toUShort(), relB1, 1024uL, 1_700_000_003_000L),
            )

            val state = controller.refreshAll()
            assertEquals(3u, state.counts.downloads)
            assertEquals(3, state.downloadedSurahs.size)

            // Rust groupDownloadsForView: 2+ downloads -> ReciterGroup; 1 download -> SingleTrack.
            val groups = state.groupedDownloads.filterIsInstance<ResolvedDownloadsRow.ReciterGroup>()
            val singles = state.groupedDownloads.filterIsInstance<ResolvedDownloadsRow.SingleTrack>()
            assertEquals(1, groups.size)
            assertEquals(reciterA.id, groups.single().reciterId)
            assertEquals(2, groups.single().downloadCount)
            assertEquals(6144L, groups.single().totalSizeBytes)
            assertEquals(1, singles.size)
            assertEquals(reciterB.id, singles.single().track.reciterId)
            assertEquals(surahB1, singles.single().track.surahNumber)

            // Sorted reciter downloads ascending by surah number.
            val sortedA = controller.loadDownloadsForReciter(reciterA.id)
            assertEquals(listOf(surahA1, surahA2).sorted(), sortedA.map { it.surahNumber })

            // Rust offline queue builders (Play All, Rotated from Track, Shuffle).
            val allQueue = controller.buildDownloadsPlayAllTracks()
            assertEquals(3, allQueue.size)
            val rotatedA = controller.buildReciterDownloadsTracksFrom(reciterA.id, surahA2, rewayatA.id)
            assertEquals(2, rotatedA.size)
            assertEquals(surahA2, rotatedA.first().surah)
            val shuffledAll = controller.buildDownloadsShuffleTracks(reciterId = null)
            assertEquals(3, shuffledAll.size)

            // Active download lifecycle via BayaanDownloadExecutor + BayaanDownloadsBridge + Rust DownloadCoordinator.
            val enqueued = controller.enqueueSurahDownload(
                reciterId = reciterB.id,
                rewayatId = rewayatB.id,
                surahNumber = surahB2,
                title = "Surah $surahB2",
                subtitle = reciterB.name,
            )
            assertEquals(1, enqueued.size)
            val taskId = enqueued.single().taskId
            assertTrue(taskId in scheduler.enqueuedTaskIds)
            assertEquals(DownloadState.PENDING, controller.uiState.value.activeDownloads.single { it.taskId == taskId }.state)

            controller.pauseDownload(taskId)
            assertEquals(DownloadState.PAUSED, controller.uiState.value.activeDownloads.single { it.taskId == taskId }.state)
            assertTrue(taskId in scheduler.cancelledTaskIds)

            controller.resumeDownload(taskId)
            assertEquals(DownloadState.PENDING, controller.uiState.value.activeDownloads.single { it.taskId == taskId }.state)

            controller.cancelDownload(taskId)
            assertTrue(controller.uiState.value.activeDownloads.none { it.taskId == taskId })

            // Single-surah and per-reciter file + DB deletion.
            val singleReport = controller.deleteDownloadedSurah(reciterB.id, rewayatB.id, surahB1)
            assertEquals(1u, singleReport.deletedFiles)
            assertFalse("Deleted surah file must be removed from disk", fileB1.exists())
            assertEquals(2u, controller.uiState.value.counts.downloads)

            val reciterReport = controller.deleteReciterDownloads(reciterA.id)
            assertEquals(2u, reciterReport.deletedFiles)
            assertFalse(fileA1.exists())
            assertFalse(fileA2.exists())
            assertEquals(0u, controller.uiState.value.counts.downloads)
            assertTrue(controller.uiState.value.groupedDownloads.isEmpty())
        }

    @Test
    fun collectionDestinationDeepLinkMapping() {
        assertEquals(CollectionDestination.Playlists, CollectionDestination.fromDeepLinkSection("playlists"))
        assertEquals(CollectionDestination.FavoriteReciters, CollectionDestination.fromDeepLinkSection("favorite-reciters"))
        assertEquals(CollectionDestination.Downloads, CollectionDestination.fromDeepLinkSection("downloads"))
        assertEquals(CollectionDestination.Loved, CollectionDestination.fromDeepLinkSection("loved"))
        assertEquals(CollectionDestination.Bookmarks, CollectionDestination.fromDeepLinkSection("bookmarks"))
        assertEquals(CollectionDestination.Highlights, CollectionDestination.fromDeepLinkSection("highlights"))
        assertEquals(CollectionDestination.Notes, CollectionDestination.fromDeepLinkSection("notes"))
        assertEquals(CollectionDestination.Hub, CollectionDestination.fromDeepLinkSection("unknown"))
        assertEquals(CollectionDestination.Hub, CollectionDestination.fromDeepLinkSection(null))
    }

    @Test
    fun uploadAudioTrackIdsMatchCanonicalFormatAndStopPlayback() =
        withController("upload_track_id_parity") { session, controller, _, _ ->
            val engine = session.nativeEngine.engine
            val uploadId = "upload-cross-screen-01"
            val audioFile = File(File(session.documentsDir, "user-recitations"), "$uploadId.mp3").apply {
                parentFile?.mkdirs()
                writeBytes(ByteArray(256) { 0x42 })
            }
            engine.upsertUserUpload(
                FfiUserUpload(
                    id = uploadId,
                    localPath = audioFile.name,
                    originalFilename = "fajr.mp3",
                    title = "Cross Screen Upload",
                    reciterId = null,
                    customReciterId = null,
                    surahNumber = 1u,
                    startVerse = null,
                    endVerse = null,
                    durationMs = 15_000uL,
                    uploadType = null,
                    category = null,
                    rewayah = "Hafs A'n Assem",
                    style = null,
                    recordingType = null,
                    isPersonal = true,
                    createdAtMs = 1_700_000_000_000L,
                    updatedAtMs = 1_700_000_000_000L,
                ),
            )
            controller.toggleLovedRecitation(1, null, null, uploadId)
            val lovedTrack = controller.uiState.value.lovedTracks.single { it.userRecitationId == uploadId }
            val lovedAudio = controller.buildAudioTrackForLoved(lovedTrack)
            assertNotNull(lovedAudio)
            assertEquals(UserUpload.trackIdFor(uploadId), lovedAudio!!.id)

            val playlist = controller.createPlaylist("Uploads Playlist", "#6366F1")!!
            controller.addTrackToPlaylist(playlist.id, 1, "upload", null, uploadId)
            val plTrack = controller.loadPlaylistTracks(playlist.id).single { it.userRecitationId == uploadId }
            val plAudio = controller.buildAudioTrackForPlaylistItem(plTrack)
            assertNotNull(plAudio)
            assertEquals(UserUpload.trackIdFor(uploadId), plAudio!!.id)
        }

    @Test
    fun formatSizeWarshSanitizationArabicRewayahAndSavedRewayahSwitch() =
        withController("r2_remediation_checks") { session, controller, _, _ ->
            val engine = session.nativeEngine.engine
            // 1. A bookmark's text ends with the verse's number in its own rewayah
            controller.addFlatBookmark(2, 255, pageNumber = 42, rewayahId = FfiRewayahId.WARSH)
            val warshBm = controller.uiState.value.bookmarks.single { it.rewayahId == FfiRewayahId.WARSH }
            // Hafs 2:255 is two verses in Warsh.
            assertEquals(2, warshBm.arabicPreview.count { it == '\u06DD' })
            controller.addFlatBookmark(2, 10, pageNumber = 3, rewayahId = FfiRewayahId.HAFS)
            val hafsBm = controller.uiState.value.bookmarks.single { it.rewayahId == FfiRewayahId.HAFS }
            assertTrue(hafsBm.arabicPreview, hafsBm.arabicPreview.endsWith(" \u06DD\u0661\u0660"))

            // 2. applySavedRewayah updates persisted Rust app settings
            assertEquals(FfiRewayahId.HAFS, engine.getAppSettings().rewayah)
            // @ai-start
            assertEquals(SavedRewayahResult.CHANGED, controller.applySavedRewayah(FfiRewayahId.WARSH))
            assertEquals(SavedRewayahResult.UNCHANGED, controller.applySavedRewayah(FfiRewayahId.WARSH))
            // @ai-end
            assertEquals(FfiRewayahId.WARSH, engine.getAppSettings().rewayah)

            // 3. Storage formatting never leaks literal "{{value}}" & Arabic localizes rewayah display name
            val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.any { r -> r.surahList.size >= 2 } }
            val rw = reciter.rewayat.first { it.surahList.size >= 2 }
            val s1 = rw.surahList[0].toInt()
            val s2 = rw.surahList[1].toInt()
            val rel1 = "downloads/${reciter.id}_${rw.id}_${s1.toString().padStart(3, '0')}.mp3"
            val rel2 = "downloads/${reciter.id}_${rw.id}_${s2.toString().padStart(3, '0')}.mp3"
            File(session.documentsDir, rel1).apply { parentFile?.mkdirs(); writeBytes(ByteArray(3_200_000) { 1 }) }
            File(session.documentsDir, rel2).apply { parentFile?.mkdirs(); writeBytes(ByteArray(2_400_000) { 2 }) }
            engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciter.id, rw.id, s1.toUShort(), rel1, 3_200_000uL, 1_700_000_005_000L),
            )
            engine.upsertDownloadedSurah(
                FfiDownloadedSurah(reciter.id, rw.id, s2.toUShort(), rel2, 2_400_000uL, 1_700_000_006_000L),
            )
            controller.setArabicLocale(true)
            val arState = controller.refreshAll()
            val dl = arState.downloadedSurahs.first()
            assertFalse("Formatted size must never contain {{value}}", dl.formattedSize.contains("{{"))
            assertTrue("Formatted size must be non-empty", dl.formattedSize.isNotBlank())
            if (rw.displayName.contains("Hafs", ignoreCase = true)) {
                assertTrue(
                    "Arabic mode must localize Hafs rewayah name (got ${dl.rewayahDisplayName})",
                    dl.rewayahDisplayName?.any { it in '\u0600'..'\u06FF' } == true,
                )
            }

            // 4. `refreshDownloadsOnly` in Arabic mode MUST preserve `reciterLookupName` on grouped rows
            // so bundled local `reciter-images/` headshots do not disappear after progress ticks (R2-MINOR-1).
            controller.refreshDownloadsOnly()
            val reciterGroup = controller.uiState.value.groupedDownloads
                .filterIsInstance<ResolvedDownloadsRow.ReciterGroup>()
                .single { it.reciterId == reciter.id }
            assertEquals(
                "refreshDownloadsOnly must preserve ASCII reciterLookupName for offline portrait resolution",
                reciter.name,
                reciterGroup.reciterLookupName,
            )
        }

    // @ai-start
    private fun RustCollectionController.bookmark(key: String) =
        uiState.value.bookmarks.single { it.verseKey == key }

    private val SavedVerse.display: List<Int>
        get() = listOf(displaySurah, displayAyah, displayEndSurah, displayEndAyah)

    @Test
    fun savedVersesOfAnotherRewayahKeepItsNumbersAndText() = withController("saved_units") { _, controller, _, _ ->
        controller.addFlatBookmark(2, 6, rewayahId = FfiRewayahId.WARSH)
        controller.addFlatBookmark(1, 7, rewayahId = FfiRewayahId.WARSH, anchorOverride = "1:7:1")
        controller.addFlatBookmark(1, 7, rewayahId = FfiRewayahId.WARSH, anchorOverride = "1:7:5")
        controller.addFlatBookmark(1, 7, rewayahId = FfiRewayahId.WARSH)
        controller.addFlatBookmark(1, 1, rewayahId = FfiRewayahId.WARSH)
        controller.addFlatBookmark(2, 7, rewayahId = FfiRewayahId.HAFS)
        controller.upsertHighlight(2, 6, FfiHighlightColor.GREEN, rewayahId = FfiRewayahId.WARSH)

        val merged = controller.bookmark("2:6")
        assertEquals(listOf(2, 5, 2, 5), merged.display)
        assertEquals("The stored anchor must stay for opening and deleting", 6, merged.ayahNumber)
        assertTrue(merged.arabicPreview.isNotBlank())
        assertTrue(merged.arabicPreview, merged.arabicPreview.trimEnd().endsWith("\u06DD\u0665"))

        val first = controller.bookmark("1:7:1")
        val second = controller.bookmark("1:7:5")
        assertEquals(listOf(1, 6, 1, 6), first.display)
        assertEquals(listOf(1, 7, 1, 7), second.display)
        assertTrue(first.arabicPreview.isNotBlank() && second.arabicPreview.isNotBlank())
        assertFalse(first.arabicPreview == second.arabicPreview)

        val whole = controller.bookmark("1:7")
        assertEquals(listOf(1, 6, 1, 7), whole.display)
        assertEquals("${first.arabicPreview} ${second.arabicPreview}", whole.arabicPreview)

        val basmala = controller.bookmark("1:1")
        assertTrue(basmala.isHafsReference)
        assertEquals(0, basmala.displayAyah)
        assertTrue(basmala.arabicPreview.isNotBlank())

        val hafs = controller.bookmark("2:7")
        assertEquals(listOf(0, 0, 0, 0), hafs.display)
        assertFalse(hafs.isHafsReference)

        assertEquals(listOf(2, 5, 2, 5), controller.uiState.value.highlights.single().display)
    }

    @Test
    fun anchorsNameTheVersesOfTheRewayahThatHoldThem() = withController("saved_anchors") { session, controller, _, _ ->
        // Warsh: Hafs 1:7 is split in two, 2:1 and 2:2 are one verse, and 1:1 has no number.
        val expected = mapOf(
            "1:7:4" to listOf(1, 6, 1, 6),
            "1:7:8" to listOf(1, 7, 1, 7),
            "2:2" to listOf(2, 1, 2, 1),
            "2:255:8" to listOf(2, 254, 2, 254),
        )
        expected.keys.forEach { key ->
            val (surah, ayah) = key.split(':').map(String::toInt)
            val rewayah = if (key == "2:255:8") FfiRewayahId.BAZZI else FfiRewayahId.WARSH
            controller.addFlatBookmark(surah, ayah, rewayahId = rewayah, anchorOverride = key)
        }
        expected.forEach { (key, display) -> assertEquals(key, display, controller.bookmark(key).display) }
        val bazziText = session.nativeEngine.engine
            .getVerseUnitTexts(FfiRewayahId.BAZZI, listOf("2:254"))
            .single()
        val bazziPreview = controller.bookmark("2:255:8").arabicPreview
        assertTrue(bazziPreview.isNotBlank() && bazziText.startsWith(bazziPreview))

        // Four Hafs verses, the first two of which are one Warsh verse.
        controller.addMultiVerseNote(2, 1, 4, "range", rewayahId = FfiRewayahId.WARSH)
        controller.upsertHighlight(1, 1, FfiHighlightColor.GREEN, rewayahId = FfiRewayahId.WARSH)
        assertEquals(listOf(2, 1, 2, 3), controller.uiState.value.notes.single().display)
        assertTrue(controller.uiState.value.highlights.single().isHafsReference)
    }

    @Test
    fun noteIsSavedInTheActiveRewayah() = withController("note_active_rewayah") { session, controller, _, _ ->
        val hafsId = controller.addNoteInActiveRewayah(2, 285, 285, "hafs")
        val hafs = controller.uiState.value.notes.single { it.id == hafsId }
        assertEquals(FfiRewayahId.HAFS, hafs.rewayahId)
        assertEquals("2:285", hafs.verseKey)

        session.nativeEngine.engine.updateAppSettings(appSettingsPatch(rewayah = FfiRewayahId.WARSH))
        controller.refreshAll()
        assertEquals(FfiRewayahId.WARSH, controller.uiState.value.activeRewayah)
        assertEquals(285, controller.verseUnits(2).maxOf { it.ayah.toInt() })

        val warshId = controller.addNoteInActiveRewayah(2, 285, 285, "x")
        val warsh = controller.uiState.value.notes.single { it.id == warshId }
        assertEquals(FfiRewayahId.WARSH, warsh.rewayahId)
        assertEquals(2 to 286, warsh.surahNumber to warsh.ayahNumber)
        assertTrue(warsh.verseKey, warsh.verseKey == "2:286" || warsh.verseKey.startsWith("2:286:"))
        assertEquals(listOf(2, 285, 2, 285), warsh.display)

        val rangeId = controller.addNoteInActiveRewayah(2, 5, 7, "range")
        val range = controller.uiState.value.notes.single { it.id == rangeId }
        assertEquals(3, range.verseKeys.size)
        assertEquals(listOf(2, 5, 2, 7), range.display)

        assertNull(controller.addNoteInActiveRewayah(2, 286, 286, "not a Warsh verse"))
    }

    @Test
    fun rangeNoteMadeInTheMushafListsEveryVerse() = withController("tagged_note") { session, controller, _, _ ->
        session.nativeEngine.engine.upsertNote(
            VerseNote(
                id = "tagged",
                verseKey = FfiVerseKey(2u, 255u),
                body = "range",
                tags = listOf("verse_keys:2:255,2:256"),
                createdAtMs = 1L,
                updatedAtMs = 1L,
            ),
        )
        val note = controller.refreshAll().notes.single()
        assertEquals(listOf("2:255", "2:256"), note.verseKeys)
        assertTrue(note.isMultiVerse)
    }

    @Test
    fun noteOnManyVersesShowsAllOfTheirText() = withController("long_note") { _, controller, _, _ ->
        controller.addMultiVerseNote(2, 1, 5, "x")
        controller.addFlatBookmark(2, 5)
        val last = controller.bookmark("2:5").arabicPreview
        assertTrue(last.isNotBlank())
        assertTrue(controller.uiState.value.notes.single().arabicPreview.endsWith(last))
    }

    @Test
    fun failedRewayahSwitchIsReported() = withController("failed_switch") { session, _, _, _ ->
        val broken = RustCollectionController(
            engineProvider = { error("engine closed") },
            documentsDir = session.documentsDir,
            ioDispatcher = Dispatchers.Unconfined,
        )
        assertEquals(SavedRewayahResult.FAILED, broken.applySavedRewayah(FfiRewayahId.WARSH))
        broken.close()
    }
    // @ai-end

    // @ai-start
    private fun upload(id: String, surah: Int?) = FfiUserUpload(
        id = id,
        localPath = "$id.mp3",
        originalFilename = "$id.mp3",
        title = "Mine",
        reciterId = null,
        customReciterId = null,
        surahNumber = surah?.toUShort(),
        startVerse = null,
        endVerse = null,
        durationMs = 1_000uL,
        uploadType = null,
        category = null,
        rewayah = null,
        style = null,
        recordingType = null,
        isPersonal = true,
        createdAtMs = 1L,
        updatedAtMs = 1L,
    )

    private fun StagedRustSession.audioFile(relativePath: String): File =
        File(documentsDir, relativePath).apply {
            parentFile?.mkdirs()
            writeBytes(ByteArray(64) { 0x55 })
        }

    private fun StagedRustSession.record(reciterId: String, rewayatId: String, surah: Int, localPath: String) {
        nativeEngine.engine.upsertDownloadedSurah(
            FfiDownloadedSurah(reciterId, rewayatId, surah.toUShort(), localPath, 64uL, 1L),
        )
    }

    /** A reciter with two rewayat that both have [surah]. */
    private fun twoRewayat(controller: RustCollectionController, surah: Int = 1) =
        controller.uiState.value.catalogReciters.first { reciter ->
            reciter.rewayat.size >= 2 && reciter.rewayat.take(2).all { surah.toUShort() in it.surahList }
        }

    @Test
    fun queueStartsAtTheChosenRowAmongThePlayableOnes() {
        assertEquals(PlayableQueue(listOf("B", "C", "D"), 0), queueFromIndex(listOf(null, "B", "C", "D"), 1))
        assertEquals(PlayableQueue(listOf("A", "C"), 1), queueFromIndex(listOf("A", null, "C"), 2))
        assertEquals(PlayableQueue(listOf("A", "C"), 1), queueFromIndex(listOf("A", null, "C"), 1))
        assertEquals(PlayableQueue(listOf("A"), 0), queueFromIndex(listOf("A", null), 1))
        assertEquals(PlayableQueue(emptyList<String>(), 0), queueFromIndex(listOf<String?>(null, null), 1))
    }

    @Test
    fun addSurahOffersOnlyTheSurahsTheReciterRecorded() = withController("recorded_surahs") { _, controller, _, _ ->
        val state = controller.uiState.value
        val partial = state.catalogReciters.first { reciter ->
            reciter.rewayat.all { it.surahList.isNotEmpty() } &&
                reciter.rewayat.flatMap { it.surahList }.toSet().size < 114
        }
        assertEquals(
            partial.rewayat.flatMap { it.surahList }.map { it.toInt() }.toSortedSet().toList(),
            surahsRecordedBy(state.surahs, partial).map { it.id.toInt() },
        )
        assertEquals(114, surahsRecordedBy(state.surahs, null).size)
    }

    @Test
    fun queueingADownloadForAMissingReciterQueuesNothing() =
        withController("missing_reciter_download") { _, controller, _, scheduler ->
            assertTrue(controller.enqueueSurahDownload("missing-reciter", null, 1).isEmpty())
            assertTrue(scheduler.enqueuedTaskIds.isEmpty())
        }

    @Test
    fun downloadedBadgeFollowsTheRewayah() = withController("badge_rewayah") { session, controller, _, _ ->
        val reciter = twoRewayat(controller)
        val (first, second) = reciter.rewayat
        controller.toggleLovedRecitation(1, reciter.id, first.id)
        controller.toggleLovedRecitation(1, reciter.id, second.id)
        val playlist = controller.createPlaylist("Badges")!!
        controller.addTrackToPlaylist(playlist.id, 1, reciter.id, first.id)
        controller.addTrackToPlaylist(playlist.id, 1, reciter.id, second.id)

        suspend fun badges(): Pair<Map<String?, Boolean>, Map<String?, Boolean>> {
            val loved = controller.refreshAll().lovedTracks.associate { it.rewayatId to it.isDownloaded }
            val items = controller.loadPlaylistTracks(playlist.id).associate { it.rewayatId to it.isDownloaded }
            return loved to items
        }

        session.record(reciter.id, second.id, 1, "second.mp3")
        val onlySecond: Map<String?, Boolean> = mapOf(first.id to false, second.id to true)
        assertEquals(onlySecond to onlySecond, badges())

        session.nativeEngine.engine.deleteDownloadedSurahAndFiles(
            reciterId = reciter.id,
            rewayatId = second.id,
            surahNumber = 1u,
            documentsDir = session.documentsDir.absolutePath,
        )
        session.record(reciter.id, "", 1, "unkeyed.mp3")
        val unkeyed: Map<String?, Boolean> = mapOf(first.id to true, second.id to false)
        assertEquals(unkeyed to unkeyed, badges())
    }

    @Test
    fun playbackUsesTheRecordedFileWhateverItsName() = withController("recorded_file") { session, controller, _, _ ->
        val reciter = twoRewayat(controller)
        val (first, second) = reciter.rewayat

        suspend fun lovedAudio(rewayatId: String): AudioTrack {
            val loved = controller.refreshAll().lovedTracks.single { it.rewayatId == rewayatId }
            return controller.buildAudioTrackForLoved(loved)!!
        }
        controller.toggleLovedRecitation(1, reciter.id, first.id)
        controller.toggleLovedRecitation(1, reciter.id, second.id)

        // A file with the expected name but no record is a cut-off download.
        session.audioFile("001_${reciter.id}_${first.id}.mp3")
        assertNull(lovedAudio(first.id).localPath)

        val oldName = session.audioFile("001_old-id_x.mp3")
        session.record(reciter.id, first.id, 1, oldName.name)
        assertEquals(oldName.absolutePath, lovedAudio(first.id).localPath)
        assertTrue(lovedAudio(first.id).url.startsWith("https://"))
        assertNull(lovedAudio(second.id).localPath)

        session.nativeEngine.engine.deleteDownloadedSurahAndFiles(
            reciterId = reciter.id,
            rewayatId = first.id,
            surahNumber = 1u,
            documentsDir = session.documentsDir.absolutePath,
        )
        val unkeyed = session.audioFile("001_${reciter.id}.mp3")
        session.record(reciter.id, "", 1, unkeyed.name)
        assertEquals(unkeyed.absolutePath, lovedAudio(first.id).localPath)
        assertNull(lovedAudio(second.id).localPath)
    }

    @Test
    fun downloadQueueTracksStreamOnceTheirFileIsGone() = withController("queue_stream") { session, controller, _, _ ->
        val reciter = twoRewayat(controller)
        val rewayat = reciter.rewayat.first()
        val file = session.audioFile("001_keyed.mp3")
        session.record(reciter.id, rewayat.id, 1, file.name)
        controller.refreshAll()

        val track = controller.buildDownloadsPlayAllTracks().single()
        assertEquals(file.absolutePath, track.localPath)
        assertTrue(track.url, track.url.startsWith("https://"))
        controller.deleteDownloadedSurah(reciter.id, rewayat.id, 1)
        assertEquals(track.url, BayaanAudioUrlResolver(session.documentsDir).resolveTrackUri(track))
    }

    @Test
    fun aDeletedUploadNeverPlaysTheCatalogueRecording() = withController("deleted_upload") { _, controller, _, _ ->
        val reciter = controller.uiState.value.catalogReciters.first { r -> r.rewayat.any { 1u.toUShort() in it.surahList } }
        controller.toggleLovedRecitation(1, reciter.id, null, "no-such-upload")
        val loved = controller.uiState.value.lovedTracks.single()
        assertFalse(loved.isDownloaded)
        assertNull(controller.buildAudioTrackForLoved(loved))

        val playlist = controller.createPlaylist("Gone")!!
        controller.addTrackToPlaylist(playlist.id, 1, reciter.id, null, "no-such-upload")
        val item = controller.loadPlaylistTracks(playlist.id).single()
        assertNull(controller.buildAudioTrackForPlaylistItem(item))
    }

    @Test
    fun aRetaggedUploadPlaysUnderItsCurrentSurah() = withController("retagged_upload") { session, controller, _, _ ->
        val engine = session.nativeEngine.engine
        session.audioFile("user-recitations/retag.mp3")
        engine.upsertUserUpload(upload("retag", 2))
        controller.toggleLovedRecitation(2, null, null, "retag")
        val playlist = controller.createPlaylist("Retag")!!
        controller.addTrackToPlaylist(playlist.id, 2, "upload", null, "retag")

        engine.upsertUserUpload(upload("retag", 3))
        val loved = controller.refreshAll().lovedTracks.single()
        val item = controller.loadPlaylistTracks(playlist.id).single()
        assertEquals(2, loved.surahNumber)
        assertEquals(3, controller.buildAudioTrackForLoved(loved)!!.surah)
        assertEquals(3, controller.buildAudioTrackForPlaylistItem(item)!!.surah)

        engine.upsertUserUpload(upload("retag", null))
        val untagged = controller.refreshAll().lovedTracks.single()
        assertNull(controller.buildAudioTrackForLoved(untagged)!!.surah)

        controller.toggleLovedRecitation(
            untagged.surahNumber,
            untagged.reciterId,
            untagged.rewayatId,
            untagged.userRecitationId,
        )
        assertTrue(controller.uiState.value.lovedTracks.isEmpty())
    }
    // @ai-end

    // @ai-start
    @Test
    fun anUploadPlaysWithTheTimingsOfTheRecitationItIsTaggedWith() = withController("upload_stream") { session, controller, _, _ ->
        val reciter = controller.uiState.value.catalogReciters.first { it.rewayat.isNotEmpty() }
        val stream = reciter.rewayat.last()
        session.audioFile("user-recitations/tagged.mp3")
        session.nativeEngine.engine.upsertUserUpload(
            upload("tagged", 2).copy(
                localPath = "user-recitations/tagged.mp3",
                reciterId = reciter.id,
                rewayah = stream.rawName,
                style = stream.rawStyle,
            ),
        )
        controller.toggleLovedRecitation(2, reciter.id, null, "tagged")
        val playlist = controller.createPlaylist("Mine", null)!!
        controller.addTrackToPlaylist(playlist.id, 2, reciter.id, null, "tagged")
        val loved = controller.refreshAll().lovedTracks.single()
        val item = controller.loadPlaylistTracks(playlist.id).single()
        assertEquals(stream.id, controller.buildAudioTrackForLoved(loved)!!.rewayahId)
        assertEquals(stream.id, controller.buildAudioTrackForPlaylistItem(item)!!.rewayahId)
    }

    @Test
    fun aSurahUploadIsNamedAfterItsSurah() = withController("upload_titles") { session, controller, _, _ ->
        val engine = session.nativeEngine.engine
        val filed = upload("filed", 2).copy(
            originalFilename = "rec_0032.m4a",
            title = null,
            uploadType = FfiUserUploadType.SURAH,
        )
        val other = upload("talk", null).copy(title = "Friday talk", uploadType = FfiUserUploadType.OTHER)
        val untagged = upload("plain", null).copy(originalFilename = "VN-20260112-WA0003.m4a", title = null)
        val playlist = controller.createPlaylist("Titles")!!
        listOf(filed, other, untagged).forEach { item ->
            engine.upsertUserUpload(item)
            controller.toggleLovedRecitation(item.surahNumber?.toInt() ?: 1, null, null, item.id)
            controller.addTrackToPlaylist(playlist.id, item.surahNumber?.toInt() ?: 1, "upload", null, item.id)
        }
        val surah = controller.refreshAll().surahs.first { it.id.toInt() == 2 }.name
        val expected = mapOf("filed" to surah, "talk" to "Friday talk", "plain" to "VN-20260112-WA0003")

        val loved = controller.uiState.value.lovedTracks.associateBy { it.userRecitationId }
        val items = controller.loadPlaylistTracks(playlist.id).associateBy { it.userRecitationId }
        assertEquals(expected, loved.mapValues { it.value.uploadTitle })
        assertEquals(expected, items.mapValues { it.value.uploadTitle })
        assertEquals(listOf(true, false, false), expected.keys.map { loved.getValue(it).uploadIsSurah })
        assertEquals(listOf(true, false, false), expected.keys.map { items.getValue(it).uploadIsSurah })
    }

    @Test
    fun twoStylesOfOneRewayahAreTold() = withController("row_styles") { _, controller, _, _ ->
        val (reciter, first, second) = controller.uiState.value.catalogReciters.firstNotNullOf { reciter ->
            val pair = reciter.rewayat
                .filter { 1u.toUShort() in it.surahList }
                .groupBy { it.displayName }
                .values
                .firstOrNull { streams -> streams.map { it.style }.toSet().size >= 2 }
                ?: return@firstNotNullOf null
            val other = pair.first { it.style != pair[0].style }
            Triple(reciter, pair[0], other)
        }
        controller.toggleLovedRecitation(1, reciter.id, first.id)
        controller.toggleLovedRecitation(1, reciter.id, second.id)

        val rows = controller.uiState.value.lovedTracks.associateBy { it.rewayatId }
        val a = rows.getValue(first.id)
        val b = rows.getValue(second.id)
        assertEquals(a.rewayahDisplayName, b.rewayahDisplayName)
        assertNotNull(a.styleKey)
        assertFalse(a.styleKey == b.styleKey)
    }

    @Test
    fun onlyTheRowOfThePlayingRecitationIsCurrent() {
        val catalogue = AudioTrack(
            id = "r:2:w", source = AudioSourceKind.MAIN, title = "", subtitle = "", artist = "",
            url = "https://x", surah = 2, reciterId = "r", rewayahId = "w",
        )
        fun current(track: AudioTrack, upload: String? = null, reciter: String? = "r", surah: Int = 2, rewayat: String? = "w") =
            isCurrentCollectionTrack(track, upload, reciter, surah, rewayat)
        assertTrue(current(catalogue))
        assertTrue(current(catalogue, rewayat = null))
        assertTrue(current(catalogue.copy(rewayahId = null)))
        assertFalse(current(catalogue, rewayat = "other"))
        assertFalse(current(catalogue, surah = 3))
        assertFalse(current(catalogue, reciter = "s"))
        assertFalse(current(catalogue, upload = "u"))
        val upload = catalogue.copy(id = UserUpload.trackIdFor("u"))
        assertTrue(current(upload, upload = "u"))
        assertTrue(current(catalogue.copy(id = "upload:u"), upload = "u"))
        assertFalse(current(upload, upload = "v"))
        assertFalse("An upload never lights up a catalogue row", current(upload))
    }

    @Test
    fun rowProgressFollowsTheRunningTaskOfItsRewayah() {
        fun task(id: String, state: DownloadState) = ActiveSurahDownloadTask(
            taskId = id, title = "", subtitle = "", reciterId = "r", surahNumber = 2, state = state,
            bytesDone = 40L, bytesTotal = 100L, errorMessage = null,
            rewayatId = RustCollectionController.parseSurahTaskRewayat(id),
        )
        assertEquals("w", RustCollectionController.parseSurahTaskRewayat("surah:r:w:002"))
        assertNull(RustCollectionController.parseSurahTaskRewayat("surah:r:002"))
        val running = listOf(task("surah:r:w:002", DownloadState.DOWNLOADING))
        assertEquals(0.4f, downloadProgressFor(running, "r", 2, "w")!!, 0.001f)
        assertEquals(0.4f, downloadProgressFor(running, "r", 2, null)!!, 0.001f)
        assertNull(downloadProgressFor(running, "r", 2, "other"))
        assertNull(downloadProgressFor(running, "r", 3, "w"))
        assertNull(downloadProgressFor(listOf(task("surah:r:w:002", DownloadState.PAUSED)), "r", 2, "w"))
        assertNull(downloadProgressFor(listOf(task("surah:r:w:002", DownloadState.FAILED)), "r", 2, "w"))
    }

    private fun projection(id: String, state: DownloadState) = DownloadTaskProjection(
        taskId = id, kind = DownloadKind.SURAH_AUDIO, state = state, bytesDone = 0L, bytesTotal = null,
        attempt = 0, retryAfterMs = null, errorCode = null, errorMessage = null, finalPath = "",
        updatedAtMs = 0L,
    )

    @Test
    fun aBatchIsOverOnlyWhenEveryTaskIs() {
        val ids = listOf("a", "b", "c")
        fun outcome(vararg states: DownloadState?, unqueued: Int = 0) = summarise(
            ids,
            ids.zip(states).mapNotNull { (id, state) -> state?.let { id to projection(id, it) } }.toMap(),
            unqueued,
        )
        val done = DownloadState.COMPLETED
        assertEquals(DownloadBatchOutcome.Finished(3, 0, 0), outcome(done, done, done))
        assertEquals(DownloadBatchOutcome.Finished(2, 1, 0), outcome(done, done, DownloadState.FAILED))
        assertEquals(
            DownloadBatchOutcome.Finished(0, 3, 0),
            outcome(DownloadState.FAILED, DownloadState.FAILED, DownloadState.FAILED),
        )
        assertEquals(DownloadBatchOutcome.Finished(1, 0, 2), outcome(done, DownloadState.CANCELLED, null))
        assertEquals(DownloadBatchOutcome.Finished(3, 1, 0), outcome(done, done, done, unqueued = 1))
        // A retry waits as PENDING; a paused task is not over either.
        assertEquals(DownloadBatchOutcome.Pending(1, 3), outcome(done, DownloadState.PENDING, DownloadState.PAUSED))
    }

    @Test
    fun twoQuickFavouriteTogglesCancelEachOther() = withController("double_toggle") { session, controller, _, _ ->
        val id = controller.uiState.value.catalogReciters.first().id
        coroutineScope {
            launch(Dispatchers.Default) { controller.toggleFavoriteReciter(id) }
            launch(Dispatchers.Default) { controller.toggleFavoriteReciter(id) }
        }
        assertTrue(session.nativeEngine.engine.listFavoriteReciters().isEmpty())
    }

    @Test
    fun aLovedRowWithoutARewayahCountsForEveryRewayah() = withController("loved_match") { _, controller, _, _ ->
        val reciter = twoRewayat(controller)
        val (first, second) = reciter.rewayat
        fun ref(rewayatId: String) = CollectionTrackRef(1, reciter.id, rewayatId)
        controller.toggleLovedRecitation(1, reciter.id, first.id)
        assertTrue(isLovedCollectionTrack(controller.uiState.value.lovedTracks, ref(first.id)))
        assertFalse(isLovedCollectionTrack(controller.uiState.value.lovedTracks, ref(second.id)))
        controller.toggleLovedRecitation(1, reciter.id, first.id)
        controller.toggleLovedRecitation(1, reciter.id, null)
        assertTrue(isLovedCollectionTrack(controller.uiState.value.lovedTracks, ref(second.id)))

        val reciters = controller.uiState.value.catalogReciters
        assertTrue(canShareRecitation(reciters, ref(first.id)))
        assertFalse(canShareRecitation(reciters, CollectionTrackRef(1, reciter.id, null)))
        assertFalse(canShareRecitation(reciters, ref(first.id).copy(uploadId = "u")))
    }

    @Test
    fun typedVerseNumbersAreKeptInRange() = withController("note_surahs") { _, controller, _, _ ->
        assertEquals(255, parseAyahInput("255", 286))
        assertEquals(286, parseAyahInput("999", 286))
        assertEquals(1, parseAyahInput("0", 286))
        assertEquals(12, parseAyahInput("\u0661\u0662", 286))
        assertNull(parseAyahInput("", 286))
        val surahs = controller.uiState.value.surahs
        assertEquals(listOf(114), filterNoteSurahs(surahs, "114").map { it.id.toInt() })
        assertEquals(listOf(2), filterNoteSurahs(surahs, "baqar").map { it.id.toInt() })
        assertEquals(114, filterNoteSurahs(surahs, " ").size)
    }
    // @ai-end

    // @ai-start
    @Test
    fun uploadRowsNameTheReciterTheUploadIsTaggedWith() = withController("upload_reciter") { session, controller, _, _ ->
        val engine = session.nativeEngine.engine
        session.audioFile("user-recitations/who.mp3")
        engine.upsertUserUpload(upload("who", 2))
        controller.toggleLovedRecitation(2, null, null, "who")
        val playlist = controller.createPlaylist("Who")!!
        // The Uploads screen files an upload without a reciter under the text "upload".
        controller.addTrackToPlaylist(playlist.id, 2, "upload", null, "who")

        suspend fun rows(): List<Triple<String, String, String?>> {
            val loved = controller.refreshAll().lovedTracks.single()
            val item = controller.loadPlaylistTracks(playlist.id).single()
            val lovedAudio = controller.buildAudioTrackForLoved(loved)!!
            val itemAudio = controller.buildAudioTrackForPlaylistItem(item)!!
            return listOf(
                Triple(loved.reciterDisplayName, lovedAudio.artist, lovedAudio.reciterId),
                Triple(item.reciterDisplayName, itemAudio.artist, itemAudio.reciterId),
            )
        }
        fun both(name: String, id: String?) = List(2) { Triple(name, name, id) }

        assertEquals(both("My Recitations", null), rows())

        val reciter = controller.uiState.value.catalogReciters.first()
        engine.upsertUserUpload(upload("who", 2).copy(reciterId = reciter.id))
        assertEquals(both(engine.reciterDisplayName(reciter.id, false)!!, reciter.id), rows())

        engine.upsertCustomReciter(FfiCustomReciter("custom-ali", "Uncle Ali", null, 1L))
        engine.upsertUserUpload(upload("who", 2).copy(customReciterId = "custom-ali"))
        assertEquals(both("Uncle Ali", "custom-ali"), rows())
    }

    @Test
    fun aDeletedUploadWithoutASurahShowsNoNumberOrPlaceholder() = withController("deleted_untagged") { session, controller, _, _ ->
        val engine = session.nativeEngine.engine
        engine.upsertUserUpload(upload("gone", null))
        controller.toggleLovedRecitation(0, null, null, "gone")
        val playlist = controller.createPlaylist("Gone")!!
        controller.addTrackToPlaylist(playlist.id, 0, "upload", null, "gone")
        engine.deleteUserUpload("gone")

        val loved = controller.refreshAll().lovedTracks.single()
        val item = controller.loadPlaylistTracks(playlist.id).single()

        assertEquals("Recitation" to "Unknown", loved.surahName to loved.reciterDisplayName)
        assertEquals("Recitation" to "Unknown", item.surahName to item.reciterDisplayName)
    }

    @Test
    fun aReloadWaitsForTheOneStartedBeforeIt() = withController("one_reload") { session, _, _, _ ->
        val reads = AtomicInteger()
        val olderIsReading = CountDownLatch(1)
        val letOlderFinish = CountDownLatch(1)
        val newerIsReading = CountDownLatch(1)
        val controller = RustCollectionController(
            engineProvider = {
                if (reads.incrementAndGet() == 1) {
                    olderIsReading.countDown()
                    letOlderFinish.await(10, TimeUnit.SECONDS)
                } else {
                    newerIsReading.countDown()
                }
                session.nativeEngine.engine
            },
            documentsDir = session.documentsDir,
        )
        coroutineScope {
            launch(Dispatchers.Default) { controller.refreshDownloadsOnly() }
            assertTrue(olderIsReading.await(10, TimeUnit.SECONDS))
            launch(Dispatchers.Default) { controller.refreshAll() }
            // Were it to read now, the older reload could publish its copy over the newer one.
            val overlapped = newerIsReading.await(1, TimeUnit.SECONDS)
            letOlderFinish.countDown()
            assertFalse(overlapped)
        }
        assertEquals(0L, newerIsReading.count)
        controller.close()
    }
    // @ai-end

    // @ai-start
    @Test
    fun aDownloadProgressTickDoesNotReadTheLibraryAgain() = withController("progress_tick") { session, _, executor, _ ->
        val reads = AtomicInteger()
        val events = MutableSharedFlow<FfiEngineEvent>(extraBufferCapacity = 8)
        val controller = RustCollectionController(
            engineProvider = { reads.incrementAndGet(); session.nativeEngine.engine },
            documentsDir = session.documentsDir,
            downloadExecutor = executor,
            engineEvents = events,
            ioDispatcher = Dispatchers.Unconfined,
        )

        events.emit(
            FfiEngineEvent.DownloadProgress("task", DownloadKind.SURAH_AUDIO, 1uL, 2uL, DownloadState.DOWNLOADING),
        )
        assertEquals(0, reads.get())

        // A finished download still reloads the lists.
        events.emit(FfiEngineEvent.UserDataChanged(listOf(FfiUserDataDomain.DOWNLOADS)))
        assertTrue(reads.get() > 0)
        controller.close()
    }

    @Test
    fun lovedAndPlaylistChangesSendTheSameEventsAsTheReactNativeApp() = withController("events") { session, _, _, _ ->
        val sent = mutableListOf<Pair<String, Map<String, Any?>>>()
        val events = BayaanAnalyticsEvents { event, properties -> sent += event to properties }
        val controller = RustCollectionController(
            engineProvider = { session.nativeEngine.engine },
            documentsDir = session.documentsDir,
            ioDispatcher = Dispatchers.Unconfined,
            analytics = { events },
        )
        controller.refreshAll()

        controller.toggleLovedRecitation(2, "reciter", null)
        controller.toggleLovedRecitation(2, "reciter", null)
        val playlist = controller.createPlaylist("Counted")!!
        controller.updatePlaylist(playlist.id, "Renamed", "#6366F1")
        controller.addTrackToPlaylist(playlist.id, 2, "reciter")
        controller.removePlaylistTrack(controller.loadPlaylistTracks(playlist.id).single().id)
        controller.deletePlaylist(playlist.id)

        fun favorite(action: String) =
            "favorite_toggled" to mapOf("surah_id" to 2, "reciter_id" to "reciter", "action" to action)
        fun modified(action: String, count: Int) =
            "playlist_modified" to mapOf("action" to action, "track_count" to count)
        assertEquals(
            listOf(
                favorite("add"),
                favorite("remove"),
                modified("create", 0),
                modified("add_track", 1),
                modified("remove_track", 0),
            ),
            sent,
        )
        controller.close()
    }

    @Test
    fun anUploadWhoseFileIsGoneBuildsNoTrack() = withController("upload_file_gone") { session, controller, _, _ ->
        val file = session.audioFile("user-recitations/lost.mp3")
        session.nativeEngine.engine.upsertUserUpload(upload("lost", 2))
        controller.toggleLovedRecitation(2, null, null, "lost")
        val playlist = controller.createPlaylist("Lost")!!
        controller.addTrackToPlaylist(playlist.id, 2, "upload", null, "lost")
        val loved = controller.refreshAll().lovedTracks.single()
        val item = controller.loadPlaylistTracks(playlist.id).single()
        assertNotNull(controller.buildAudioTrackForLoved(loved))
        assertNotNull(controller.buildAudioTrackForPlaylistItem(item))

        assertTrue(file.delete())

        assertNull(controller.buildAudioTrackForLoved(loved))
        assertNull(controller.buildAudioTrackForPlaylistItem(item))
    }

    @Test
    fun anUploadStoredUnderAnotherPathStillPlays() = withController("upload_moved") { session, controller, _, _ ->
        val file = session.audioFile("user-recitations/moved.mp3")
        session.nativeEngine.engine.upsertUserUpload(
            upload("moved", 2).copy(localPath = "/data/user/0/old.install/files/user-recitations/moved.mp3"),
        )
        controller.toggleLovedRecitation(2, null, null, "moved")
        val loved = controller.refreshAll().lovedTracks.single()

        assertEquals(file.absolutePath, controller.buildAudioTrackForLoved(loved)?.localPath)
    }
    // @ai-end
}
