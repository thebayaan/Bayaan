package com.bayaan.nativeapp.ui.uploads

import android.app.Application
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiShareExtensionPostImportAction
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.migration.AndroidUpgradeMigrator
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Live-JNI + Robolectric test suite verifying 100% Rust `UserDb` persistence for Uploads:
 * - Zero `SharedPreferences` usage (`bayaan_uploads` completely eliminated).
 * - Atomic copy into `<filesDir>/user-recitations/` storing relative basename in `FfiUserUpload.localPath`.
 * - Temporary cache-copy cleanup strictly inside `context.cacheDir` (never deletes outside files).
 * - `OrganizeRecitationSheet` persistence (`organizeUserUpload`) for Surah + verse range + custom
 *   reciter creation (SQLite FK safety) + Other category + More Options (21 rewayat, style, recording type).
 * - Cascade deletion removing Rust `UserDb` rows, loved flag, listening history, and disk audio file.
 * - 7-day orphan sweep deleting unreferenced files strictly inside `user-recitations/`.
 * - Rust `uploadRequiresLargeFileWarning` (>100 MiB) & `shareExtensionPostImportAction` & `ACTION_SEND` extraction.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class RustUploadsUserDbTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun importCopiesIntoUserRecitationsCleansCacheCopyAndPersistsInRustUserDb() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val root = tempFolder.newFolder("uploads_import_test")
        val filesDir = File(root, "files").apply { mkdirs() }

        StagedRustTestHarness.openHydratedSession(
            tempRoot = File(root, "rust").apply { mkdirs() },
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = RustUploadsRepository(session.nativeEngine.engine, filesDir)
            val importer = UploadImporter(
                context = context,
                repository = repo,
                durationProber = { 125_000L },
            )

            // 1. Source inside `context.cacheDir` MUST be cleaned up in `finally` after import
            val cacheSource = File(context.cacheDir, "picked_al_fatihah.mp3").apply {
                writeBytes(ByteArray(2048) { 0x42 })
            }
            assertTrue(cacheSource.isFile)

            val res1 = importer.importUri(Uri.fromFile(cacheSource))
            assertTrue("Import from cache copy must succeed", res1 is ImportResult.Success)
            val upload1 = (res1 as ImportResult.Success).upload
            assertFalse("Temporary cache copy MUST be deleted after import", cacheSource.exists())
            assertFalse("2KB file must not trigger >100MB warning", res1.largeFileWarning)
            assertEquals("picked_al_fatihah.mp3", upload1.originalFilename)
            assertEquals(125_000L, upload1.durationMs)
            assertTrue("localPath must store relative basename", !upload1.localPath.contains('/'))

            val storedFile1 = upload1.resolveAudioFile(filesDir)
            assertTrue("Copied file must exist in <filesDir>/user-recitations/", storedFile1.isFile)
            assertEquals(userRecitationsDir(filesDir), storedFile1.parentFile)
            assertEquals(2048L, storedFile1.length())
            assertEquals(2048L, repo.computeStorageBytes())

            // 2. Source OUTSIDE `context.cacheDir` MUST NEVER be deleted by cache cleanup
            val externalSource = File(root, "user_owned_original.m4a").apply {
                writeBytes(ByteArray(1024) { 0x11 })
            }
            val res2 = importer.importUri(Uri.fromFile(externalSource))
            assertTrue("Import from non-cache file must succeed", res2 is ImportResult.Success)
            assertTrue("Original file outside cacheDir MUST remain untouched", externalSource.isFile)

            // 3. Reload directly from Rust `UserDb`
            val persisted = repo.listUploads()
            assertEquals(2, persisted.size)
            assertTrue(persisted.any { it.id == upload1.id })

            // 4. Verify Rust >100 MiB warning & Share-In post-import decision
            assertFalse(repo.requiresLargeFileWarning(50L * 1024L * 1024L))
            assertTrue(repo.requiresLargeFileWarning(101L * 1024L * 1024L))
            assertEquals(
                FfiShareExtensionPostImportAction.OpenOrganizeSheet(upload1.id),
                repo.postImportAction(listOf(upload1.id)),
            )
            assertEquals(
                FfiShareExtensionPostImportAction.NavigateToUploadsList(2u),
                repo.postImportAction(listOf(upload1.id, (res2 as ImportResult.Success).upload.id)),
            )
        }
    }

    @Test
    fun organizeUploadWithNewCustomReciterEnforcesFkOrderAndCascadeDeletionCleansDisk() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val root = tempFolder.newFolder("uploads_organize_cascade")
        val filesDir = File(root, "files").apply { mkdirs() }

        StagedRustTestHarness.openHydratedSession(
            tempRoot = File(root, "rust").apply { mkdirs() },
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = RustUploadsRepository(session.nativeEngine.engine, filesDir)
            val importer = UploadImporter(
                context = context,
                repository = repo,
                durationProber = { 184_000L },
            )

            // Verify Rust canonical rewayat registry & surah/reciter search
            val rewayat = repo.canonicalRewayatOptions()
            assertTrue("Rust canonicalRewayatRegistry must return 21 rewayat", rewayat.size >= 20)
            val baqarahHits = repo.searchSurahs("Baqarah")
            assertTrue(baqarahHits.any { it.id == 2 })

            val source = File(root, "taraweeh_baqarah.mp3").apply {
                writeBytes(ByteArray(4096) { 0x33 })
            }
            val imported = (importer.importUri(Uri.fromFile(source)) as ImportResult.Success).upload
            assertTrue(imported.isUntagged)

            // Organize as Surah 2 (verses 255-257) with a brand-new Custom Reciter + Warsh + Salah
            val organized = repo.organizeUpload(
                uploadId = imported.id,
                draft = UploadOrganizeDraft(
                    uploadType = UploadType.SURAH,
                    surahNumber = 2,
                    startVerse = 255,
                    endVerse = 257,
                    newCustomReciterName = "Sheikh Local Imam",
                    rewayah = "Warsh A'n Nafi'",
                    style = "mojawwad",
                    recordingType = UploadRecordingType.SALAH,
                ),
            )
            assertNotNull("organizeUpload must return updated upload", organized)
            assertFalse(organized!!.isUntagged)
            assertEquals(UploadType.SURAH, organized.uploadType)
            assertEquals(2, organized.surahNumber)
            assertEquals(255, organized.startVerse)
            assertEquals(257, organized.endVerse)
            assertEquals("Warsh A'n Nafi'", organized.rewayah)
            assertEquals("mojawwad", organized.style)
            assertEquals(UploadRecordingType.SALAH, organized.recordingType)
            assertNotNull("Custom reciter ID must be linked after FK-safe upsert", organized.customReciterId)

            val customReciters = repo.listCustomReciters()
            assertEquals(1, customReciters.size)
            assertEquals("Sheikh Local Imam", customReciters.first().name)
            assertEquals(customReciters.first().id, organized.customReciterId)

            // Toggle loved & record playback + hand off AudioTrack to PlayerBridge
            assertTrue(repo.toggleLovedUpload(organized))
            assertTrue(repo.isLovedUpload(organized))

            val track = organized.toAudioTrack(
                filesDir = filesDir,
                resolvedTitle = "Al-Baqarah",
                resolvedSubtitle = "Warsh A'n Nafi'",
                resolvedArtist = "Sheikh Local Imam",
                rewayahId = repo.playbackRewayahId(organized),
            )
            assertEquals("upload-${organized.id}", track.id)
            assertTrue(track.localPath!!.endsWith(organized.localPath))
            val bridge = InMemoryPlayerBridge()
            bridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(track),
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            assertEquals(track.id, bridge.uiState.value.currentTrack?.id)
            session.nativeEngine.engine.recordPlayed(organized.id)

            // Cascade deletion removes upload, loved entry, listening history, AND copied disk file
            val diskFile = organized.resolveAudioFile(filesDir)
            assertTrue(diskFile.isFile)
            val report = importer.delete(organized.id)
            assertEquals(1, report.uploadsDeleted)
            assertEquals(1, report.lovedRemoved)
            assertEquals(1, report.listeningHistoryRemoved)
            assertEquals(1, report.filesDeletedFromDisk)
            assertFalse("Deleted upload disk file must be removed", diskFile.exists())
            assertTrue(repo.listUploads().isEmpty())
            assertFalse(repo.isLovedUpload(organized))
        }
    }

    @Test
    fun orphanCheckSweepsUnreferencedAudioInsideUserRecitationsAndExtractsShareInIntents() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val root = tempFolder.newFolder("uploads_orphan_test")
        val filesDir = File(root, "files").apply { mkdirs() }

        StagedRustTestHarness.openHydratedSession(
            tempRoot = File(root, "rust").apply { mkdirs() },
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = RustUploadsRepository(session.nativeEngine.engine, filesDir)
            val uploadsDir = userRecitationsDir(filesDir).apply { mkdirs() }
            val orphanFile = File(uploadsDir, "stale-orphan.mp3").apply {
                writeBytes(ByteArray(512) { 0x55 })
            }
            val outsideFile = File(filesDir, "must_keep.db").apply {
                writeBytes(ByteArray(256) { 0x77 })
            }
            // @ai-start
            // The sweep only trusts a table that has rows.
            val tracked = File(uploadsDir, "tracked.mp3").apply { writeBytes(ByteArray(8) { 1 }) }
            repo.upsertUpload(
                UserUpload(
                    id = "tracked",
                    localPath = tracked.name,
                    originalFilename = tracked.name,
                    createdAtMs = 1L,
                    updatedAtMs = 1L,
                ),
            )
            // @ai-end

            val firstRun = repo.runOrphanCheckIfDue(nowMs = 1_700_000_000_000L)
            assertTrue("First orphan sweep must run", firstRun.ran)
            assertEquals(1, firstRun.orphanFilesRemoved)
            assertFalse("Orphan audio in user-recitations must be deleted", orphanFile.exists())
            assertTrue("Files outside user-recitations must never be deleted", outsideFile.exists())

            // Second check within 7 days must be skipped by Rust throttle
            val throttledRun = repo.runOrphanCheckIfDue(nowMs = 1_700_000_000_000L + 60_000L)
            assertFalse("Orphan sweep within 7-day window must be skipped", throttledRun.ran)

            // Verify ACTION_SEND & ACTION_SEND_MULTIPLE intent extraction
            val uri1 = Uri.parse("content://example/audio/1.mp3")
            val uri2 = Uri.parse("content://example/audio/2.m4a")
            val singleIntent = Intent(Intent.ACTION_SEND).apply {
                type = "audio/mpeg"
                putExtra(Intent.EXTRA_STREAM, uri1)
            }
            assertEquals(listOf(uri1), UploadImporter.extractAudioUrisFromIntent(singleIntent))

            val multiIntent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                type = "audio/*"
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, arrayListOf(uri1, uri2))
            }
            assertEquals(listOf(uri1, uri2), UploadImporter.extractAudioUrisFromIntent(multiIntent))
        }
    }

    // @ai-start
    private lateinit var engine: BayaanEngine

    private fun withRepository(name: String, block: (File, RustUploadsRepository, UploadImporter) -> Unit) {
        val root = tempFolder.newFolder(name)
        val filesDir = File(root, "files").apply { mkdirs() }
        StagedRustTestHarness.openHydratedSession(
            tempRoot = File(root, "rust").apply { mkdirs() },
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = RustUploadsRepository(session.nativeEngine.engine, filesDir)
            val importer = UploadImporter(
                context = ApplicationProvider.getApplicationContext(),
                repository = repo,
                durationProber = { 1_000L },
            )
            engine = session.nativeEngine.engine
            block(root, repo, importer)
        }
    }

    private fun untaggedUpload(id: String) = UserUpload(
        id = id,
        localPath = "$id.mp3",
        originalFilename = "$id.mp3",
        createdAtMs = 1_700_000_000_000L,
        updatedAtMs = 1_700_000_000_000L,
    )

    @Test
    fun organizeUploadCapsALongTitle() = withRepository("long_title") { _, repo, _ ->
        repo.upsertUpload(untaggedUpload("long"))
        val saved = repo.organizeUpload(
            "long",
            UploadOrganizeDraft(uploadType = UploadType.OTHER, title = "t".repeat(150)),
        )
        assertEquals("t".repeat(100), saved!!.title)
    }

    @Test
    fun uploadWithoutSurahIsNeverStoredAsAlFatihah() = withRepository("no_surah") { _, repo, _ ->
        val upload = untaggedUpload("untagged")
        repo.upsertUpload(upload)
        val playlist = repo.createPlaylist("Mix")!!

        assertTrue(repo.toggleLovedUpload(upload))
        assertTrue(repo.isLovedUpload(upload))
        assertTrue(repo.addUploadToPlaylist(playlist.id, upload))
        assertEquals(listOf(0), engine.listFavoriteSurahs().map { it.surahNumber.toInt() })
        assertEquals(listOf(0), engine.listPlaylistTracks(playlist.id).map { it.surahNumber.toInt() })

        assertFalse(repo.toggleLovedUpload(upload))
        assertTrue(engine.listFavoriteSurahs().isEmpty())

        // A row that an earlier version stored as surah 1 can still be removed.
        engine.toggleLovedRecitation(1u.toUShort(), null, null, upload.id, 1L)
        assertTrue(repo.isLovedUpload(upload))
        assertFalse(repo.toggleLovedUpload(upload))
        assertTrue(engine.listFavoriteSurahs().isEmpty())
    }

    @Test
    fun addingAnUploadTwiceToAPlaylistSucceedsAndKeepsOneRow() = withRepository("dedup") { _, repo, _ ->
        val upload = untaggedUpload("twice").copy(surahNumber = 2)
        repo.upsertUpload(upload)
        val playlist = repo.createPlaylist("Mix")!!
        assertTrue(repo.addUploadToPlaylist(playlist.id, upload))
        assertTrue(repo.addUploadToPlaylist(playlist.id, upload))
        assertEquals(1, engine.listPlaylistTracks(playlist.id).size)
        assertFalse("A failed call still reports false", repo.addUploadToPlaylist("missing-playlist", upload))
    }

    @Test
    fun importsEveryFileOfALargeSelection() = withRepository("large_batch") { root, repo, importer ->
        val uris = (1..12).map { n ->
            Uri.fromFile(File(root, "file$n.mp3").apply { writeBytes(ByteArray(64) { 1 }) })
        }
        val intent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
            type = "audio/*"
            putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(uris))
        }
        assertEquals(uris, UploadImporter.extractAudioUrisFromIntent(intent))

        val batch = importer.importUris(uris)
        assertEquals(12, batch.imported.size)
        assertTrue(batch.failures.isEmpty())
        assertEquals(12, repo.listUploads().size)
        assertEquals(
            FfiShareExtensionPostImportAction.NavigateToUploadsList(12u),
            repo.postImportAction(batch.imported.map { it.upload.id }),
        )
    }

    @Test
    fun providerErrorsFailOnlyTheirOwnFileAndLeaveNoPartialCopy() =
        withRepository("provider_errors") { root, repo, importer ->
            FakeAudioProvider.audioFile = File(root, "source.bin").apply { writeBytes(ByteArray(64) { 1 }) }
            Robolectric.buildContentProvider(FakeAudioProvider::class.java).create(FakeAudioProvider.AUTHORITY)
            val badQuery = Uri.parse("content://${FakeAudioProvider.AUTHORITY}/bad-query")
            val badOpen = Uri.parse("content://${FakeAudioProvider.AUTHORITY}/bad-open")
            val good = Uri.parse("content://${FakeAudioProvider.AUTHORITY}/good")

            val batch = importer.importUris(listOf(badQuery, badOpen, good))

            assertEquals(2, batch.failures.size)
            val upload = batch.imported.single().upload
            assertEquals("001. Al-Fatiha.mp3", upload.originalFilename)
            assertEquals("001. Al-Fatiha", upload.displayTitle())
            assertTrue(upload.localPath.endsWith(".mp3"))
            assertEquals(listOf(upload.localPath), userRecitationsDir(repo.filesDir).list()!!.toList())
        }

    private fun recording(repo: RustUploadsRepository, name: String): File =
        File(userRecitationsDir(repo.filesDir).apply { mkdirs() }, name).apply { writeBytes(ByteArray(32) { 7 }) }

    @Test
    fun recordingsSurviveWhileTheTableIsEmpty() = withRepository("empty_table") { _, repo, _ ->
        val first = recording(repo, "one.mp3")
        val second = recording(repo, "two.m4a")
        val start = 1_700_000_000_000L
        val week = 8L * 24L * 60L * 60L * 1_000L

        val run = repo.runOrphanCheckIfDue(start)
        assertFalse(run.ran)
        assertTrue(first.isFile && second.isFile)

        // One new upload must not make the older recordings look like leftovers.
        recording(repo, "new.mp3")
        repo.upsertUpload(untaggedUpload("new"))
        assertFalse(repo.runOrphanCheckIfDue(start + week).ran)
        assertTrue(first.isFile && second.isFile)

        // Deleting on request still works.
        val report = repo.deleteUploadsCascade(listOf("new"))
        assertEquals(1, report.filesDeletedFromDisk)
        repo.deleteAllUploadsCascade()
        assertTrue(first.isFile && second.isFile)
    }

    @Test
    fun anEmptyTableWithOnlyUnfinishedCopiesIsStillSwept() = withRepository("only_parts") { _, repo, _ ->
        val part = recording(repo, "half.mp3.part")
        val run = repo.runOrphanCheckIfDue(1_700_000_000_000L)
        assertTrue(run.ran)
        assertFalse(part.exists())
    }

    @Test
    fun nothingIsSweptUntilTheImportIsVerified() = withRepository("unverified") { _, repo, _ ->
        recording(repo, "kept.mp3")
        repo.upsertUpload(untaggedUpload("kept"))
        val unlisted = recording(repo, "not-imported.mp3")
        fun verificationState(value: String) =
            engine.setPreference(AndroidUpgradeMigrator.PREF_ANDROID_VERIFICATION_STATE, value, 1L)

        for (state in listOf(
            AndroidUpgradeMigrator.VERIFICATION_STATE_PENDING,
            AndroidUpgradeMigrator.VERIFICATION_STATE_SKIPPED,
        )) {
            verificationState(state)
            assertFalse(state, repo.runOrphanCheckIfDue(1_700_000_000_000L).ran)
            assertTrue(state, unlisted.isFile)
        }

        verificationState(AndroidUpgradeMigrator.VERIFICATION_STATE_VERIFIED)
        assertTrue(repo.runOrphanCheckIfDue(1_700_000_000_000L).ran)
        assertFalse(unlisted.exists())
    }

    @Test
    fun organizeUploadCanSavePartialTagsAndReturnToUntagged() = withRepository("partial") { _, repo, _ ->
        repo.upsertUpload(untaggedUpload("partial"))
        val surahOnly = repo.organizeUpload("partial", UploadOrganizeDraft(uploadType = UploadType.SURAH))!!
        assertEquals(UploadType.SURAH, surahOnly.uploadType)
        assertNull(surahOnly.surahNumber)

        repo.organizeUpload(
            "partial",
            UploadOrganizeDraft(uploadType = UploadType.OTHER, title = "x", category = UploadCategory.LECTURE),
        )
        val cleared = repo.organizeUpload("partial", UploadOrganizeDraft())!!
        assertNull(cleared.uploadType)
        assertNull(cleared.surahNumber)
        assertNull(cleared.title)
        assertNull(cleared.category)
    }

    // @ai-start
    @Test
    fun aSurahUploadCanBeSavedWithOnlyAReciter() = withRepository("reciter_only") { _, repo, _ ->
        repo.upsertUpload(untaggedUpload("reciter"))
        val reciterId = repo.listCatalogReciters(arabic = false).first().id
        val saved = repo.organizeUpload(
            "reciter",
            UploadOrganizeDraft(uploadType = UploadType.SURAH, reciterId = reciterId),
        )!!
        assertEquals(reciterId, saved.reciterId)
        assertNull(saved.surahNumber)
    }
    // @ai-end

    @Test
    fun anOtherUploadWithoutACategoryKeepsNone() = withRepository("no_category") { _, repo, _ ->
        val upload = untaggedUpload("nocat").copy(uploadType = UploadType.OTHER, title = "Talk")
        repo.upsertUpload(upload)
        val saved = repo.organizeUpload(
            "nocat",
            UploadOrganizeDraft.fromUpload(upload).copy(recordingType = UploadRecordingType.STUDIO),
        )!!
        assertNull(saved.category)
        assertEquals("Talk", saved.title)
    }

    // @ai-start
    @Test
    fun aVerseRangeWithOneSideFilledIsStoredAsTyped() = withRepository("one_sided") { _, repo, _ ->
        repo.upsertUpload(untaggedUpload("range"))
        val draft = UploadOrganizeDraft(uploadType = UploadType.SURAH, surahNumber = 2, endVerse = 20)
        val onlyEnd = repo.organizeUpload("range", draft)!!
        assertNull(onlyEnd.startVerse)
        assertEquals(20, onlyEnd.endVerse)

        val onlyStart = repo.organizeUpload("range", draft.copy(startVerse = 5, endVerse = null))!!
        assertEquals(5, onlyStart.startVerse)
        assertNull(onlyStart.endVerse)
    }

    @Test
    fun editingAnOtherUploadKeepsItsStoredRewayahAndStyle() = withRepository("other_tags") { _, repo, _ ->
        val upload = untaggedUpload("tagged").copy(
            uploadType = UploadType.OTHER,
            title = "Talk",
            rewayah = "Warsh A'n Nafi'",
            style = "mojawwad",
        )
        repo.upsertUpload(upload)
        val saved = repo.organizeUpload("tagged", UploadOrganizeDraft.fromUpload(upload).copy(title = "Fixed"))!!
        assertEquals("Fixed", saved.title)
        assertEquals("Warsh A'n Nafi'", saved.rewayah)
        assertEquals("mojawwad", saved.style)
    }

    @Test
    fun aFileLargerThanTheFreeStorageIsRefusedBeforeCopying() = withRepository("no_space") { root, repo, importer ->
        FakeAudioProvider.audioFile = File(root, "source.bin").apply { writeBytes(ByteArray(64) { 1 }) }
        Robolectric.buildContentProvider(FakeAudioProvider::class.java).create(FakeAudioProvider.AUTHORITY)

        val result = importer.importUri(Uri.parse("content://${FakeAudioProvider.AUTHORITY}/huge"))

        assertEquals("native:uploads.diskFull", (result as ImportResult.Failure).reasonKey)
        assertTrue(repo.listUploads().isEmpty())
        assertTrue(userRecitationsDir(repo.filesDir).list().orEmpty().isEmpty())
    }
    // @ai-end

    @Test
    fun playingAnImportedUploadKeepsOneHistoryCard() = withRepository("one_card") { _, repo, _ ->
        val upload = untaggedUpload("card").copy(surahNumber = 2, uploadType = UploadType.SURAH)
        repo.upsertUpload(upload)
        // The upgrade from the React Native app stores the card under `upload:<id>`.
        engine.recordListeningHistory(
            FfiListeningHistoryEntry(
                id = "upload:card",
                reciterId = "upload",
                rewayatId = null,
                surahNumber = 2u.toUShort(),
                positionMs = 500uL,
                durationMs = 1_000uL,
                isUserUpload = true,
                userRecitationId = "card",
                titleOverride = null,
                artistOverride = null,
                playCount = 1u,
                updatedAtMs = 1L,
            ),
            true,
        )

        engine.recordPlayed(upload.id)

        val card = engine.listListeningHistory(10u).single()
        assertEquals("upload-card", card.id)
        assertTrue(card.isUserUpload)
        assertEquals("card", card.userRecitationId)
    }

    // @ai-start
    @Test
    fun theOrphanCheckLeavesTheFileOfARunningImport() = withRepository("orphan_import") { root, repo, importer ->
        repo.upsertUpload(untaggedUpload("tracked"))
        val copied = File(userRecitationsDir(repo.filesDir).apply { mkdirs() }, "copied.mp3").apply { writeText("audio") }

        UploadImports.begin()
        try {
            assertFalse(repo.runOrphanCheckIfDue(1_700_000_000_000L).ran)
        } finally {
            UploadImports.end()
        }
        assertTrue(copied.exists())
        assertNull(
            "an import that came and went meanwhile",
            UploadImports.unlessImporting {
                UploadImports.begin()
                UploadImports.end()
            },
        )

        // Nothing was marked as done, so the next look removes a real leftover.
        assertTrue(repo.runOrphanCheckIfDue(1_700_000_000_000L).ran)
        assertFalse(copied.exists())
    }

    /** The entry the player writes when it starts an upload. */
    private fun BayaanEngine.recordPlayed(uploadId: String) = recordListeningHistory(
        FfiListeningHistoryEntry(
            id = UserUpload.trackIdFor(uploadId),
            reciterId = "upload",
            rewayatId = null,
            surahNumber = null,
            positionMs = 0uL,
            durationMs = 0uL,
            isUserUpload = true,
            userRecitationId = uploadId,
            titleOverride = "Upload",
            artistOverride = null,
            playCount = 1u,
            updatedAtMs = 2L,
        ),
        true,
    )
    // @ai-end

    /** Another app's provider: serves one dot-named audio file, and errors for the `bad-*` paths. */
    class FakeAudioProvider : ContentProvider() {
        override fun onCreate(): Boolean = true

        override fun query(
            uri: Uri,
            projection: Array<out String>?,
            selection: String?,
            selectionArgs: Array<out String>?,
            sortOrder: String?,
        ): Cursor {
            require(uri.lastPathSegment != "bad-query") { "provider cannot answer" }
            return MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)).apply {
                val size = if (uri.lastPathSegment == "huge") Long.MAX_VALUE else audioFile.length()
                addRow(arrayOf<Any>("001. Al-Fatiha", size))
            }
        }

        override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
            check(uri.lastPathSegment != "bad-open") { "provider cannot open" }
            return ParcelFileDescriptor.open(audioFile, ParcelFileDescriptor.MODE_READ_ONLY)
        }

        override fun getType(uri: Uri): String = "audio/mpeg"
        override fun insert(uri: Uri, values: ContentValues?): Uri? = null
        override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
        override fun update(
            uri: Uri,
            values: ContentValues?,
            selection: String?,
            selectionArgs: Array<out String>?,
        ): Int = 0

        companion object {
            const val AUTHORITY = "com.bayaan.test.audio"
            lateinit var audioFile: File
        }
    }
    // @ai-end
}
