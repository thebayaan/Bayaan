package com.bayaan.nativeapp.ui.collection

import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiUploadRecordingType
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadCategory
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.BayaanDownloadsBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.ui.uploads.UserUpload
import java.io.File
import kotlinx.coroutines.Dispatchers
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
        assertEquals("Personal Fajr Recitation", remainingTrack.uploadTitle)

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
            // 1. Warsh bookmark preview has zero stray inline U+06DD rosette
            controller.addFlatBookmark(2, 255, pageNumber = 42, rewayahId = FfiRewayahId.WARSH)
            val warshBm = controller.uiState.value.bookmarks.single { it.rewayahId == FfiRewayahId.WARSH }
            assertFalse("Warsh verse preview must strip inline U+06DD", warshBm.arabicPreview.contains('\u06DD'))

            // 2. applySavedRewayah updates persisted Rust app settings
            assertEquals(FfiRewayahId.HAFS, engine.getAppSettings().rewayah)
            assertTrue(controller.applySavedRewayah(FfiRewayahId.WARSH))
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
}
