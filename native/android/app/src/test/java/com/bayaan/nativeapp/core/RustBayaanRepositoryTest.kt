// @ai-generated
package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiAnnotatedHighlight
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiFlatBookmark
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiMultiVerseNote
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.VerseHighlight as FfiVerseHighlight
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SearchJumpTarget
import com.bayaan.nativeapp.core.model.VerseKey
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class RustBayaanRepositoryTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private fun withSession(block: suspend (StagedRustSession) -> Unit) = runTest(timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(tempFolder.root).use { block(it) }
    }

    // @ai-start
    // ── Order of saved choices ────────────────────────────────────────────────

    @Test
    fun theLastOfManyQuickChangesOfASettingIsTheOneThatIsKept() = withSession { session ->
        RustBayaanRepository(session.nativeEngine).use { repository ->
            repeat(20) { round ->
                coroutineScope {
                    repeat(40) { step ->
                        launch(start = CoroutineStart.UNDISPATCHED) { repository.setPreference("order", "$round.$step") }
                        launch(start = CoroutineStart.UNDISPATCHED) {
                            repository.updatePreferences { it.copy(arabicFontScale = 1f + step / 100f) }
                        }
                    }
                }
                assertEquals("$round.39", repository.getPreference("order"))
                assertEquals(1.39f, repository.observePreferences().value.arabicFontScale, 0.001f)
            }
        }
    }

    @Test
    fun aLateReadingOfTheSettingsDoesNotBringBackAnOlderChoice() = withSession { session ->
        val events = MutableSharedFlow<FfiEngineEvent>(extraBufferCapacity = 8)
        val hasRead = CountDownLatch(1)
        val mayGoOn = CountDownLatch(1)
        val isThrough = CountDownLatch(1)
        val isLate = AtomicBoolean(false)
        val engine = object : BayaanNativeEngine by session.nativeEngine {
            override val engineEvents = events
            override fun getAppSettings() = session.nativeEngine.getAppSettings().also {
                if (isLate.getAndSet(false)) {
                    hasRead.countDown()
                    mayGoOn.await(30, TimeUnit.SECONDS)
                }
            }
            override fun listBookmarks() = session.nativeEngine.listBookmarks().also {
                if (hasRead.count == 0L) isThrough.countDown()
            }
        }
        RustBayaanRepository(engine).use { repository ->
            isLate.set(true)
            events.emit(FfiEngineEvent.UserDataChanged(listOf(FfiUserDataDomain.SETTINGS, FfiUserDataDomain.BOOKMARKS)))
            assertTrue(hasRead.await(30, TimeUnit.SECONDS))
            coroutineScope {
                val change = launch(Dispatchers.IO) { repository.updatePreferences { it.copy(arabicFontScale = 1.4f) } }
                withContext(Dispatchers.IO) { withTimeoutOrNull(500.milliseconds) { change.join() } }
                mayGoOn.countDown()
            }
            assertTrue(isThrough.await(30, TimeUnit.SECONDS))
            assertEquals(1.4f, repository.observePreferences().value.arabicFontScale, 0.001f)
            assertEquals(1.4f, repository.observeAppSettings().value.arabicFontScale.toFloat(), 0.001f)
        }
    }

    @Test
    fun choicesOfAScreenAreWrittenInOrderAndAFailedOneStopsNothing() {
        val written = CopyOnWriteArrayList<Int>()
        val done = CountDownLatch(500)
        repeat(500) { step ->
            ChoiceWrites.launch {
                done.countDown()
                check(step != 7)
                written += step
            }
        }
        assertTrue(done.await(30, TimeUnit.SECONDS))
        val last = CountDownLatch(1)
        ChoiceWrites.launch { last.countDown() }
        assertTrue(last.await(30, TimeUnit.SECONDS))
        assertEquals((0 until 500) - 7, written.toList())
    }

    // ── Damaged bundle ────────────────────────────────────────────────────────

    @Test
    fun aMushafPageThatCannotBeReadIsReported() = withSession { session ->
        var reports = 0
        fun repository(read: () -> PageLayout?) = RustBayaanRepository(
            nativeEngine = object : BayaanNativeEngine by session.nativeEngine {
                override fun getMushafPage(pageNumber: Int, script: MushafScript, rewayah: RewayahId) = read()
            },
            onMushafPageUnreadable = { reports++ },
        )
        val page = session.repository.getMushafPage(2, MushafScript.entries.first(), RewayahId.HAFS)
        repository { page }.use { it.getMushafPage(2, page.script, RewayahId.HAFS) }
        assertEquals(0, reports)

        repository { null }.use { assertTrue(it.getMushafPage(2, page.script, RewayahId.HAFS).lines.isEmpty()) }
        assertEquals(1, reports)
        repository { throw BayaanException.DatabaseNotOpen("dk") }.use { repo ->
            assertTrue(runCatching { repo.getMushafPage(2, page.script, RewayahId.HAFS) }.isFailure)
        }
        assertEquals(2, reports)
    }
    // @ai-end

    // ── Stream choice ─────────────────────────────────────────────────────────

    @Test
    fun surahTrackWithoutRewayahUsesTheHafsRecitationThatHasTheSurah() = withSession { session ->
        val repo = session.repository
        // Mishary's first catalogue rewayah is Al-Duri from al-Kisa'i, with surah 12 but not 18.
        for (surah in listOf(12, 18, 67)) {
            val track = repo.buildSurahTrack(surah, BUILT_IN_DEFAULT_RECITER_ID)
            assertEquals("surah $surah", MISHARY_HAFS, track.rewayahId)
            assertTrue(track.url.startsWith("https://"))
        }
        assertEquals(ABDULBASIT_HAFS, repo.buildSurahTrack(2, ABDULBASIT).rewayahId)
    }

    @Test
    fun requestedAndSavedRewayahWinOnlyWhenTheyHaveTheSurah() = withSession { session ->
        val repo = session.repository
        assertEquals(ABDULBASIT_WARSH, repo.buildSurahTrack(2, ABDULBASIT, ABDULBASIT_WARSH).rewayahId)
        assertEquals(MISHARY_KISAI, repo.buildSurahTrack(12, BUILT_IN_DEFAULT_RECITER_ID, MISHARY_KISAI).rewayahId)
        assertEquals(MISHARY_HAFS, repo.buildSurahTrack(18, BUILT_IN_DEFAULT_RECITER_ID, MISHARY_KISAI).rewayahId)

        repo.setPreference("reciter_pref:$ABDULBASIT", ABDULBASIT_WARSH)
        assertEquals(ABDULBASIT_WARSH, repo.buildSurahTrack(2, ABDULBASIT).rewayahId)
        repo.setPreference("reciter_pref:$BUILT_IN_DEFAULT_RECITER_ID", MISHARY_KISAI)
        assertEquals(MISHARY_HAFS, repo.buildSurahTrack(18, BUILT_IN_DEFAULT_RECITER_ID).rewayahId)
    }

    @Test
    fun surahTheReciterNeverRecordedGivesNoUrl() = withSession { session ->
        val repo = session.repository
        val (reciter, missing) = repo.getReciters().firstNotNullOf { reciter ->
            (1..114).firstOrNull { reciter.rewayat.isNotEmpty() && reciter.streamForSurah(it) == null }
                ?.let { reciter to it }
        }
        assertEquals("", repo.buildSurahTrack(missing, reciter.id).url)
        assertEquals("", repo.buildSurahTrack(missing, reciter.id, reciter.rewayat.first().id).url)
    }

    @Test
    fun aReciterWhoLeftTheCatalogueIsNotNamedByTheirId() = withSession { session ->
        assertEquals("Reciter", session.repository.buildSurahTrack(1, "0f0f-gone").artist)
    }

    @Test
    fun surahTrackClaimsNoVerse() = withSession { session ->
        assertNull(session.repository.buildSurahTrack(36, BUILT_IN_DEFAULT_RECITER_ID).ayah)
    }

    @Test
    fun recitationsSayWhetherTheyHaveVerseTimings() = withSession { session ->
        // The bundled catalogue has no timings; only the downloaded one does.
        session.nativeEngine.engine.loadRecitersJson(
            """[{
                "id": "rec-timed", "name": "Timed Reciter", "slug": "timed-reciter",
                "rewayat": [{
                    "id": "rw-timed", "name": "Hafs A'n Assem", "style": "Murattal",
                    "server": "https://cdn.example.com/timed",
                    "surah_total": 2, "surah_list": [1, 2],
                    "has_timestamps": true, "timestamps_surah_list": [2]
                }]
            }]""",
        )
        val timed = session.nativeEngine.engine.listRecitersSortedByName(false)
            .flatMap { it.rewayat }
            .filter { it.hasTimestamps }
            .associate { stream -> stream.id to stream.timestampsSurahList.map { it.toInt() } }
        assertEquals(mapOf("rw-timed" to listOf(2)), timed.filterKeys { it == "rw-timed" })
        assertEquals(
            timed,
            session.repository.getReciters()
                .flatMap { it.rewayat }
                .filter { it.hasTimestamps }
                .associate { it.id to it.timestampsSurahList },
        )
    }

    // ── Default reciter ───────────────────────────────────────────────────────

    @Test
    fun defaultReciterIsMisharyUntilOneIsPicked() = withSession { session ->
        val repo = session.repository
        assertEquals(BUILT_IN_DEFAULT_RECITER_ID, repo.observePreferences().value.reciterId)
        assertTrue(repo.buildSurahTrack(36, "").url.isNotBlank())

        repo.updatePreferences { it.copy(hapticsEnabled = !it.hapticsEnabled) }
        assertNull(session.nativeEngine.engine.getAppSettings().defaultReciterId)

        repo.updateAppSettings(appSettingsPatch(setDefaultReciter = true, defaultReciterId = ABDULBASIT))
        assertEquals(ABDULBASIT, repo.observePreferences().value.reciterId)
        assertEquals(ABDULBASIT, repo.buildSurahTrack(36, "").reciterId)
    }

    @Test
    fun aPickThatLeftTheCatalogueFallsBackButOtherUnknownIdsDoNot() = withSession { session ->
        val repo = session.repository
        repo.updateAppSettings(appSettingsPatch(setDefaultReciter = true, defaultReciterId = "gone"))
        assertEquals(BUILT_IN_DEFAULT_RECITER_ID, repo.buildSurahTrack(36, "gone").reciterId)
        assertEquals("", repo.buildSurahTrack(36, "someone-else").url)
        assertEquals(
            BUILT_IN_DEFAULT_RECITER_ID,
            resolveDefaultReciter(session.nativeEngine.engine, "gone")?.id,
        )
    }

    // ── Downloads ─────────────────────────────────────────────────────────────

    private fun StagedRustSession.addDownload(rewayatId: String, storedPath: String, fileName: String) {
        File(documentsDir, fileName).writeBytes(ByteArray(16) { 1 })
        nativeEngine.engine.upsertDownloadedSurah(
            FfiDownloadedSurah(
                reciterId = ABDULBASIT,
                rewayatId = rewayatId,
                surahNumber = 2u.toUShort(),
                localPath = storedPath,
                fileSizeBytes = 16uL,
                downloadedAtMs = 1L,
            ),
        )
    }

    @Test
    fun downloadWithoutRewayahServesOnlyTheFirstCatalogueRewayah() = withSession { session ->
        val name = "002_$ABDULBASIT.mp3"
        session.addDownload(rewayatId = "", storedPath = name, fileName = name)
        val file = File(session.documentsDir, name).absolutePath
        val repo = session.repository
        assertEquals(file, repo.resolveLocalSurahPath(ABDULBASIT, ABDULBASIT_WARSH, 2))
        assertEquals(file, repo.resolveLocalSurahPath(ABDULBASIT, null, 2))
        assertNull(repo.resolveLocalSurahPath(ABDULBASIT, ABDULBASIT_HAFS, 2))
        assertNull(repo.resolveLocalSurahPath(ABDULBASIT, ABDULBASIT_WARSH, 3))
    }

    @Test
    fun fileWithoutADownloadRecordIsNotPlayed() = withSession { session ->
        File(session.documentsDir, "002_${ABDULBASIT}_$ABDULBASIT_HAFS.mp3").writeBytes(ByteArray(16))
        assertNull(session.repository.resolveLocalSurahPath(ABDULBASIT, ABDULBASIT_HAFS, 2))
    }

    @Test
    fun recordedFileNameWinsOverTheExpectedOne() = withSession { session ->
        val name = "002_old-reciter-id_$ABDULBASIT_HAFS.mp3"
        session.addDownload(
            rewayatId = ABDULBASIT_HAFS,
            storedPath = "file:///data/old/files/$name",
            fileName = name,
        )
        assertEquals(
            File(session.documentsDir, name).absolutePath,
            session.repository.resolveLocalSurahPath(ABDULBASIT, ABDULBASIT_HAFS, 2),
        )
    }

    // ── Annotations ───────────────────────────────────────────────────────────

    @Test
    fun annotationsKeepTheRewayahBeingRead() = withSession { session ->
        val repo = session.repository
        val engine = session.nativeEngine.engine
        repo.updateAppSettings(appSettingsPatch(rewayah = FfiRewayahId.WARSH))
        val verse = VerseKey(2, 100)
        repo.toggleBookmark(verse, pageNumber = 15)
        repo.setHighlight(verse, "#FFF3B0")
        repo.saveNote(verse, "note")
        assertEquals(FfiRewayahId.WARSH, engine.listFlatBookmarks().single().rewayahId)
        assertEquals(FfiRewayahId.WARSH, engine.listAnnotatedHighlights().single().rewayahId)
        assertEquals(FfiRewayahId.WARSH, engine.listMultiVerseNotes().single().rewayahId)

        repo.toggleBookmark(VerseKey(3, 1), pageNumber = 50, rewayah = RewayahId.QALUN)
        assertEquals(
            FfiRewayahId.QALUN,
            engine.listFlatBookmarks().single { it.verseKey == "3:1" }.rewayahId,
        )
    }

    @Test
    fun recolouringKeepsOneHighlightPerVerse() = withSession { session ->
        val repo = session.repository
        val engine = session.nativeEngine.engine
        engine.upsertAnnotatedHighlight(
            FfiAnnotatedHighlight(
                id = "rn-id",
                verseKey = "2:255",
                surahNumber = 2u.toUShort(),
                ayahNumber = 255u.toUShort(),
                color = FfiHighlightColor.PURPLE,
                pageNumber = null,
                rewayahId = FfiRewayahId.HAFS,
                createdAtMs = 5L,
                updatedAtMs = 5L,
            ),
        )
        val saved = repo.setHighlight(VerseKey(2, 255), "#FFF3B0")
        assertEquals("rn-id", saved?.id)
        assertEquals(5L, saved?.createdAtMs)
        assertEquals(listOf("#FFF3B0"), repo.observeHighlights().first().map { it.colorHex })

        // A duplicate left behind by an earlier version goes with the next colour change.
        engine.upsertHighlight(
            FfiVerseHighlight(
                id = "hl_2_255",
                verseKey = FfiVerseKey(surah = 2u.toUShort(), ayah = 255u.toUShort()),
                wordFrom = null,
                wordTo = null,
                colorHex = "#D4B0FF",
                createdAtMs = 6L,
                updatedAtMs = 6L,
            ),
            null,
        )
        repo.setHighlight(VerseKey(2, 255), "#B8F0C0")
        assertEquals(listOf("#B8F0C0"), repo.observeHighlights().first().map { it.colorHex })
    }

    @Test
    fun recolouringReplacesAHighlightOnAPartOfTheVerse() = withSession { session ->
        val engine = session.nativeEngine.engine
        for ((anchor, ayah) in listOf("1:7:5" to 7, "1:6" to 6)) {
            engine.upsertAnnotatedHighlight(
                FfiAnnotatedHighlight(
                    id = "row-$anchor",
                    verseKey = anchor,
                    surahNumber = 1u.toUShort(),
                    ayahNumber = ayah.toUShort(),
                    color = FfiHighlightColor.PURPLE,
                    pageNumber = null,
                    rewayahId = FfiRewayahId.WARSH,
                    createdAtMs = 5L,
                    updatedAtMs = 5L,
                ),
            )
        }
        session.repository.setHighlight(VerseKey(1, 7), "#FFF3B0")
        assertEquals(
            setOf(VerseKey(1, 7) to "#FFF3B0", VerseKey(1, 6) to "#D4B0FF"),
            session.repository.observeHighlights().first().map { it.verseKey to it.colorHex }.toSet(),
        )
    }

    @Test
    fun editingANoteKeepsItsVersesAndRewayah() = withSession { session ->
        val engine = session.nativeEngine.engine
        val original = FfiMultiVerseNote(
            id = "range-note",
            verseKey = "2:3",
            surahNumber = 2u.toUShort(),
            ayahNumber = 3u.toUShort(),
            content = "before",
            verseKeys = listOf("2:3", "2:4", "2:5"),
            tags = listOf("tag"),
            rewayahId = FfiRewayahId.WARSH,
            createdAtMs = 5L,
            updatedAtMs = 5L,
        )
        engine.addMultiVerseNote(original)
        session.repository.saveNote(VerseKey(2, 4), "after")
        val edited = engine.listMultiVerseNotes().single()
        assertEquals(original.copy(content = "after", updatedAtMs = edited.updatedAtMs), edited)
    }

    private fun StagedRustSession.addBookmarkRow(anchor: String, ayah: Int) {
        nativeEngine.engine.addFlatBookmark(
            FfiFlatBookmark(
                id = "row-$anchor",
                verseKey = anchor,
                surahNumber = 1u.toUShort(),
                ayahNumber = ayah.toUShort(),
                pageNumber = 1u.toUShort(),
                label = null,
                rewayahId = FfiRewayahId.WARSH,
                createdAtMs = 1L,
                updatedAtMs = 1L,
            ),
        )
    }

    @Test
    fun aBookmarkOnAPartOfAVerseCanBeRemoved() = withSession { session ->
        val engine = session.nativeEngine.engine
        session.addBookmarkRow("1:7:1", ayah = 7)
        session.addBookmarkRow("1:7:5", ayah = 7)
        session.addBookmarkRow("1:6", ayah = 6)

        assertFalse(session.repository.toggleBookmark(VerseKey(1, 7), pageNumber = 1))
        assertEquals(listOf("1:6"), engine.listFlatBookmarks().map { it.verseKey })
        assertEquals(listOf(VerseKey(1, 6)), session.repository.observeBookmarks().first().map { it.verseKey })
    }

    @Test
    fun partsOfOneHafsVerseKeepTheirOwnAnnotations() = withSession { session ->
        val repo = session.repository
        val engine = session.nativeEngine.engine
        val verse = VerseKey(1, 7)

        assertTrue(repo.toggleBookmark(verse, 1, rewayah = RewayahId.WARSH, anchor = "1:7"))
        assertTrue(repo.toggleBookmark(verse, 1, rewayah = RewayahId.WARSH, anchor = "1:7:5"))
        assertFalse(repo.toggleBookmark(verse, 1, rewayah = RewayahId.WARSH, anchor = "1:7"))
        assertEquals(listOf("1:7:5"), engine.listFlatBookmarks().map { it.verseKey })

        repo.setHighlight(verse, "#FFF3B0", rewayah = RewayahId.WARSH, anchor = "1:7")
        repo.setHighlight(verse, "#D4B0FF", rewayah = RewayahId.WARSH, anchor = "1:7:5")
        assertEquals(
            setOf("#FFF3B0", "#D4B0FF"),
            repo.observeHighlights().first().map { it.colorHex }.toSet(),
        )

        val note = repo.addNote(
            listOf(verse),
            "both parts",
            rewayah = RewayahId.WARSH,
            anchors = listOf("1:7", "1:7:5"),
        )
        val saved = engine.listMultiVerseNotes().single { it.id == note?.id }
        assertEquals(listOf("1:7", "1:7:5"), saved.verseKeys)
    }

    @Test
    fun anAddedNoteCoversItsVersesAndLeavesOtherNotesAlone() = withSession { session ->
        val repo = session.repository
        val engine = session.nativeEngine.engine
        val verses = listOf(VerseKey(2, 255), VerseKey(2, 256), VerseKey(2, 257))
        val range = repo.addNote(verses, "range", rewayah = RewayahId.WARSH)
        val single = repo.addNote(listOf(VerseKey(2, 256)), "single")

        assertNotEquals(range?.id, single?.id)
        assertEquals(
            setOf("range", "single"),
            engine.multiVerseNotesForVerse("2:256").map { it.content }.toSet(),
        )
        val saved = engine.listMultiVerseNotes().single { it.id == range?.id }
        assertEquals("2:255", saved.verseKey)
        assertEquals(verses.map { it.asKeyString() }, saved.verseKeys)
        assertEquals(FfiRewayahId.WARSH, saved.rewayahId)
        assertEquals("range", repo.getNoteForVerse(VerseKey(2, 257))?.body)
    }

    @Test
    fun updatingANoteChangesOnlyThatNoteAndReportsAMissingOne() = withSession { session ->
        val repo = session.repository
        val first = requireNotNull(repo.addNote(listOf(VerseKey(2, 1)), "first", tags = listOf("tag")))
        repo.addNote(listOf(VerseKey(2, 1)), "second")

        assertEquals("changed", repo.updateNote(first.id, "changed")?.body)
        assertEquals(setOf("changed", "second"), repo.observeNotes().first().map { it.body }.toSet())
        assertEquals(
            listOf("tag"),
            session.nativeEngine.engine.listMultiVerseNotes().single { it.id == first.id }.tags,
        )
        assertNull(repo.updateNote("gone", "text"))
        assertNull(repo.addNote(emptyList(), "text"))
    }

    // @ai-start
    @Test
    fun aRangeNoteSavedWithItsKeysInATagCoversThoseVerses() = withSession { session ->
        val tags = listOf("tag", "verse_keys:2:255,2:256,2:257")
        session.repository.saveNote(VerseKey(2, 255), "range", tags = tags)
        val saved = session.nativeEngine.engine.listMultiVerseNotes().single()
        assertEquals(listOf("2:255", "2:256", "2:257"), saved.verseKeys)
        assertEquals(listOf("tag"), saved.tags)
    }

    @Test
    fun bookmarksSayWhichRewayahAndVerseUnitTheyAreOn() = withSession { session ->
        val repo = session.repository
        repo.toggleBookmark(VerseKey(1, 7), 1, rewayah = RewayahId.WARSH, anchor = "1:7:5")
        val bookmark = repo.observeBookmarks().first().single()
        assertEquals(VerseKey(1, 7), bookmark.verseKey)
        assertEquals(RewayahId.WARSH, bookmark.rewayah)
        assertEquals("1:7:5", bookmark.anchor)
    }
    // @ai-end

    // @ai-start
    @Test
    fun highlightsSayWhichRewayahAndVerseUnitTheyAreOn() = withSession { session ->
        val repo = session.repository
        repo.setHighlight(VerseKey(1, 7), "#FFF3B0", rewayah = RewayahId.WARSH, anchor = "1:7")
        val part = repo.setHighlight(VerseKey(1, 7), "#D4B0FF", rewayah = RewayahId.WARSH, anchor = "1:7:5")
        assertEquals("1:7:5", part?.anchor)
        assertEquals(RewayahId.WARSH, part?.rewayah)
        assertEquals(
            setOf(
                Triple("#FFF3B0", "1:7", RewayahId.WARSH),
                Triple("#D4B0FF", "1:7:5", RewayahId.WARSH),
            ),
            repo.observeHighlights().first().map { Triple(it.colorHex, it.anchor, it.rewayah) }.toSet(),
        )
    }

    @Test
    fun highlightingTheFirstVerseUnitKeepsTheHighlightOnALaterOne() = withSession { session ->
        val repo = session.repository
        repo.setHighlight(VerseKey(1, 7), "#D4B0FF", rewayah = RewayahId.WARSH, anchor = "1:7:5")
        repo.setHighlight(VerseKey(1, 7), "#FFF3B0", rewayah = RewayahId.WARSH, anchor = "1:7")
        assertEquals(
            setOf("1:7" to "#FFF3B0", "1:7:5" to "#D4B0FF"),
            repo.observeHighlights().first().map { it.anchor to it.colorHex }.toSet(),
        )
    }

    @Test
    fun notesSayWhichRewayahAndVerseUnitsTheyCover() = withSession { session ->
        val repo = session.repository
        val verse = VerseKey(1, 7)
        val added = requireNotNull(
            repo.addNote(
                listOf(verse),
                "both parts",
                rewayah = RewayahId.WARSH,
                anchors = listOf("1:7", "1:7:5"),
            ),
        )
        val notes = listOf(
            added,
            repo.observeNotes().first().single(),
            repo.getNotesForVerse(verse).single(),
            requireNotNull(repo.updateNote(added.id, "changed")),
        )
        for (note in notes) {
            assertEquals(RewayahId.WARSH, note.rewayah)
            assertEquals("1:7", note.anchor)
            assertEquals(listOf("1:7", "1:7:5"), note.anchors)
        }
    }

    @Test
    fun everyNoteCoveringAVerseIsListed() = withSession { session ->
        val repo = session.repository
        repo.addNote(listOf(VerseKey(2, 1), VerseKey(2, 2), VerseKey(2, 3)), "range")
        repo.addNote(listOf(VerseKey(2, 3)), "single")
        assertEquals(
            setOf("range", "single"),
            repo.getNotesForVerse(VerseKey(2, 3)).map { it.body }.toSet(),
        )
    }

    @Test
    fun surahSearchUnderstandsOtherSpellingsAndHalfTypedNames() = withSession { session ->
        val repo = session.repository
        for ((query, id) in listOf("rehman" to 55, "kahaf" to 18, "muzammil" to 73, "al waqi" to 56, "kausar" to 108)) {
            assertEquals(query, id, repo.searchSurahs(query).firstOrNull()?.id)
        }
        assertTrue(repo.searchSurahs("  ").isEmpty())
    }

    @Test
    fun reciterSearchRanksTheMatchingReciterFirst() = withSession { session ->
        val repo = session.repository
        val first = repo.rankReciterIds("sudais").firstOrNull()
        assertEquals("Abdulrahman Alsudaes", first?.let { repo.getReciter(it)?.name })
        assertTrue(repo.rankReciterIds("").isEmpty())
    }
    // @ai-end

    // ── Reading position & hizb pages ─────────────────────────────────────────

    @Test
    fun lastReadPageRemembersTheOpenedSurahWhileOnThatPage() = withSession { session ->
        val repo = session.repository
        val engine = session.nativeEngine.engine
        fun savedSurahs() = listOf(
            engine.getMushafSessionState()?.lastVerseKey?.surah?.toInt(),
            engine.getReadingProgress("default")?.lastVerseKey?.surah?.toInt(),
        )

        repo.setLastReadPage(604, surahId = 112)
        assertEquals(listOf(112, 112), savedSurahs())
        repo.setLastReadPage(604)
        assertEquals(listOf(112, 112), savedSurahs())
        repo.setLastReadPage(603)
        assertEquals(listOf(null, null), savedSurahs())
        repo.setLastReadPage(604)
        assertEquals(listOf(null, null), savedSurahs())
    }

    @Test
    fun hizbSearchOpensThePageTheHizbStartsOn() = withSession { session ->
        val expected = mapOf(1 to 1, 2 to 11, 4 to 32, 10 to 92, 30 to 292, 32 to 312, 59 to 582, 60 to 591)
        for ((hizb, page) in expected) {
            assertEquals(
                "hizb $hizb",
                SearchJumpTarget.Page(page),
                session.repository.parseSearchJump("hizb $hizb", MushafScript.MADANI_1421),
            )
        }
    }

    @Test
    fun startupMetadataNeverAsksForIndoPakPages() = withSession { session ->
        val scripts = mutableSetOf<MushafScript>()
        val recording = object : BayaanNativeEngine by session.nativeEngine {
            override fun getPageForJuz(juzNumber: Int, script: MushafScript): Int {
                scripts += script
                return session.nativeEngine.getPageForJuz(juzNumber, script)
            }
        }
        val cache = RustQuranMetadata::class.java.getDeclaredField("cached").apply { isAccessible = true }
        val previous = cache.get(null)
        cache.set(null, null)
        try {
            RustQuranMetadata.hydrate(recording)
        } finally {
            cache.set(null, previous)
        }
        assertEquals(setOf(MushafScript.MADANI_1421), scripts)
    }

    // ── Cancellation & saved choices ──────────────────────────────────────────

    @Test
    fun cancellingASearchReachesTheRunningRustCall() = withSession { session ->
        val entered = CountDownLatch(1)
        val sawCancel = AtomicBoolean(false)
        val blocking = object : BayaanNativeEngine by session.nativeEngine {
            override fun searchQuran(
                query: String,
                limit: Int,
                offset: Int,
                cancel: FfiCancellationToken?,
            ): List<SearchHit> {
                entered.countDown()
                val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
                while (cancel?.isCancelled() == false && System.nanoTime() < deadline) Thread.sleep(5)
                sawCancel.set(cancel?.isCancelled() == true)
                return emptyList()
            }
        }
        RustBayaanRepository(nativeEngine = blocking, ioDispatcher = Dispatchers.IO).use { repo ->
            coroutineScope {
                val search = launch(Dispatchers.Default) { repo.searchQuran("rahman", 10, 0) }
                assertTrue(entered.await(5, TimeUnit.SECONDS))
                search.cancelAndJoin()
            }
        }
        assertTrue(sawCancel.get())
    }

    @Test
    fun followAlongChoiceIsStillThereAtTheNextStart() = withSession { session ->
        fun atNextStart() = RustBayaanRepository(
            nativeEngine = session.nativeEngine,
            ioDispatcher = Dispatchers.Unconfined,
        ).use { it.observePreferences().value.followAlongEnabled }

        assertTrue(atNextStart())
        session.repository.updatePreferences { it.copy(followAlongEnabled = false) }
        assertFalse(session.repository.observePreferences().value.followAlongEnabled)
        assertFalse(atNextStart())
        session.repository.updatePreferences { it.copy(followAlongEnabled = true) }
        assertTrue(atNextStart())

        session.repository.setPreference(
            "follow-along-store",
            """{"state":{"followAlongEnabled":false},"version":0}""",
        )
        assertFalse(session.repository.observePreferences().value.followAlongEnabled)
    }

    @Test
    fun followAlongPreferenceIgnoresAnythingUnusable() {
        assertEquals(true, parseFollowAlongPreference("""{"state":{"followAlongEnabled":true},"version":0}"""))
        assertEquals(false, parseFollowAlongPreference("""{"state":{"followAlongEnabled":false},"version":1}"""))
        for (raw in listOf(null, "", "{", "[]", """{"state":{"preferredMode":"mushaf"},"version":0}""")) {
            assertNull("raw=$raw", parseFollowAlongPreference(raw))
        }
    }

    // ── Editions, reading aids & upload progress ──────────────────────────────

    @Test
    fun editionPickersListInstalledEditionsOnly() = withSession { session ->
        val engine = session.nativeEngine.engine
        val translations = session.repository.getAvailableTranslations().map { it.identifier }
        val tafaseer = session.repository.getAvailableTafaseer().map { it.identifier }
        assertTrue(translations.containsAll(listOf("saheeh", "clear-quran")))
        assertTrue("169" in tafaseer)
        val missing = engine.listTranslationCatalog(null).first { it.installState == FfiEditionInstallState.AVAILABLE }
        assertFalse(missing.identifier in translations)
        val missingTafseer = engine.listTafseerCatalog(null).first { it.installState == FfiEditionInstallState.AVAILABLE }
        assertFalse(missingTafseer.identifier in tafaseer)
    }

    @Test
    fun readingAidsFollowTheInterfaceLanguage() = withSession { session ->
        val repo = session.repository
        assertTrue(repo.observeReadingAids().value.showTranslation)
        repo.updateReadingAids(FfiReadingAidsPatch(showTransliteration = true))
        assertTrue(repo.observeReadingAids().value.showTransliteration)

        repo.updatePreferences { it.copy(language = LanguageCode.AR) }
        assertFalse(repo.observeReadingAids().value.showTranslation)
        assertFalse(repo.observeReadingAids().value.wbwShowTranslation)
        assertFalse(repo.observeReadingAids().value.showTransliteration)

        repo.updatePreferences { it.copy(language = LanguageCode.EN) }
        assertTrue(repo.observeReadingAids().value.showTransliteration)
    }

    @Test
    fun uploadProgressIsSavedOnTheUploadsOwnEntry() = withSession { session ->
        val repo = session.repository
        val engine = session.nativeEngine.engine
        repo.updateUploadListeningPosition("u1", 1_000L, 2_000L)
        assertTrue(engine.listListeningHistory(10u).isEmpty())

        repo.recordListeningHistory(
            FfiListeningHistoryEntry(
                id = "upload-u1",
                reciterId = "upload",
                rewayatId = null,
                surahNumber = null,
                positionMs = 0uL,
                durationMs = 0uL,
                isUserUpload = true,
                userRecitationId = "u1",
                titleOverride = "Title",
                artistOverride = null,
                playCount = 1u,
                updatedAtMs = 7L,
            ),
        )
        repo.updateUploadListeningPosition("u1", 2_400_000L, 3_600_000L)
        val entry = engine.listListeningHistory(10u).single()
        assertEquals(2_400_000uL, entry.positionMs)
        assertEquals(3_600_000uL, entry.durationMs)
        assertEquals(1u, entry.playCount)
        assertEquals(7L, entry.updatedAtMs)
        assertTrue(entry.isUserUpload)
    }

    private companion object {
        const val MISHARY_KISAI = "88109f4e-81e8-40fe-9b1e-662f7fc82663"
        const val MISHARY_HAFS = "5af2e1f8-8da2-47b1-adb4-ac0f2e33c246"
        const val ABDULBASIT = "2821b3d7-ef99-49b2-9f45-bac57f8c3235"
        const val ABDULBASIT_WARSH = "ced5500e-c3c6-4082-8e47-52190b45e711"
        const val ABDULBASIT_HAFS = "bb419980-eb6d-4c83-bf30-21303d417e9b"
    }
}
