// @ai-generated
package com.bayaan.nativeapp.ui.study

import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.ui.mushaf.EngineUnitMarksSource
import com.bayaan.nativeapp.ui.mushaf.MushafUnitMarksSource
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What the verse sheet acts on while its screens page, fail or are left before they loaded. */
class VerseSheetStateTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private fun withRepository(
        name: String,
        seedTranslations: Boolean = false,
        block: suspend TestScope.(StagedRustSession) -> Unit,
    ) = runTest(timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            seedSampleTranslationsAndTafseer = seedTranslations,
        ).use { block(it) }
    }

    private fun controller(
        repository: BayaanRepository,
        keys: List<VerseKey>,
        rewayah: RewayahId = RewayahId.HAFS,
        unitKeys: List<String> = emptyList(),
        marks: MushafUnitMarksSource? = null,
    ) = VerseStudyStateController(
        initialVerseKey = keys.first(),
        initialSelectionVerseKeys = keys,
        initialUnitKeys = unitKeys,
        initialRewayah = rewayah,
        repository = repository,
        unitMarksSource = marks,
    )

    // @ai-start
    @Test
    fun anOpenSheetReadsFilesThatArriveLater() = withRepository("late_files") { session ->
        val real = RustVerseStudyGateway(session.repository)
        var isThere = false
        val gateway = object : VerseStudyGateway by real {
            override suspend fun getWordStudyWordsTab(
                verseKey: VerseKey,
                language: LanguageCode,
                cancel: FfiCancellationToken?,
            ): WordStudyWordsTabData {
                val tab = real.getWordStudyWordsTab(verseKey, language, cancel)
                return if (isThere) tab else tab.copy(irabWords = emptyList())
            }
        }
        val sheet = VerseStudyStateController(
            initialVerseKey = VerseKey(2, 255),
            initialSelectionVerseKeys = listOf(VerseKey(2, 255)),
            initialRewayah = RewayahId.HAFS,
            repository = session.repository,
            gateway = gateway,
        )
        sheet.loadForVerse()
        sheet.openScreen(VerseSheetScreen.WORD_STUDY)
        sheet.ensureWordStudyWordsLoaded()
        assertEquals(0, sheet.state.value.wordStudy?.irabWords?.size)
        sheet.selectWord(3)

        isThere = true
        sheet.reloadForNewFiles()
        assertTrue(sheet.state.value.wordStudy?.irabWords.orEmpty().isNotEmpty())
        assertEquals("the reader stays at the chosen word", 3, sheet.state.value.selectedWordPosition)
        sheet.close()
    }

    // @ai-start
    @Test
    fun anOpenSheetListsEditionsThatArriveLater() = withRepository("late_editions", seedTranslations = true) { session ->
        val real = RustVerseStudyGateway(session.repository)
        var isThere = false
        val gateway = object : VerseStudyGateway by real {
            override suspend fun getAvailableTranslations(cancel: FfiCancellationToken?) =
                real.getAvailableTranslations(cancel).let { if (isThere) it else it.take(1) }

            override suspend fun getAvailableTafaseer(cancel: FfiCancellationToken?) =
                real.getAvailableTafaseer(cancel).let { all ->
                    if (isThere) all + all.first().copy(identifier = "late") else all
                }
        }
        val sheet = VerseStudyStateController(
            initialVerseKey = VerseKey(2, 255),
            initialSelectionVerseKeys = listOf(VerseKey(2, 255)),
            initialRewayah = RewayahId.HAFS,
            repository = session.repository,
            gateway = gateway,
        )
        sheet.loadForVerse()
        sheet.openScreen(VerseSheetScreen.TAFSEER)
        sheet.ensureTafseerLoaded()
        sheet.openScreen(VerseSheetScreen.TRANSLATION)
        sheet.ensureTranslationsLoaded()
        assertEquals(1, sheet.state.value.availableTranslations.size)

        isThere = true
        sheet.reloadForNewFiles()
        assertEquals(real.getAvailableTranslations(null), sheet.state.value.availableTranslations)
        assertTrue(sheet.state.value.availableTranslations.size > 1)
        assertTrue("the old list stays until the page is opened", sheet.state.value.availableTafaseer.isNotEmpty())
        sheet.openScreen(VerseSheetScreen.TAFSEER)
        sheet.ensureTafseerLoaded()
        assertTrue(sheet.state.value.availableTafaseer.any { it.identifier == "late" })
        sheet.close()
    }

    @Test
    fun aHighlightThatCouldNotBeStoredIsReported() = withRepository("highlight_failed") { session ->
        var failing = false
        val repository = object : BayaanRepository by session.repository {
            override suspend fun setHighlight(
                verseKey: VerseKey,
                colorHex: String,
                wordFrom: Int?,
                wordTo: Int?,
                rewayah: RewayahId?,
                anchor: String?,
            ): VerseHighlight? = if (failing && verseKey == VerseKey(2, 6)) {
                null
            } else {
                session.repository.setHighlight(verseKey, colorHex, wordFrom, wordTo, rewayah, anchor)
            }
        }
        val sheet = controller(repository, listOf(VerseKey(2, 5), VerseKey(2, 6)))
        sheet.loadForVerse()
        assertTrue(sheet.setHighlightColor("#FFD54F"))
        val shown = sheet.state.value.activeHighlight
        assertNotNull(shown)

        failing = true
        assertFalse(sheet.setHighlightColor("#B8F0C0"))
        sheet.close()

        val nothingStored = controller(
            object : BayaanRepository by session.repository {
                override suspend fun setHighlight(
                    verseKey: VerseKey,
                    colorHex: String,
                    wordFrom: Int?,
                    wordTo: Int?,
                    rewayah: RewayahId?,
                    anchor: String?,
                ): VerseHighlight? = null
            },
            listOf(VerseKey(2, 5)),
        )
        nothingStored.loadForVerse()
        val before = nothingStored.state.value.activeHighlight
        assertNotNull(before)
        assertFalse(nothingStored.setHighlightColor("#B8F0C0"))
        // The mark that is still stored stays shown.
        assertEquals(before, nothingStored.state.value.activeHighlight)
        nothingStored.close()
    }
    // @ai-end

    @Test
    fun pagingNeverChangesWhatTheMenuActsOn() = withRepository("paging") { session ->
        val selection = listOf(VerseKey(2, 255), VerseKey(2, 256))
        val sheet = controller(session.repository, selection)
        sheet.loadForVerse()
        val text = sheet.state.value.copyArabicText
        sheet.openScreen(VerseSheetScreen.TRANSLATION)
        sheet.stepToAdjacentVerse(1)
        sheet.stepToAdjacentVerse(1)
        assertEquals("2:257", sheet.state.value.rangeLabel)
        assertTrue(sheet.navigateBack())

        val menu = sheet.state.value
        assertEquals(VerseSheetScreen.MENU, menu.activeScreen)
        assertEquals(selection, menu.effectiveSelectionKeys)
        assertEquals(text, menu.copyArabicText)
        assertFalse(menu.isLoadingHub)
        sheet.toggleBookmark(pageNumber = 42)
        assertEquals(
            selection.toSet(),
            session.repository.observeBookmarks().first().map { it.verseKey }.toSet(),
        )
        sheet.close()
    }

    @Test
    fun aPageLeftBeforeItsHubLoadedLoadsTheMenuAgain() = withRepository("early") { session ->
        val sheet = controller(session.repository, listOf(VerseKey(2, 5)))
        sheet.openScreen(VerseSheetScreen.TAFSEER)
        sheet.stepToAdjacentVerse(1)
        sheet.navigateBack()
        assertFalse(sheet.state.value.annotationsHydrated)
        sheet.loadActiveScreenIfNeeded()
        assertTrue(sheet.state.value.annotationsHydrated)
        assertEquals("2:5", sheet.state.value.rangeLabel)
        assertTrue(sheet.state.value.copyArabicText.endsWith("\u06DD٥"))
        sheet.close()
    }

    @Test
    fun copyingAcrossSurahsCitesBothEnds() = withRepository("across") { session ->
        val sheet = controller(session.repository, listOf(VerseKey(2, 286), VerseKey(3, 1)))
        sheet.loadForVerse()
        assertTrue(sheet.formatForClipboard().endsWith("Quran 2:286 - 3:1"))
        sheet.close()
    }

    @Test
    fun wordStudyStepsThroughEveryVerseOfTheSelection() = withRepository("steps") { session ->
        val joined = controller(
            session.repository,
            listOf(VerseKey(2, 1), VerseKey(2, 2)),
            RewayahId.WARSH,
            listOf("2:1"),
        )
        joined.loadForVerse()
        joined.openScreen(VerseSheetScreen.WORD_STUDY)
        joined.ensureWordStudyWordsLoaded()
        assertEquals(8, joined.state.value.wordSequence.size)
        assertEquals(0, joined.state.value.wordIndex)
        joined.stepWord(1)
        assertEquals(VerseKey(2, 2), joined.state.value.activeWordVerse)
        assertEquals(1, joined.state.value.wordIndex)
        joined.stepWord(-1)
        assertEquals(VerseKey(2, 1), joined.state.value.activeWordVerse)
        assertEquals(0, joined.state.value.wordIndex)
        joined.close()

        // Warsh 1:6 is the first four words of Hafs 1:7, and Warsh 1:7 the rest.
        for ((unit, words) in listOf("1:6" to (1..4), "1:7" to (5..9))) {
            val part = controller(session.repository, listOf(VerseKey(1, 7)), RewayahId.WARSH, listOf(unit))
            part.loadForVerse()
            part.openScreen(VerseSheetScreen.WORD_STUDY)
            part.ensureWordStudyWordsLoaded()
            assertEquals(words.toList(), part.state.value.orderedWordPositions)
            assertEquals(words.first, part.state.value.selectedWordPosition)
            part.close()
        }
    }

    @Test
    fun theOpenWordIsKnownWhileTheNextVerseLoads() = withRepository("steps_loading") { session ->
        val entered = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        val real = RustVerseStudyGateway(session.repository)
        val gateway = object : VerseStudyGateway by real {
            override suspend fun getWordStudyWordsTab(
                verseKey: VerseKey,
                language: LanguageCode,
                cancel: FfiCancellationToken?,
            ): WordStudyWordsTabData {
                if (verseKey == VerseKey(2, 256)) {
                    entered.complete(Unit)
                    release.await()
                }
                return real.getWordStudyWordsTab(verseKey, language, cancel)
            }
        }
        val sheet = VerseStudyStateController(
            initialVerseKey = VerseKey(2, 255),
            initialSelectionVerseKeys = listOf(VerseKey(2, 255), VerseKey(2, 256)),
            initialRewayah = RewayahId.HAFS,
            repository = session.repository,
            gateway = gateway,
        )
        sheet.loadForVerse()
        sheet.openScreen(VerseSheetScreen.WORD_STUDY)
        sheet.ensureWordStudyWordsLoaded()
        val sequence = sheet.state.value.wordSequence
        val firstOfNext = sequence.indexOfFirst { it.first == VerseKey(2, 256) }
        assertTrue(firstOfNext > 1)
        sheet.selectWord(sequence[firstOfNext - 1].second)

        val step = launch(start = CoroutineStart.UNDISPATCHED) { sheet.stepWord(1) }
        entered.await()
        assertEquals(sequence, sheet.state.value.wordSequence)
        assertEquals(firstOfNext, sheet.state.value.wordIndex)
        sheet.stepWord(1)
        assertEquals(VerseKey(2, 256), sheet.state.value.activeWordVerse)
        assertEquals(firstOfNext + 1, sheet.state.value.wordIndex)

        release.complete(Unit)
        step.join()
        assertEquals(sequence, sheet.state.value.wordSequence)
        assertEquals(firstOfNext + 1, sheet.state.value.wordIndex)
        sheet.close()
    }

    @Test
    fun wordStudyOpensFreshAndRootSearchReturnsWhereItWasOpened() = withRepository("fresh") { session ->
        val sheet = controller(session.repository, listOf(VerseKey(2, 2)))
        sheet.loadForVerse()
        sheet.openScreen(VerseSheetScreen.WORD_STUDY)
        sheet.ensureWordStudyWordsLoaded()
        sheet.selectWord(5)
        sheet.selectWordStudyTab(WordStudyInternalTab.BOOKS)
        sheet.navigateBack()
        sheet.openScreen(VerseSheetScreen.WORD_STUDY)
        assertEquals(1, sheet.state.value.selectedWordPosition)
        assertEquals(WordStudyInternalTab.WORDS, sheet.state.value.wordStudyTab)
        sheet.navigateBack()

        sheet.openScreen(VerseSheetScreen.WORD_BY_WORD)
        sheet.selectWord(6)
        sheet.openRootSearch("هدي")
        sheet.navigateBack()
        assertEquals(VerseSheetScreen.WORD_BY_WORD, sheet.state.value.activeScreen)
        assertEquals(6, sheet.state.value.selectedWordPosition)
        sheet.close()
    }

    @Test
    fun aDatabaseErrorShowsAFailureThatCanBeRetried() = withRepository("db_error") { session ->
        var broken = true
        val repository = object : BayaanRepository by session.repository {
            override suspend fun wbwForVerse(verseKey: VerseKey, language: LanguageCode?): List<WbwWord> {
                check(!broken) { "database disk image is malformed" }
                return session.repository.wbwForVerse(verseKey, language)
            }
        }
        val sheet = controller(repository, listOf(VerseKey(2, 2)))
        sheet.ensureWbwLoaded()
        assertTrue(sheet.state.value.wordsLoadFailed)
        assertFalse(sheet.state.value.wbwLoaded || sheet.state.value.isLoadingWbw)
        broken = false
        sheet.ensureWbwLoaded(force = true)
        assertFalse(sheet.state.value.wordsLoadFailed)
        assertTrue(sheet.state.value.wbwLoaded)
        sheet.close()
    }

    @Test
    fun aLoadLeftBehindDoesNotBlockTheNextOne() = withRepository("left_behind") { session ->
        val entered = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        var calls = 0
        val real = RustVerseStudyGateway(session.repository)
        val gateway = object : VerseStudyGateway by real {
            override suspend fun getRasmForVerse(
                verseKey: VerseKey,
                cancel: FfiCancellationToken?,
            ): List<RasmNote> = if (calls++ == 0) {
                entered.complete(Unit)
                // A native call goes on after its coroutine is cancelled.
                withContext(NonCancellable) { release.await() }
                emptyList()
            } else {
                real.getRasmForVerse(verseKey, cancel)
            }
        }
        val sheet = VerseStudyStateController(
            initialVerseKey = VerseKey(2, 3),
            initialRewayah = RewayahId.HAFS,
            repository = session.repository,
            gateway = gateway,
        )
        val left = launch(start = CoroutineStart.UNDISPATCHED) { sheet.ensureRasmLoaded() }
        entered.await()
        left.cancel()
        sheet.ensureRasmLoaded()
        assertTrue(sheet.state.value.rasmLoaded)
        release.complete(Unit)
        left.join()
        assertTrue(sheet.state.value.wordStudy?.rasmNotes.orEmpty().isNotEmpty())
        sheet.close()
    }

    @Test
    fun onlyEditionsOnTheDeviceAreOfferedAndSwitchReplacesTheFirst() =
        withRepository("installed", seedTranslations = true) { session ->
            val sheet = VerseStudyStateController(
                initialVerseKey = VerseKey(1, 1),
                initialSelectedTranslationIds = listOf("saheeh"),
                initialRewayah = RewayahId.HAFS,
                repository = session.repository,
            )
            sheet.loadForVerse()
            sheet.ensureTranslationsLoaded()
            sheet.ensureTafseerLoaded()
            val state = sheet.state.value
            assertEquals(setOf("saheeh", "clear-quran"), state.availableTranslations.map { it.identifier }.toSet())
            // Only the first surah of 16 is on the device, so it does not count as downloaded.
            assertEquals(setOf("169"), state.availableTafaseer.map { it.identifier }.toSet())
            assertEquals(listOf("saheeh"), state.translations.map { it.editionId })
            assertEquals(listOf("clear-quran"), state.otherTranslations.map { it.editionId })

            sheet.switchTranslationEdition("clear-quran")
            assertEquals(listOf("clear-quran"), sheet.state.value.selectedTranslationIds)
            assertEquals(listOf("saheeh"), sheet.state.value.otherTranslations.map { it.editionId })
            assertEquals(
                listOf("clear-quran"),
                session.repository.observeAppSettings().value.activeTranslationIds,
            )
            sheet.close()
        }

    // @ai-start
    @Test
    fun addNoteNeverWritesOverTheNotesAVerseHas() = withRepository("note") { session ->
        val verse = VerseKey(2, 6)
        val first = requireNotNull(session.repository.addNote(listOf(verse), "first"))
        var added = 0
        var isFull = false
        val repository = object : BayaanRepository by session.repository {
            override suspend fun addNote(
                verseKeys: List<VerseKey>,
                body: String,
                tags: List<String>,
                rewayah: RewayahId?,
                anchors: List<String>?,
            ): VerseNote? {
                if (isFull) return null
                added++
                return session.repository.addNote(verseKeys, body, tags, rewayah, anchors)
            }
        }
        val sheet = controller(repository, listOf(verse))
        sheet.loadForVerse()
        assertEquals("", sheet.state.value.noteDraft)
        sheet.updateNoteDraft("second")
        assertNotNull(sheet.saveNote())
        // A second tap on Save while the sheet closes.
        assertNotNull(sheet.saveNote())
        assertEquals(1, added)
        val notes = session.repository.observeNotes().first()
        assertEquals(setOf("first", "second"), notes.map { it.body }.toSet())
        assertEquals("first", notes.single { it.id == first.id }.body)

        // Nothing was stored: the draft stays for another try.
        isFull = true
        sheet.updateNoteDraft("lost?")
        assertNull(sheet.saveNote())
        assertEquals("lost?", sheet.state.value.noteDraft)
        sheet.close()
    }

    @Test
    fun theTranslationShownIsReportedAsViewed() = withRepository("viewed") { session ->
        val viewed = mutableListOf<Map<String, Any?>>()
        val events = BayaanAnalyticsEvents { event, properties ->
            if (event == "translation_viewed") viewed += properties
        }
        for (id in listOf("saheeh", "fr.hamidullah")) {
            VerseStudyStateController(
                initialVerseKey = VerseKey(1, 1),
                initialSelectedTranslationIds = listOf(id),
                repository = session.repository,
                analytics = { events },
            ).use { it.trackTranslationViewed() }
        }
        assertEquals(
            listOf(
                mapOf("translation_id" to "saheeh", "language" to "English"),
                mapOf("translation_id" to "fr.hamidullah", "language" to "fr"),
            ),
            viewed,
        )
    }
    // @ai-end

    // @ai-start
    @Test
    fun aBookmarkThatCouldNotBeStoredIsNotShownAsSaved() = withRepository("full-disk") { session ->
        val repository = object : BayaanRepository by session.repository {
            override suspend fun toggleBookmark(
                verseKey: VerseKey,
                pageNumber: Int?,
                label: String?,
                rewayah: RewayahId?,
                anchor: String?,
            ): Boolean = false
        }
        VerseStudyStateController(initialVerseKey = VerseKey(2, 255), repository = repository).use { sheet ->
            assertFalse(sheet.toggleBookmark(pageNumber = 42))
            assertFalse(sheet.state.value.isBookmarked)
        }
    }
    // @ai-end

    @Test
    fun marksAreSavedOnTheRewayahsOwnVerse() = withRepository("marks") { session ->
        val saved = mutableListOf<Triple<VerseKey, RewayahId?, String?>>()
        var noteAnchors: List<String>? = null
        val repository = object : BayaanRepository by session.repository {
            override suspend fun toggleBookmark(
                verseKey: VerseKey,
                pageNumber: Int?,
                label: String?,
                rewayah: RewayahId?,
                anchor: String?,
            ): Boolean {
                saved += Triple(verseKey, rewayah, anchor)
                return true
            }

            override suspend fun setHighlight(
                verseKey: VerseKey,
                colorHex: String,
                wordFrom: Int?,
                wordTo: Int?,
                rewayah: RewayahId?,
                anchor: String?,
            ): VerseHighlight? {
                saved += Triple(verseKey, rewayah, anchor)
                return null
            }

            override suspend fun addNote(
                verseKeys: List<VerseKey>,
                body: String,
                tags: List<String>,
                rewayah: RewayahId?,
                anchors: List<String>?,
            ): VerseNote? {
                noteAnchors = anchors
                return null
            }
        }

        // Warsh 1:7 is the second part of Hafs 1:7 and starts at its fifth word.
        val warsh = controller(repository, listOf(VerseKey(1, 7)), rewayah = RewayahId.WARSH, unitKeys = listOf("1:7"))
        warsh.loadForVerse()
        warsh.toggleBookmark(pageNumber = 1)
        warsh.setHighlightColor("#FFD54F")
        warsh.updateNoteDraft("note")
        warsh.saveNote()
        val part = Triple(VerseKey(1, 7), RewayahId.WARSH, "1:7:5")
        assertEquals(listOf(part, part), saved)
        assertEquals(listOf("1:7:5"), noteAnchors)
        warsh.close()

        saved.clear()
        val hafs = controller(repository, listOf(VerseKey(2, 5), VerseKey(2, 6)))
        hafs.loadForVerse()
        hafs.toggleBookmark(pageNumber = 2)
        assertEquals(
            listOf(Triple(VerseKey(2, 5), RewayahId.HAFS, "2:5"), Triple(VerseKey(2, 6), RewayahId.HAFS, "2:6")),
            saved,
        )
        hafs.close()
    }

    @Test
    fun aMarkOnOnePartOfADividedVerseStaysOnThatPart() = withRepository("parts") { session ->
        val repository = session.repository
        val marks = EngineUnitMarksSource { session.nativeEngine.engine }
        suspend fun warsh(ayah: Int) =
            controller(repository, listOf(VerseKey(1, 7)), RewayahId.WARSH, listOf("1:$ayah"), marks).also { it.loadForVerse() }
        suspend fun hafs() = controller(repository, listOf(VerseKey(1, 7)), marks = marks).also { it.loadForVerse() }

        // Warsh 1:6 and 1:7 are the two parts of Hafs 1:7.
        warsh(7).run {
            assertTrue(toggleBookmark(pageNumber = 1))
            assertTrue(setHighlightColor("#FFF3B0"))
            close()
        }
        warsh(7).run {
            assertTrue(state.value.isBookmarked)
            assertNotNull(state.value.activeHighlight)
            close()
        }
        warsh(6).run {
            assertFalse(state.value.isBookmarked)
            assertNull(state.value.activeHighlight)
            close()
        }
        hafs().run {
            assertFalse("Hafs has no verse that is this part", state.value.isBookmarked)
            assertNull(state.value.activeHighlight)
            assertTrue(toggleBookmark(pageNumber = 1))
            close()
        }
        // The Hafs bookmark marks both parts; the part's own stays when Hafs takes its own away.
        warsh(6).run {
            assertTrue(state.value.isBookmarked)
            close()
        }
        hafs().run {
            assertFalse(toggleBookmark(pageNumber = 1))
            close()
        }
        assertEquals(listOf("1:7:5"), repository.observeBookmarks().first().map { it.anchor })
        warsh(7).run {
            assertFalse(toggleBookmark(pageNumber = 1))
            clearHighlight()
            close()
        }
        assertTrue(repository.observeBookmarks().first().isEmpty())
        assertTrue(repository.observeHighlights().first().isEmpty())
    }

    @Test
    fun footnotesAreNumberedInReadingOrder() {
        fun translation(text: String, raw: String, notes: Map<String, String>) = TranslationFootnotes.number(
            RichVerseTranslation(VerseKey(1, 1), "saheeh", "", "en", text, TextDirection.LTR, notes),
            raw,
        )
        val first = translation(
            "In the name of Allah",
            """In<sup foot_note="226403">1</sup> the name <sup foot_note=226402>2</sup>of Allah""",
            mapOf("226402" to "name", "226403" to "in", "900" to "unmarked"),
        )
        assertEquals("In[1] the name [2]of Allah", first.displayText)
        assertEquals(listOf("in", "name", "unmarked"), first.orderedFootnotes)
        assertEquals("In the name of Allah", first.text)

        val second = translation("Praise", """Praise<sup foot_note="7">1</sup>""", mapOf("7" to "praise"))
        runTest {
            val merged = VerseTranslationAggregator.aggregate(
                listOf(VerseKey(1, 1), VerseKey(1, 2)),
                listOf("saheeh"),
            ) { key, _ -> listOf(if (key.ayah == 1) first else second) }.single()
            assertEquals("In[1] the name [2]of Allah\nPraise[4]", merged.displayText)
            assertEquals(4, merged.orderedFootnotes.size)
        }
    }

    @Test
    fun arabicParagraphsAreFoundByTheirFirstLetter() {
        assertTrue(startsRightToLeft("«قال رسول الله» (Muslim)"))
        assertFalse(startsRightToLeft("1. The Prophet ﷺ said"))
        assertFalse(startsRightToLeft("123"))
    }
}
