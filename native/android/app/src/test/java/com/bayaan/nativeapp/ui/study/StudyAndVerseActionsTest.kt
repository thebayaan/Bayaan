package com.bayaan.nativeapp.ui.study

import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RasmBasis
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI integration tests verifying ALL 11 Rust-backed Verse Study sub-screens,
 * flat 1-tap bookmarks (ZERO Bookmark Folders), 5-swatch highlights, single & multi-verse
 * personal notes, Copy formatting via Rust `shareFormatCitation`, ShareCardPresenter seam,
 * and exact Back-button stepping against real `libbayaan_ffi.so` + `/cache/staged-assets/bayaan_data`.
 */
class StudyAndVerseActionsTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun translationsAndTafseerSubScreensLoadLazilyParseAstSectionsAndPersistToRustUserDb() = runTest(timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("trans_tafseer"),
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            val repo = session.repository
            val controller = VerseStudyStateController(
                initialVerseKey = VerseKey(1, 1),
                initialSelectedTranslationIds = listOf("saheeh"),
                repository = repo,
            )
            try {
                // Lightweight Hub load must NOT eagerly load translations or tafseer
                controller.loadForVerse()
                assertFalse(controller.state.value.isLoadingHub)
                assertFalse("Hub must load lazily (translations not loaded yet)", controller.state.value.translationsLoaded)
                assertFalse("Hub must load lazily (tafseer not loaded yet)", controller.state.value.tafseerLoaded)
                assertTrue("Hub Arabic text must load from Rust", controller.state.value.arabicText.isNotBlank())

                // 1. Translations: multi-edition stack, footnotes, toggle, reorder, last-edition guard
                controller.openScreen(VerseSheetScreen.TRANSLATION)
                controller.ensureTranslationsLoaded()
                val tState = controller.state.value
                assertTrue(tState.translationsLoaded)
                assertEquals(1, tState.translations.size)
                assertEquals("saheeh", tState.translations.first().editionId)
                assertTrue(
                    "Expected the bundled Saheeh footnotes of 1:1, keyed by their own ids",
                    tState.translations.first().footnotes.keys.containsAll(listOf("226402", "226403")),
                )

                // Cannot disable the sole active translation
                controller.toggleTranslationEdition("saheeh")
                assertEquals(listOf("saheeh"), controller.state.value.selectedTranslationIds)

                // Enable second translation ("clear-quran") and verify parallel stack + Rust UserDb
                controller.toggleTranslationEdition("clear-quran")
                assertEquals(listOf("saheeh", "clear-quran"), controller.state.value.selectedTranslationIds)
                assertEquals(2, controller.state.value.translations.size)
                assertEquals(
                    listOf("saheeh", "clear-quran"),
                    repo.observeAppSettings().value.activeTranslationIds,
                )

                // Reorder swaps primary edition
                controller.reorderTranslationEdition(fromIndex = 0, toIndex = 1)
                assertEquals(listOf("clear-quran", "saheeh"), controller.state.value.selectedTranslationIds)
                assertEquals("clear-quran", controller.state.value.translations.first().editionId)

                // 2. Tafseer: Rust AST sections & edition switch
                controller.openScreen(VerseSheetScreen.TAFSEER)
                controller.ensureTafseerLoaded()
                val taf = requireNotNull(controller.state.value.tafseer)
                assertEquals("169", taf.editionId)
                assertTrue("Expected structured Rust AST sections", taf.sections.isNotEmpty())
                assertTrue(
                    "Expected Heading AST node from Ibn Kathir HTML",
                    taf.sections.any { it is TafseerSectionNode.Heading },
                )
                val allInlineKinds = taf.sections
                    .filterIsInstance<TafseerSectionNode.Paragraph>()
                    .flatMap { it.spans }
                    .map { it.kind }
                    .toSet()
                assertTrue("Expected the commentary's paragraphs", TafseerInlineKind.TEXT in allInlineKinds)

                // Grouped range badge test on 2:12 (the bundled Ibn Kathir comments on 2:11-12 together)
                val grouped = repo.verseTafseers(VerseKey(2, 12), listOf("169")).firstOrNull()
                assertNotNull("Expected grouped Ibn Kathir fallback for 2:12", grouped)
                assertEquals(11u.toUShort(), requireNotNull(grouped).fromAyah)
                assertEquals(12u.toUShort(), grouped.toAyah)

                // Switch tafseer edition to Al-Muyassar ("16") and verify persistence in Rust UserDb
                controller.selectTafseerEdition("16")
                assertEquals("16", controller.state.value.selectedTafseerId)
                assertEquals("16", repo.observeAppSettings().value.activeTafseerId)
                // Only its first surah is on the device, so it does not count as downloaded; the full one does.
                controller.selectTafseerEdition("169")
                assertTrue(controller.state.value.tafseer?.plainText.orEmpty().isNotBlank())
            } finally {
                controller.close()
            }
        }
    }

    @Test
    fun theDefaultTranslationStandsInForOneThatIsNotOnThePhone() = runTest(timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("trans_missing"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val controller = VerseStudyStateController(
                initialVerseKey = VerseKey(1, 1),
                initialSelectedTranslationIds = listOf("not-on-this-phone"),
                repository = session.repository,
            )
            try {
                controller.loadForVerse()
                controller.openScreen(VerseSheetScreen.TRANSLATION)
                controller.ensureTranslationsLoaded()
                val state = controller.state.value
                assertEquals(listOf("clear-quran"), state.translations.map { it.editionId })
                assertFalse(state.otherTranslations.any { it.editionId == "clear-quran" })
            } finally {
                controller.close()
            }
        }
    }

    @Test
    fun wbwWordAudio2_2Word5IrabWordsAndLazyBooksGharibAndRasmUtf16HighlightsWorkLive() = runTest(timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("word_study"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository

            // 3. WBW & canonical 1-based word-only Hafs audio URL on 2:2 word 5
            val wbw22 = repo.wbwForVerse(VerseKey(2, 2), LanguageCode.EN)
            assertTrue("Expected real WBW words for 2:2 from wbw-en.db, got ${wbw22.size}", wbw22.size >= 5)
            val word5 = wbw22.firstOrNull { it.position == 5 }
            assertNotNull("Expected 2:2 word position 5 in wbw-en.db", word5)
            assertEquals(
                "https://audio.qurancdn.com/wbw/002_002_005.mp3",
                repo.wordAudioUrl(surah = 2, ayah = 2, wordPosition = 5),
            )

            // Verify controller gates WBW audio to Hafs-only and strips stop/ayah-end markers
            val hafsController = VerseStudyStateController(
                initialVerseKey = VerseKey(2, 2),
                initialRewayah = RewayahId.HAFS,
                repository = repo,
            )
            val warshController = VerseStudyStateController(
                initialVerseKey = VerseKey(2, 2),
                initialRewayah = RewayahId.WARSH,
                repository = repo,
            )
            try {
                assertEquals(
                    "https://audio.qurancdn.com/wbw/002_002_005.mp3",
                    hafsController.resolveWordAudioUrl(requireNotNull(word5)),
                )
                assertNull(
                    "Ayah-end markers must never produce WBW audio URL",
                    hafsController.resolveWordAudioUrl(word5, isAyahEnd = true),
                )
                assertNull(
                    "Non-Hafs Rewayat must never play Hafs WBW audio",
                    warshController.resolveWordAudioUrl(word5),
                )
                val stopMarkWord = WbwWord(
                    id = 999L,
                    verseKey = VerseKey(2, 2),
                    position = 3,
                    textUthmani = "ۛ",
                    textIndoPak = null,
                    translation = "",
                    transliteration = null,
                    audioUrl = "https://legacy.example/bad.mp3",
                )
                assertNull(
                    "Standalone waqf stop marks must never produce WBW audio URL",
                    hafsController.resolveWordAudioUrl(stopMarkWord),
                )

                // 4. Word Study 'words' tab vs lazy 'books' tab (I'rab)
                hafsController.loadForVerse()
                hafsController.openScreen(VerseSheetScreen.WORD_STUDY, wordPosition = 1)
                hafsController.ensureWordStudyWordsLoaded()
                assertTrue(hafsController.state.value.wordStudyWordsLoaded)
                assertFalse("Books tab must NOT load until user switches to BOOKS tab", hafsController.state.value.wordStudyBooksLoaded)
                val irabWords = hafsController.state.value.wordStudy?.irabWords.orEmpty()
                assertTrue("Expected real I'rab analysis from irab-v2.db for 2:2", irabWords.isNotEmpty())
                assertTrue(
                    "Expected morphology facts (including root) in irab-v2.db",
                    irabWords.any { it.morph.isNotEmpty() },
                )

                // Lazily load Classical I'rab Books tab on tab switch
                hafsController.selectWordStudyTab(WordStudyInternalTab.BOOKS)
                hafsController.ensureWordStudyBooksLoaded()
                assertTrue(hafsController.state.value.wordStudyBooksLoaded)
                val books = hafsController.state.value.wordStudyBooksTab?.books.orEmpty()
                assertTrue("Expected real classical I'rab book passages from irab-v2.db for 2:2", books.isNotEmpty())
                assertTrue(books.any { it.passages.isNotEmpty() })
            } finally {
                hafsController.close()
                warshController.close()
            }

            // 5. Gharib al-Quran (real gharib-v1.db)
            val gharibSources = repo.gharibSources()
            assertTrue("Expected real Gharib sources from gharib-v1.db", gharibSources.isNotEmpty())
            val gharibEntries = repo.gharibForVerse(VerseKey(2, 2))
            assertTrue("Expected real Gharib glosses for 2:2 (رَيْبَ / لِلْمُتَّقِينَ)", gharibEntries.isNotEmpty())

            // 6. Rasm al-Uthmani with UTF-16 [markFrom, markTo) highlights & UNCONFIRMED filtering (real rasm-v1.db)
            val rasmSources = repo.rasmSources()
            assertTrue("Expected real Rasm sources from rasm-v1.db", rasmSources.isNotEmpty())
            val rasm11 = repo.rasmForVerse(VerseKey(1, 1))
            val rasm23 = repo.rasmForVerse(VerseKey(2, 3))
            val rasmCombined = (rasm11 + rasm23).filter { it.basis.isShown }
            assertTrue("Expected real confirmed Rasm notes on 1:1 / 2:3 from rasm-v1.db", rasmCombined.isNotEmpty())
            val withMarks = rasmCombined.firstOrNull { it.markFrom != null && it.markTo != null }
            assertNotNull("Expected Rasm note with UTF-16 [markFrom, markTo) highlight bounds", withMarks)
            val marked = requireNotNull(withMarks)
            assertTrue(
                "UTF-16 mark range [${marked.markFrom}, ${marked.markTo}) must fit inside imlaei='${marked.imlaei}'",
                marked.markFrom!! >= 0 &&
                    marked.markTo!! > marked.markFrom!! &&
                    marked.markTo!! <= marked.imlaei.length,
            )

            // Verify RasmBasis.UNCONFIRMED is strictly excluded by RasmBasis.isShown
            val unconfirmed = RasmNote(
                verseKey = VerseKey(1, 1),
                wordFrom = 1,
                wordTo = 1,
                imlaei = "باسم",
                kind = RasmKind.HADHF,
                standard = "باسم",
                mushaf = "بِسْمِ",
                markFrom = 1,
                markTo = 2,
                basis = RasmBasis.UNCONFIRMED,
                reviewed = false,
            )
            assertFalse(unconfirmed.basis.isShown)
            assertTrue(RasmBasis.RULE.isShown)
            assertTrue(RasmBasis.SIGN.isShown)
            assertTrue(RasmBasis.REVIEWED.isShown)
        }
    }

    @Test
    fun distinctSimilarVersesSharedPhrasesThemesQiraatReadingsAndRootExplorerWorkLive() = runTest(timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("explore_tabs"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository

            // 7. Distinct Similar Verses (matching-ayah.db) vs 8. Distinct Shared Phrases (mutashabihat.db)
            // Verse 2:255 / 2:3 / 1:1 — check real DB hits across distinct tables & screens
            val probeKeys = listOf(VerseKey(2, 3), VerseKey(2, 5), VerseKey(2, 255), VerseKey(1, 2))
            val similarKey = probeKeys.firstOrNull { repo.studyHasSimilarVerses(it) }
            assertNotNull("Expected real similar-verse match in matching-ayah.db", similarKey)
            val similarMatches = repo.similarVerses(requireNotNull(similarKey), minScore = 0)
            assertTrue("Expected non-empty similarVerses for $similarKey", similarMatches.isNotEmpty())

            val phrasesKey = probeKeys.firstOrNull { repo.studyHasSharedPhrases(it) }
            assertNotNull("Expected real shared-phrase match in mutashabihat.db", phrasesKey)
            val sharedGroups = repo.studySharedPhrases(requireNotNull(phrasesKey))
            assertTrue("Expected non-empty studySharedPhrases for $phrasesKey", sharedGroups.isNotEmpty())

            // Verify controller keeps SIMILAR_VERSES and SHARED_PHRASES strictly separate screens
            val exploreController = VerseStudyStateController(
                initialVerseKey = similarKey,
                repository = repo,
            )
            try {
                exploreController.loadForVerse()
                assertTrue(exploreController.state.value.hasSimilarVerses)
                exploreController.openScreen(VerseSheetScreen.SIMILAR_VERSES)
                exploreController.ensureSimilarVersesLoaded()
                assertTrue(exploreController.state.value.similarLoaded)
                assertTrue(exploreController.state.value.similarMatches.isNotEmpty())
                assertFalse(
                    "Opening Similar Verses must NOT conflate/load Shared Phrases",
                    exploreController.state.value.sharedPhrasesLoaded,
                )

                exploreController.openScreen(VerseSheetScreen.SHARED_PHRASES)
                exploreController.ensureSharedPhrasesLoaded()
                assertTrue(exploreController.state.value.sharedPhrasesLoaded)
            } finally {
                exploreController.close()
            }

            // 9. Ayah Themes (real ayah-themes.db — ZERO hardcoded Kotlin theme catalog)
            val kursiThemes = repo.themesForVerse(VerseKey(2, 255))
            assertTrue("Expected real Ayah Theme for 2:255 from ayah-themes.db", kursiThemes.isNotEmpty())
            assertTrue(kursiThemes.first().theme.isNotBlank())
            val baqarahThemes = repo.themesForSurah(2)
            assertTrue("Expected multiple thematic passages for Surah Al-Baqarah", baqarahThemes.size > 1)

            // 10. Qira'at / 8 Rewayat Readings (real dk_readings.db — 1:4 مَٰلِكِ vs مَلِكِ)
            val readings14 = repo.mushafVerseReadings(VerseKey(1, 4))
            assertTrue("Expected real cross-rewayah readings for 1:4 from dk_readings.db", readings14.isNotEmpty())
            assertTrue(
                "Expected differing reading groups on 1:4 (Maliki vs Maliki across Hafs/Warsh)",
                readings14.any { it.groups.size >= 2 },
            )

            // 11. Root Explorer (real quran-search-v1.db — searchAllRoots + searchRootById + lemma filter)
            val allRoots = repo.searchAllRoots()
            assertTrue("Expected > 1000 Quranic roots in quran-search-v1.db", allRoots.size > 1000)
            val sampleRoot = allRoots.first { it.words > 5u }
            val rootHits = repo.searchRootById(sampleRoot.id.toInt(), lemmaId = null)
            assertNotNull("Expected searchRootById result for root=${sampleRoot.root}", rootHits)
            assertTrue(requireNotNull(rootHits).hits.isNotEmpty())
            assertTrue(rootHits.lemmas.isNotEmpty())

            val firstLemmaId = rootHits.lemmas.first().id.toInt()
            val lemmaFiltered = repo.searchRootById(sampleRoot.id.toInt(), lemmaId = firstLemmaId)
            assertNotNull(lemmaFiltered)
            assertTrue(requireNotNull(lemmaFiltered).hits.isNotEmpty())
            assertTrue(lemmaFiltered.hits.size <= rootHits.hits.size)
        }
    }

    @Test
    fun flatBookmarksHighlightsNotesCopyCitationShareSeamAndBackSteppingWorkEndToEnd() = runTest(timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("annotations"),
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            val repo = session.repository
            val controller = VerseStudyStateController(
                initialVerseKey = VerseKey(1, 3),
                initialSelectedTranslationIds = listOf("saheeh"),
                repository = repo,
            )
            try {
                controller.loadForVerse()
                controller.ensureCopyContextLoaded()

                // 1. Strictly flat 1-tap Bookmark persisted in Rust UserDb (ZERO Bookmark Folders!)
                assertTrue(controller.toggleBookmark(pageNumber = 1))
                val bookmarks = repo.observeBookmarks().first()
                val savedBm = bookmarks.firstOrNull { it.verseKey == VerseKey(1, 3) }
                assertNotNull(savedBm)
                assertNull("Bookmarks must be strictly flat (folderId == null)", savedBm?.folderId)
                assertNull("Bookmarks must not attach fake folder labels", savedBm?.label)
                assertFalse("Second tap removes flat bookmark", controller.toggleBookmark(pageNumber = 1))
                assertNull(repo.observeBookmarks().first().firstOrNull { it.verseKey == VerseKey(1, 3) })

                // 2. 5 pastel Highlights via Rust UserDb
                assertEquals(5, controller.state.value.highlightSwatches.size)
                controller.setHighlightColor("#B8F0C0")
                val savedHl = repo.observeHighlights().first().firstOrNull { it.verseKey == VerseKey(1, 3) }
                assertNotNull(savedHl)
                assertEquals("#B8F0C0", savedHl?.colorHex)
                controller.clearHighlight(savedHl?.id)
                assertNull(repo.observeHighlights().first().firstOrNull { it.verseKey == VerseKey(1, 3) })

                // 3. Personal Note added in Rust UserDb
                // @ai-start
                controller.updateNoteDraft("Tadabbur reflection on Al-Fatihah 1:3")
                val note = controller.saveNote(tags = listOf("Tadabbur"))
                assertNotNull(note)
                assertEquals(
                    "Tadabbur reflection on Al-Fatihah 1:3",
                    repo.observeNotes().first().single { it.id == note?.id }.body,
                )
                repo.deleteNote(requireNotNull(note).id)
                // @ai-end

                // 4. Copy presets via Rust shareFormatCitation + ShareCardPresentationRequest seam
                // @ai-start
                val copied = controller.formatForClipboard()
                assertTrue(copied, copied.endsWith("Quran 1:3"))
                assertTrue("Copied verses keep their own marker", copied.contains("\u06DD٣"))
                assertTrue("The translation is copied", copied.contains("The Entirely Merciful"))
                val warshController = VerseStudyStateController(
                    initialVerseKey = VerseKey(1, 3),
                    initialSelectedTranslationIds = listOf("saheeh"),
                    initialRewayah = RewayahId.WARSH,
                    repository = repo,
                )
                warshController.loadForVerse()
                warshController.ensureCopyContextLoaded()
                val bothWarsh = warshController.formatForClipboard()
                warshController.close()
                assertTrue(bothWarsh.endsWith("Quran 1:2 · Warsh"))
                // @ai-end

                val shareReq = controller.makeShareCardRequest(readingThemeId = "parchment")
                assertEquals(1, shareReq.surahNumber)
                assertEquals(3, shareReq.ayahStart)
                assertEquals("parchment", shareReq.readingThemeId)
                assertTrue(shareReq.arabicText.isNotBlank())

                // 5. Exact Android Back-button stepping:
                //    ROOT_SEARCH -> WORD_STUDY -> READINGS (returnTo=WORD_STUDY) -> WORD_STUDY -> WORD_BY_WORD -> MENU -> dismiss(false)
                controller.openScreen(VerseSheetScreen.WORD_BY_WORD)
                controller.openScreen(VerseSheetScreen.WORD_STUDY, wordPosition = 2, fromWbw = true)
                controller.openScreen(VerseSheetScreen.READINGS, returnTo = VerseSheetScreen.WORD_STUDY)
                assertTrue(controller.navigateBack())
                assertEquals(VerseSheetScreen.WORD_STUDY, controller.state.value.activeScreen)
                controller.openScreen(VerseSheetScreen.ROOT_SEARCH)
                assertFalse(controller.state.value.backClosesSheet)

                assertTrue(controller.navigateBack())
                assertEquals(VerseSheetScreen.WORD_STUDY, controller.state.value.activeScreen)
                assertTrue(controller.navigateBack())
                assertEquals(VerseSheetScreen.WORD_BY_WORD, controller.state.value.activeScreen)
                assertTrue(controller.navigateBack())
                assertEquals(VerseSheetScreen.MENU, controller.state.value.activeScreen)
                assertTrue(controller.state.value.backClosesSheet)
                assertFalse("Back on MENU Hub dismisses sheet", controller.navigateBack())

                // 6. Adjacent verse stepping crosses Surah boundaries cleanly
                assertEquals(VerseKey(2, 1), VerseStudyStateController.adjacentVerseKey(VerseKey(1, 7), +1))
                assertEquals(VerseKey(1, 7), VerseStudyStateController.adjacentVerseKey(VerseKey(2, 1), -1))
                assertNull(VerseStudyStateController.adjacentVerseKey(VerseKey(1, 1), -1))
                assertNull(VerseStudyStateController.adjacentVerseKey(VerseKey(114, 6), +1))
            } finally {
                controller.close()
            }
        }
    }
}
