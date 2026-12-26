// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import android.content.Context
import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.StringResolver
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.search.RustUniversalSearchGateway
import com.bayaan.nativeapp.ui.search.SearchQuranOutcome
import com.bayaan.nativeapp.ui.search.UniversalSearchGateway
import com.bayaan.nativeapp.ui.search.UniversalSearchPayload
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The reader's search on the staged databases and the real Rust engine. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class MushafSearchTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private val plainStrings = BayaanStrings(
        language = LanguageCode.EN,
        resolver = object : StringResolver {
            override fun translate(key: String): String = key
            override fun translateWith(key: String, params: Map<String, String>): String = key
            override fun translatePlural(key: String, count: Long, params: Map<String, String>): String = key
            override fun formatNumber(value: Long): String = value.toString()
        },
    )

    private fun withSession(name: String, block: (StagedRustSession) -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use(block)
    }

    private fun gateway(session: StagedRustSession) =
        RustUniversalSearchGateway(session.nativeEngine.engine, Dispatchers.Unconfined)

    private fun commands(
        session: StagedRustSession,
        query: String,
        rewayah: RewayahId = RewayahId.HAFS,
    ): List<MushafSearchCommand> = runBlocking {
        val repository = session.repository
        val source = MushafSearchSource(repository, gateway(session), Dispatchers.Unconfined)
        val surahs = repository.getSurahs()
        suspend fun units(surah: SurahMeta) = source.verseUnits(rewayah, surah.id)
        mushafSearchCommands(
            query = query,
            surahs = surahs,
            juzStartPages = (1..30).associateWith { repository.getPageForJuz(it, MushafScript.MADANI_1421) },
            rankSurahs = { source.rankSurahs(it, surahs) },
            parseJump = { repository.parseSearchJump(it, MushafScript.MADANI_1421, rewayah) },
            typedVerse = { surah, ayah -> typedVerseTarget(surah, ayah, rewayah, units(surah)) },
            hafsVerse = { surah, ayah -> storedVerseTarget(HafsAnchor(surah.id, ayah), rewayah, units(surah)) },
        )
    }

    private fun verseOf(commands: List<MushafSearchCommand>): VerseKey? =
        (commands.singleOrNull() as? MushafSearchCommand.OpenVerse)?.target?.verseKey

    private var shown by mutableStateOf(true)
    private var openedVerse: MushafVerseTarget? = null
    private var openedPage: Int? = null

    private fun showSearch(
        session: StagedRustSession,
        rewayah: RewayahId = RewayahId.HAFS,
        language: LanguageCode = LanguageCode.EN,
        autoFocusSearch: Boolean = true,
        bookmarks: List<Bookmark> = emptyList(),
        recentReads: List<MushafRecentRead> = emptyList(),
        onResumeRead: (Int) -> Unit = {},
        searchGateway: UniversalSearchGateway = gateway(session),
    ) {
        StagedRustTestHarness.stageFontsIntoContext(
            ApplicationProvider.getApplicationContext<Context>(),
            session.assetsDir,
        )
        val catalog = session.repository.getReadingThemeCatalog()
        val i18n = BayaanLocalizationController(
            rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
            initialLanguage = language,
        )
        composeRule.setContent {
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog, language = language) {
                    if (shown) {
                        MushafSearchView(
                            currentPage = 1,
                            script = MushafScript.MADANI_1421,
                            bookmarks = bookmarks,
                            repository = session.repository,
                            themeSpec = catalog.defaultLight,
                            isTablet = false,
                            onJumpToPage = {
                                openedPage = it
                                shown = false
                            },
                            onJumpToSurah = { shown = false },
                            onJumpToVerse = {},
                            onJumpToJuz = { shown = false },
                            onDismiss = { shown = false },
                            autoFocusSearch = autoFocusSearch,
                            rewayah = rewayah,
                            onOpenVerse = {
                                openedVerse = it
                                shown = false
                            },
                            recentReads = recentReads,
                            onResumeRead = onResumeRead,
                            searchGateway = searchGateway,
                        )
                    }
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun type(text: String) {
        composeRule.onNodeWithTag("mushaf_search_input").performTextClearance()
        composeRule.onNodeWithTag("mushaf_search_input").performTextInput(text)
    }

    private fun waitForTag(tag: String) = composeRule.waitUntil(timeoutMillis = 10_000L) {
        composeRule.onAllNodesWithTag(tag).fetchSemanticsNodes().isNotEmpty()
    }

    private fun waitForText(text: String) = composeRule.waitUntil(timeoutMillis = 10_000L) {
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
    }

    // ── What a query names ───────────────────────────────────────────────────

    @Test
    fun aNumberOffersItsSurahJuzAndPage() = withSession("number") { session ->
        for (query in listOf("18", "١٨", "۱۸")) {
            val commands = commands(session, query)
            assertEquals(query, 3, commands.size)
            assertEquals(18, (commands[0] as MushafSearchCommand.OpenSurah).surah.id)
            assertEquals(18, (commands[1] as MushafSearchCommand.OpenJuz).juz)
            assertEquals(18, (commands[2] as MushafSearchCommand.OpenPage).page)
        }
        assertEquals(listOf(MushafSearchCommand.OpenPage(255)), commands(session, "255"))
        assertEquals(emptyList<MushafSearchCommand>(), commands(session, "605"))
    }

    @Test
    fun theWordJuzListsAllThirty() = withSession("all_juz") { session ->
        for (query in listOf("juz", "جزء", "الأجزاء")) {
            val juz = commands(session, query).filterIsInstance<MushafSearchCommand.OpenJuz>()
            assertEquals(query, (1..30).toList(), juz.map { it.juz })
            assertEquals(582, juz.last().page)
        }
        assertEquals(listOf(MushafSearchCommand.OpenPage(50)), commands(session, "صفحة ٥٠"))
    }

    @Test
    fun surahNamesAreRankedAndListedOnce() = withSession("surah_names") { session ->
        fun surahIds(query: String) =
            commands(session, query).filterIsInstance<MushafSearchCommand.OpenSurah>().map { it.surah.id }
        assertEquals(2, surahIds("bakarah").first())
        assertTrue(112 in surahIds("الاخل"))
        assertEquals(1, surahIds("kahf").count { it == 18 })
    }

    @Test
    fun aTypedVerseIsReadInTheRewayahOnScreen() = withSession("typed_verse") { session ->
        assertEquals(VerseKey(2, 285), verseOf(commands(session, "2:285")))
        assertEquals(VerseKey(2, 286), verseOf(commands(session, "2:286")))
        assertNull(verseOf(commands(session, "2:287")))

        for (rewayah in listOf(RewayahId.WARSH, RewayahId.DURI)) {
            assertEquals(rewayah.name, VerseKey(2, 286), verseOf(commands(session, "2:285", rewayah)))
            assertNull(rewayah.name, verseOf(commands(session, "2:286", rewayah)))
        }
        // Verses Hafs has no number for.
        assertNotNull(verseOf(commands(session, "5:122", RewayahId.WARSH)))
    }

    /** Al-Fajr has 30 verses in Hafs and 32 in Warsh. */
    @Test
    fun aVerseTypedWithTheNameOfItsSurahIsReadInTheRewayahOnScreen() = withSession("named_verse") { session ->
        fun opened(query: String, rewayah: RewayahId) =
            commands(session, query, rewayah).filterIsInstance<MushafSearchCommand.OpenVerse>().singleOrNull()?.target
        assertEquals(VerseKey(89, 30), opened("al fajr 30", RewayahId.HAFS)?.verseKey)
        assertNull(opened("al fajr 31", RewayahId.HAFS))
        for (ayah in listOf(1, 30, 31, 32)) {
            val byName = opened("al fajr $ayah", RewayahId.WARSH)
            assertNotNull("$ayah", byName)
            assertEquals(opened("89:$ayah", RewayahId.WARSH), byName)
        }
        assertNull(opened("al fajr 33", RewayahId.WARSH))
    }

    // ── Verses of another rewayah ────────────────────────────────────────────

    @Test
    fun hitsAndSavedVersesAreNamedInTheirRewayah() = withSession("labels") { session ->
        val units = runBlocking { session.repository.rewayahVerseUnitsForSurah(RewayahId.WARSH, 2) }
        val baqarah = runBlocking { session.repository.getSurahs() }.first { it.id == 2 }
        fun label(target: MushafVerseTarget) = verseTargetLabel(target, baqarah, plainStrings)

        val last = VerseKey(2, 286)
        assertEquals("Al-Baqarah 2:286", label(hitVerseTarget(last, setOf(1), RewayahId.HAFS, emptyList())))
        assertEquals("Al-Baqarah 2:285 · Warsh", label(hitVerseTarget(last, setOf(1), RewayahId.WARSH, units)))
        assertEquals(
            "never a Hafs number under the name of another rewayah",
            "Al-Baqarah 2:286 · Hafs",
            label(hitVerseTarget(last, setOf(1), RewayahId.WARSH, emptyList())),
        )

        val saved = MushafSavedVerse("b", HafsAnchor(2, 286), RewayahId.WARSH)
        fun chip(saved: MushafSavedVerse, shown: RewayahId) = savedVerseLabel(saved, units, shown, baqarah, plainStrings)
        assertEquals("Al-Baqarah 2:285", chip(saved, RewayahId.WARSH))
        assertEquals("Al-Baqarah 2:285 · Warsh", chip(saved, RewayahId.HAFS))
        assertEquals("Al-Baqarah 2:286 · Hafs", chip(saved.copy(rewayah = RewayahId.HAFS), RewayahId.WARSH))
    }

    @Test
    fun theUnnumberedBasmalaIsNoVerseButOpensTheFirst() = withSession("basmala") { session ->
        val units = runBlocking { session.repository.rewayahVerseUnitsForSurah(RewayahId.WARSH, 1) }
        assertNull(hitVerseTarget(VerseKey(1, 1), setOf(1), RewayahId.WARSH, units).unit)
        val opened = storedVerseTarget(HafsAnchor(1, 1), RewayahId.WARSH, units)
        assertEquals(1, opened.unit?.ayah?.toInt())
        assertEquals(VerseKey(1, 2), opened.verseKey)
    }

    // ── History ──────────────────────────────────────────────────────────────

    @Test
    fun historyKeepsEachPlaceOnceAndReadsReactNativesEntries() {
        fun verse(ayah: Int, now: Long) = MushafSearchHistoryEntry.ofVerse(
            MushafVerseTarget(VerseKey(2, ayah), flashPositions = setOf(5, 3)), "Al-Baqarah 2:$ayah", now,
        )
        var history = emptyList<MushafSearchHistoryEntry>()
        history = history.withEntry(verse(157, 1)).withEntry(verse(218, 2)).withEntry(verse(157, 3))
        assertEquals(listOf(157, 218), history.map { it.verse })
        assertEquals(listOf(3, 5), history.first().flash?.positions)
        assertEquals(history, decodeSearchHistory(encodeSearchHistory(history)))
        repeat(12) { history = history.withEntry(verse(it + 1, 10L + it)) }
        assertEquals(10, history.size)

        val migrated = decodeSearchHistory(
            """[{"type":"verse","label":"Al-Baqarah 2:285 · Warsh","surahId":2,"timestamp":1,
               "anchor":"2:286","rewayah":"warsh"},"text",{"type":"page","label":"Page 5","page":5,"timestamp":2}]""",
        )
        assertEquals(listOf("verse", "page"), migrated.map { it.type })
        assertEquals(HafsAnchor(2, 286), migrated.first().hafsAnchor)
        assertEquals(emptyList<MushafSearchHistoryEntry>(), decodeSearchHistory(null))
    }

    @Test
    fun aRootQueryHoldsTheCommandsBack() {
        val root = SearchQuranOutcome.Root(letters = "رحم", candidates = emptyList(), result = null)
        assertFalse(showsSearchCommands(MushafTextSearch.Done(root), mayBeRoot = true))
        assertFalse(showsSearchCommands(MushafTextSearch.Searching(SearchQuranOutcome.None), mayBeRoot = true))
        assertTrue(showsSearchCommands(MushafTextSearch.Searching(SearchQuranOutcome.None), mayBeRoot = false))
        assertTrue(showsSearchCommands(MushafTextSearch.Failed, mayBeRoot = true))
    }

    // ── The screen ───────────────────────────────────────────────────────────

    @Test
    fun textResultsAreCountedPagedAndOpenAtTheMatchedWords() = withSession("text") { session ->
        val hits = (runBlocking { gateway(session).searchUniversal("الله") }.quranOutcome as SearchQuranOutcome.Text).hits
        assertTrue(hits.size > 60)
        showSearch(session)
        type("الله")
        waitForTag("search_quran_section_header")
        composeRule.onNodeWithTag("mushaf_search_results")
            .performScrollToNode(hasTestTag("search_quran_show_more"))
        composeRule.onNodeWithTag("search_quran_show_more").performClick()
        val beyondFirstPage = hits[45]
        val row = hasTestTag("mushaf_search_hit_${beyondFirstPage.verseKey.asKeyString()}")
        composeRule.onNodeWithTag("mushaf_search_results").performScrollToNode(row)
        composeRule.onNode(row).performClick()
        composeRule.waitForIdle()

        assertEquals(beyondFirstPage.verseKey, openedVerse?.verseKey)
        assertEquals(beyondFirstPage.matchedWordPositions().toSet(), openedVerse?.flashPositions)
        val saved = decodeSearchHistory(session.repository.getPreferenceSync(MUSHAF_SEARCH_HISTORY_KEY)).single()
        assertEquals(beyondFirstPage.verseKey.ayah, saved.verse)
        assertEquals(openedVerse?.flashPositions, saved.flash?.positions?.toSet())
    }

    @Test
    fun aRootListsItsFormsAndNoSurah() = withSession("root") { session ->
        showSearch(session)
        type("ن و ر")
        waitForTag("search_root_lemma_chips")
        composeRule.onAllNodesWithTag("mushaf_search_surah_24").assertCountEquals(0)
    }

    @Test
    fun aFormWithTheSameFirstHitsKeepsTheirText() = withSession("lemma_text") { session ->
        val rust = gateway(session)
        val root = (runBlocking { rust.searchUniversal("ء ل ه") }.quranOutcome as SearchQuranOutcome.Root).result!!
        val lemma = root.lemmas.maxBy { it.words }
        val lemmaHits = runBlocking { rust.searchRootById(root.root.id, lemma.id) }!!.hits
        assertTrue(lemmaHits.size < root.hits.size)
        assertEquals(root.hits.take(30), lemmaHits.take(30))
        val first = lemmaHits.first()
        val text = runBlocking { rust.hydrateVerseSnippets(listOf(first)) }.getValue(first.verseKey).snippet.text
        assertTrue(text.isNotBlank())
        val row = hasTestTag("mushaf_search_hit_${first.verseKey.asKeyString()}") and
            hasContentDescription(text, substring = true)
        fun waitForRowText() = composeRule.waitUntil(timeoutMillis = 10_000L) {
            composeRule.onAllNodes(row).fetchSemanticsNodes().isNotEmpty()
        }

        showSearch(session)
        type("ء ل ه")
        waitForRowText()
        for (chip in listOf("search_lemma_chip_${lemma.id}", "search_lemma_chip_all")) {
            composeRule.onNodeWithTag(chip).performClick()
            composeRule.waitForIdle()
            waitForRowText()
        }
    }

    @Test
    fun aFormOfTheLastRootDoesNotEmptyTheNextOne() = withSession("stale_lemma") { session ->
        val release = CompletableDeferred<Unit>()
        val rust = gateway(session)
        val held = object : UniversalSearchGateway by rust {
            override suspend fun searchUniversal(
                query: String,
                cancelToken: FfiCancellationToken?,
            ): UniversalSearchPayload {
                if (query == "ك ت ب") release.await()
                return rust.searchUniversal(query, cancelToken)
            }
        }
        fun root(query: String) =
            (runBlocking { rust.searchUniversal(query) }.quranOutcome as SearchQuranOutcome.Root).result!!
        val oldForm = "search_lemma_chip_${root("ر ح م").lemmas.first().id}"
        val nextForm = "search_lemma_chip_${root("ك ت ب").lemmas.first().id}"
        showSearch(session, searchGateway = held)
        type("ر ح م")
        waitForTag(oldForm)
        composeRule.onNodeWithTag("mushaf_search_input").performTextReplacement("ك ت ب")
        composeRule.onNodeWithTag(oldForm).performClick()
        release.complete(Unit)
        waitForTag(nextForm)
        composeRule.waitForIdle()

        val first = root("ك ت ب").hits.first().verseKey.asKeyString()
        composeRule.onNodeWithTag("mushaf_search_hit_$first").assertExists()
    }

    @Test
    fun theUnnumberedBasmalaIsNotKeptInTheHistory() = withSession("basmala_history") { session ->
        showSearch(session, rewayah = RewayahId.WARSH)
        type("بسم الله الرحمن الرحيم")
        waitForTag("mushaf_search_hit_1:1")
        composeRule.onNodeWithTag("mushaf_search_hit_1:1").performClick()
        composeRule.waitForIdle()

        assertEquals(VerseKey(1, 1), openedVerse?.verseKey)
        assertEquals(
            emptyList<MushafSearchHistoryEntry>(),
            decodeSearchHistory(session.repository.getPreferenceSync(MUSHAF_SEARCH_HISTORY_KEY)),
        )
    }

    @Test
    fun aLongerQueryShowsItsBestMatchAtTheTop() = withSession("list_top") { session ->
        showSearch(session)
        type("الح")
        waitForTag("mushaf_search_surah_69")
        composeRule.onNodeWithTag("mushaf_search_input").performTextInput("ج")
        waitForTag("mushaf_search_surah_22")
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("mushaf_search_surah_22").assertIsDisplayed()
        assertEquals(0f, resultsScroll(), 0f)
    }

    @Test
    fun lateTextResultsDoNotUndoADrag() = withSession("list_drag") { session ->
        val release = CompletableDeferred<Unit>()
        val rust = gateway(session)
        val held = object : UniversalSearchGateway by rust {
            override suspend fun searchUniversal(
                query: String,
                cancelToken: FfiCancellationToken?,
            ): UniversalSearchPayload {
                release.await()
                return rust.searchUniversal("الله", cancelToken)
            }
        }
        showSearch(session, searchGateway = held)
        type("الأجزاء")
        waitForTag("mushaf_search_smart_jump")
        composeRule.onNodeWithTag("mushaf_search_results").performTouchInput { swipeUp() }
        composeRule.waitForIdle()
        assertTrue(resultsScroll() > 0f)

        release.complete(Unit)
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.waitForIdle()
        assertTrue("the list stays where the user dragged it", resultsScroll() > 0f)
        composeRule.onNodeWithTag("mushaf_search_results")
            .performScrollToNode(hasTestTag("search_quran_section_header"))
    }

    private fun resultsScroll(): Float = composeRule.onNodeWithTag("mushaf_search_results")
        .fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange].value()

    @Test
    fun aVerseBeyondTheHafsCountIsOpenedByTheNameOfItsSurah() = withSession("named_verse_row") { session ->
        showSearch(session, rewayah = RewayahId.WARSH)
        type("al fajr 32")
        composeRule.waitUntil(timeoutMillis = 10_000L) {
            composeRule.onAllNodesWithText("89:32", substring = true).fetchSemanticsNodes().isNotEmpty()
        }
    }

    @Test
    fun anotherRewayahSaysTheSearchIsInHafs() = withSession("hafs_note") { session ->
        showSearch(session, rewayah = RewayahId.WARSH)
        type("الرحمن")
        waitForText("Searched in the Hafs text")
    }

    @Test
    fun nothingFoundAndAFailedSearchSaySo() = withSession("messages") { session ->
        val failing = object : UniversalSearchGateway by gateway(session) {
            override suspend fun searchUniversal(
                query: String,
                cancelToken: FfiCancellationToken?,
            ): UniversalSearchPayload = error("index missing")
        }
        showSearch(session, searchGateway = failing)
        type("qqqqqq")
        waitForText("No results found")
        type("رحمة")
        waitForText("Couldn't search the Quran text.")
    }

    @Test
    fun theSearchKeyKeepsResultsAndOpensANamedPage() = withSession("search_key") { session ->
        showSearch(session)
        type("رحمة")
        waitForTag("search_quran_section_header")
        composeRule.onNodeWithTag("mushaf_search_input").performImeAction()
        composeRule.waitForIdle()
        assertTrue("the results stay on screen", shown)

        type("page 300")
        waitForText("Page 300")
        composeRule.onNodeWithTag("mushaf_search_input").performImeAction()
        composeRule.waitForIdle()
        assertEquals(300, openedPage)
    }

    @Test
    fun openedFromTheSearchIconOneBackReturnsToThePage() = withSession("back") { session ->
        showSearch(session, autoFocusSearch = true)
        composeRule.runOnUiThread { composeRule.activity.onBackPressedDispatcher.onBackPressed() }
        composeRule.waitForIdle()
        assertFalse(shown)
    }

    @Test
    fun theChosenOrderIsKeptAndSharedWithTheSurahsTab() = withSession("sort") { session ->
        runBlocking { session.repository.setPreference("browseSortOption", "desc") }
        showSearch(session, autoFocusSearch = false)
        waitForTag("mushaf_search_surah_114")
        composeRule.onNodeWithText("Rev").performClick()
        composeRule.waitForIdle()
        assertEquals("revelation", session.repository.getPreferenceSync("browseSortOption"))
    }

    @Test
    fun theJuzHeadingStaysWhileItsSurahsScroll() = withSession("sticky") { session ->
        showSearch(session, autoFocusSearch = false)
        waitForTag("mushaf_search_surah_1")
        composeRule.onNodeWithTag("mushaf_search_browse")
            .performScrollToNode(hasTestTag("mushaf_search_surah_110"))
        composeRule.waitForIdle()
        composeRule.onNode(hasText("JUZ 'AMMA")).assertIsDisplayed()
    }

    // @ai-start
    @Test
    fun aTextHitIsNamedInTheAppsLanguage() = withSession("arabic_hit") { session ->
        showSearch(session, language = LanguageCode.AR)
        type("الحي القيوم")
        waitForTag("search_quran_section_header")
        val row = hasTestTag("mushaf_search_hit_2:255")
        composeRule.onNodeWithTag("mushaf_search_results").performScrollToNode(row)
        composeRule.onNode(row and hasText("البقرة ٢:٢٥٥")).assertIsDisplayed()
        composeRule.onAllNodesWithText("Al-Baqarah", substring = true).assertCountEquals(0)
    }
    // @ai-end

    @Test
    fun recentReadsAndBookmarksAreChipsInTheAppsLanguage() = withSession("chips") { session ->
        runBlocking { session.repository.toggleBookmark(VerseKey(2, 255), pageNumber = 42, label = null) }
        var resumed: Int? = null
        showSearch(
            session,
            language = LanguageCode.AR,
            autoFocusSearch = false,
            bookmarks = listOf(Bookmark("b", VerseKey(2, 255), 42, null, null, 1L, 1L)),
            recentReads = listOf(MushafRecentRead(18, 293, 2L), MushafRecentRead(2, 30, 1L)),
            onResumeRead = { resumed = it },
        )
        waitForText("صفحة ٣٠")
        composeRule.onNodeWithText("صفحة ٣٠").performClick()
        assertEquals(1, resumed)

        waitForText("البقرة ٢:٢٥٥")
        composeRule.onNodeWithText("البقرة ٢:٢٥٥").performClick()
        composeRule.waitForIdle()
        assertEquals(VerseKey(2, 255), openedVerse?.verseKey)
        assertEquals(RewayahId.HAFS, openedVerse?.rewayah)
    }
}
