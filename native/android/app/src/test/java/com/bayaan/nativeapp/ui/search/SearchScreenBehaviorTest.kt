// @ai-generated
package com.bayaan.nativeapp.ui.search

import android.app.Application
import android.content.Context
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchMatchSpan
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.reciters.LocalReciterSyncImageLoad
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** What SearchScreen keeps, re-runs and lays out, over the live Rust engine and a real NavHost. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SearchScreenBehaviorTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createComposeRule()

    /** Delegates to Rust, records the searches, and lets a test replace or hold an answer. */
    private class RecordingGateway(
        private val delegate: UniversalSearchGateway,
    ) : UniversalSearchGateway by delegate {
        val searches = mutableListOf<String>()
        var intercept: suspend (String) -> UniversalSearchPayload? = { null }

        override suspend fun searchUniversal(
            query: String,
            cancelToken: FfiCancellationToken?,
        ): UniversalSearchPayload {
            searches += query
            return intercept(query) ?: delegate.searchUniversal(query, cancelToken)
        }
    }

    private lateinit var nav: NavHostController

    private fun withSearch(
        query: String,
        paneWidth: Dp? = null,
        rewayah: RewayahId? = null,
        searchActive: Boolean = true,
        repositoryOf: (BayaanRepository) -> BayaanRepository = { it },
        prepare: suspend (RecordingGateway) -> Unit = {},
        block: (RecordingGateway) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session: StagedRustSession ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val gateway = RecordingGateway(
                RustUniversalSearchGateway(session.nativeEngine.engine, Dispatchers.Unconfined),
            )
            runBlocking {
                if (rewayah != null) {
                    session.repository.updatePreferences { it.copy(rewayah = rewayah) }
                }
                prepare(gateway)
            }
            val repository = repositoryOf(session.repository)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val fonts = LocaleFontProvider(File(context.filesDir, "bayaan_data/fonts"), context.assets)
            val catalog = session.repository.getReadingThemeCatalog()
            composeRule.setContent {
                CompositionLocalProvider(
                    LocalBayaanRepository provides repository,
                    LocalReciterSyncImageLoad provides true,
                ) {
                    BayaanLocalizationProvider(controller = i18n, fontProvider = fonts) {
                        BayaanTheme(
                            readingTheme = catalog.defaultLight,
                            language = LanguageCode.EN,
                            themeCatalog = catalog,
                        ) {
                            Box(if (paneWidth != null) Modifier.width(paneWidth) else Modifier) {
                                nav = rememberNavController()
                                NavHost(nav, startDestination = "search") {
                                    composable("search") {
                                        SearchScreen(
                                            repository = repository,
                                            onOpenPage = {},
                                            onOpenVerse = { nav.navigate("away") },
                                            onOpenSurah = {},
                                            searchGateway = gateway,
                                            recitationAvailable = false,
                                            debounceMs = 0L,
                                            initialQuery = query,
                                            initialSearchActive = searchActive,
                                        )
                                    }
                                    composable("away") { Box(Modifier) }
                                }
                            }
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            block(gateway)
        }
    }

    private fun count(tag: String): Int = composeRule.onAllNodesWithTag(tag).fetchSemanticsNodes().size

    private fun click(tag: String) {
        composeRule.onNodeWithTag(tag).performSemanticsAction(SemanticsActions.OnClick)
        composeRule.waitForIdle()
    }

    private fun type(text: String) {
        composeRule.onNodeWithTag("search_input_field").performTextReplacement(text)
        composeRule.waitForIdle()
    }

    private fun awayAndBack() {
        composeRule.runOnIdle { nav.navigate("away") }
        composeRule.waitForIdle()
        assertEquals(0, count("search_screen"))
        composeRule.runOnIdle { nav.popBackStack() }
        composeRule.waitForIdle()
        assertEquals(1, count("search_screen"))
    }

    private fun scrollListTo(tag: String) {
        composeRule.onNodeWithTag("search_results_list").performScrollToNode(hasTestTag(tag))
        composeRule.waitForIdle()
    }

    private fun hits(gateway: UniversalSearchGateway, query: String): List<SearchVerseHit> =
        runBlocking { gateway.searchUniversal(query) }.verseHits()

    private fun root(gateway: UniversalSearchGateway, query: String): SearchRootResult =
        (runBlocking { gateway.searchUniversal(query) }.quranOutcome as SearchQuranOutcome.Root).result!!

    private fun hitTag(hit: SearchVerseHit) = "search_verse_hit_${hit.verseKey.asKeyString()}"

    private fun emptyPayload(query: String) = UniversalSearchPayload(
        query = query,
        catalogHits = emptyList(),
        adhkarMatches = emptyList(),
        quranOutcome = SearchQuranOutcome.None,
        swappedQuranQuery = null,
        isQuranQuery = false,
    )

    // ── Returning to the results ─────────────────────────────────────────────

    @Test
    fun returningKeepsThePhoneListItsPagesAndTheAnswer() = withSearch("الله") { gateway ->
        val target = hitTag(hits(gateway, "الله")[45])
        scrollListTo("search_quran_show_more")
        click("search_quran_show_more")
        scrollListTo(target)
        val top = composeRule.onNodeWithTag(target).getUnclippedBoundsInRoot().top
        val searches = gateway.searches.size

        click(target)
        assertEquals(0, count("search_screen"))
        composeRule.runOnIdle { nav.popBackStack() }
        composeRule.waitForIdle()

        composeRule.onNodeWithTag(target).assertIsDisplayed()
        assertEquals(top.value, composeRule.onNodeWithTag(target).getUnclippedBoundsInRoot().top.value, 1f)
        assertEquals("The answer must not be searched again", searches, gateway.searches.size)
    }

    @Test
    fun returningKeepsTheSelectedLemma() = withSearch("root:رحم") { gateway ->
        val lemma = root(gateway, "root:رحم").lemmas.first()
        click("search_lemma_chip_${lemma.id}")
        awayAndBack()
        composeRule.onNodeWithTag("search_lemma_chip_${lemma.id}").assertIsSelected()
    }

    @Test
    fun aNewQueryStartsAtTheTopWithOnePage() = withSearch("الله") { gateway ->
        scrollListTo("search_quran_show_more")
        click("search_quran_show_more")
        scrollListTo(hitTag(hits(gateway, "الله")[45]))

        type("الذين")
        composeRule.onNodeWithTag("search_quran_section_header").assertIsDisplayed()
        val next = hits(gateway, "الذين")
        composeRule.onNodeWithTag(hitTag(next[0])).assertIsDisplayed()
        scrollListTo(hitTag(next[29]))
        scrollListTo("search_quran_show_more")
        assertEquals(0, count(hitTag(next[30])))
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun returningKeepsTheTabletScopeAndOffsetButAnotherScopeStartsAtTheTop() = withSearch("الرحمن") { gateway ->
        val all = hits(gateway, "الرحمن")
        click("tablet_search_scope_ayahs")
        val target = hitTag(all[20])
        composeRule.onNodeWithTag(target).performScrollTo()
        val top = composeRule.onNodeWithTag(target).getUnclippedBoundsInRoot().top
        assertTrue(composeRule.onNodeWithTag(hitTag(all[0])).getUnclippedBoundsInRoot().top < 0.dp)
        val searches = gateway.searches.size

        awayAndBack()
        assertEquals(top.value, composeRule.onNodeWithTag(target).getUnclippedBoundsInRoot().top.value, 1f)
        assertEquals(searches, gateway.searches.size)

        click("tablet_search_scope_all")
        click("tablet_search_scope_ayahs")
        composeRule.onNodeWithTag(hitTag(all[0])).assertIsDisplayed()
    }

    // ── Snippets ─────────────────────────────────────────────────────────────

    @Test
    fun theOnlyLemmaChipKeepsTheCutSnippets() = withSearch("root:أرض") { gateway ->
        val root = root(gateway, "root:أرض")
        assertEquals("The case needs a root with one lemma", 1, root.lemmas.size)
        val long = longHit(root.hits)
        scrollListTo(hitTag(long))
        val before = description(long)
        composeRule.onNodeWithTag("search_results_list").performScrollToIndex(0)
        click("search_lemma_chip_${root.lemmas.single().id}")
        scrollListTo(hitTag(long))
        assertCut(before, long)
        assertEquals(before, description(long))
    }

    @Test
    fun aLetterTypedAndDeletedKeepsTheCutSnippets() = withSearch("الله") { gateway ->
        val long = longHit(hits(gateway, "الله"))
        // Deleted before its search ends, so the list on screen never changes.
        gateway.intercept = { query ->
            if (query == "اللهم") awaitCancellation()
            null
        }
        type("اللهم")
        type("الله")
        scrollListTo(hitTag(long))
        assertCut(description(long), long)
    }

    @Test
    fun oneAyahWithOtherMatchesIsAnotherSnippet() {
        val hit = SearchVerseHit(VerseKey(2, 255), 261, 1, listOf(SearchMatchSpan(1, 1)), null)
        assertEquals(hit.snippetKey(), hit.copy(score = 9).snippetKey())
        assertNotEquals(hit.snippetKey(), hit.copy(matches = listOf(SearchMatchSpan(4, 1))).snippetKey())
    }

    @Test
    fun snippetsMadeBeforeHydrationAreMadeAgainAfterIt() {
        val hit = SearchVerseHit(VerseKey(2, 255), 261, 1, listOf(SearchMatchSpan(1, 1)), null)
        val data = SearchHydratedVerseData(SearchVerseSnippet("نص", false, false, emptyList()), 42)
        val holder = SearchResultsHolder()
        holder.addSnippets(mapOf(hit.snippetKey() to data), isHydrated = false)
        assertTrue(holder.hitsMissingSnippets(listOf(hit), isHydrated = false).isEmpty())
        assertEquals(listOf(hit), holder.hitsMissingSnippets(listOf(hit), isHydrated = true))
    }

    private fun longHit(hits: List<SearchVerseHit>): SearchVerseHit =
        hits.take(QURAN_SEARCH_PAGE_SIZE).first { it.rawSnippet.orEmpty().trim().split(" ").size > 30 }

    private fun description(hit: SearchVerseHit): String =
        composeRule.onNodeWithTag(hitTag(hit)).fetchSemanticsNode()
            .config[SemanticsProperties.ContentDescription].single()

    private fun assertCut(description: String, hit: SearchVerseHit) {
        val words = description.substringAfter(": ").trim().split(" ").size
        assertTrue("Expected the 20-word snippet, got $words words", words in 15..24)
        assertTrue(words < hit.rawSnippet.orEmpty().trim().split(" ").size)
    }

    // ── Lemma of another root ────────────────────────────────────────────────

    @Test
    fun aLemmaCountsOnlyInItsOwnRoot() {
        val root = SearchRootResult(
            root = SearchRootInfo(1, "ر ح م", 2, 2),
            lemmas = listOf(SearchRootLemma(7, 1, null, 1, 1)),
            hits = emptyList(),
        )
        assertEquals(7, effectiveLemmaId(7, root))
        assertNull(effectiveLemmaId(8, root))
        assertNull(effectiveLemmaId(null, root))
        assertNull(effectiveLemmaId(7, null))
    }

    @Test
    fun aChipOfTheLastRootDoesNotFilterTheNextOne() = withSearch("root:رحم") { gateway ->
        val oldLemma = root(gateway, "root:رحم").lemmas.first()
        val next = root(gateway, "root:كتب")
        val gate = CompletableDeferred<Unit>()
        gateway.intercept = { query ->
            if (query == "root:كتب") gate.await()
            null
        }
        type("root:كتب")
        click("search_lemma_chip_${oldLemma.id}")
        composeRule.runOnIdle { gate.complete(Unit) }
        composeRule.waitForIdle()

        assertEquals(1, count("search_root_header_${next.root.id}"))
        composeRule.onNodeWithTag("search_lemma_chip_all").assertIsSelected()
        scrollListTo(hitTag(next.hits.first()))
        composeRule.onNodeWithTag(hitTag(next.hits.first())).assertIsDisplayed()
    }

    // ── First launch and failures ────────────────────────────────────────────

    private fun hydratingRepository(isHydratedFlow: MutableStateFlow<Boolean>): (BayaanRepository) -> BayaanRepository =
        { real ->
            object : BayaanRepository by real {
                override val isHydrated = isHydratedFlow
            }
        }

    @Test
    fun aSearchDuringUnpackingWaitsAndThenAnswersByItself() {
        val hydrated = MutableStateFlow(false)
        withSearch(
            query = "sudais",
            repositoryOf = hydratingRepository(hydrated),
            prepare = { gateway -> gateway.intercept = { if (hydrated.value) null else emptyPayload(it) } },
        ) { gateway ->
            assertEquals(1, count("search_loading_indicator"))
            assertEquals(0, count("search_no_results"))

            composeRule.runOnIdle { hydrated.value = true }
            composeRule.waitForIdle()
            val reciter = runBlocking { gateway.searchUniversal("sudais") }.catalogHits
                .filterIsInstance<UniversalCatalogHitItem.Reciter>().first().reciter
            assertEquals(1, count("search_reciter_row_${reciter.id}"))
        }
    }

    @Test
    fun matchesFoundAfterUnpackingAreNotHiddenAboveTheList() {
        val hydrated = MutableStateFlow(false)
        lateinit var reciter: UniversalCatalogHitItem.Reciter
        withSearch(
            query = "sudais",
            repositoryOf = hydratingRepository(hydrated),
            prepare = { gateway ->
                reciter = gateway.searchUniversal("sudais").catalogHits
                    .filterIsInstance<UniversalCatalogHitItem.Reciter>().first()
                val surahs = gateway.loadSurahs().take(60).map { UniversalCatalogHitItem.Surah(it, 1.0) }
                gateway.intercept = {
                    emptyPayload(it).copy(catalogHits = if (hydrated.value) listOf(reciter) + surahs else surahs)
                }
            },
        ) {
            composeRule.onNodeWithTag("search_surah_row_1").assertIsDisplayed()
            composeRule.runOnIdle { hydrated.value = true }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("search_reciter_row_${reciter.reciter.id}").assertIsDisplayed()
        }
    }

    @Test
    fun anUnpackThatNeverEndsShowsNoResultsAfterTheWait() {
        withSearch(
            query = "sudais",
            repositoryOf = hydratingRepository(MutableStateFlow(false)),
            prepare = { gateway -> gateway.intercept = { emptyPayload(it) } },
        ) {
            assertEquals(1, count("search_loading_indicator"))
            composeRule.mainClock.advanceTimeBy(10_500L)
            composeRule.waitForIdle()
            assertEquals(0, count("search_loading_indicator"))
            assertEquals(1, count("search_no_results"))
        }
    }

    private suspend fun RecordingGateway.failQuran(keepSurahs: Boolean) {
        val surahs = searchUniversal("البقرة").catalogHits
        intercept = {
            emptyPayload(it).copy(
                catalogHits = if (keepSurahs) surahs else emptyList(),
                isQuranQuery = true,
                quranFailed = true,
            )
        }
    }

    @Test
    fun aFailedQuranSearchKeepsTheSurahsAndSaysSo() =
        withSearch("البقرة", prepare = { it.failQuran(keepSurahs = true) }) { gateway ->
            assertEquals(1, count("search_surah_row_2"))
            assertEquals(1, count("search_quran_error"))
            val searches = gateway.searches.size
            awayAndBack()
            assertEquals("A failed answer is tried again", searches + 1, gateway.searches.size)
        }

    @Test
    fun aFailedQuranSearchAloneIsAnErrorNotNoResults() =
        withSearch("البقرة", prepare = { it.failQuran(keepSurahs = false) }) {
            assertEquals(1, count("search_error_state"))
            assertEquals(0, count("search_no_results"))
        }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun aFailedQuranSearchIsShownOnTheTabletToo() =
        withSearch("البقرة", prepare = { it.failQuran(keepSurahs = true) }) {
            assertEquals(1, count("tablet_search_top_result"))
            assertEquals(1, count("search_quran_error"))
        }

    // ── Root suggestion without ayahs ────────────────────────────────────────

    private fun assertOnlyASuggestion(gateway: UniversalSearchGateway) {
        val outcome = runBlocking { gateway.searchUniversal("فقه") }.quranOutcome as SearchQuranOutcome.Text
        assertTrue("The case needs a query without text hits", outcome.hits.isEmpty())
        assertEquals(1, count("search_root_suggestion_${outcome.rootSuggestions.first().id}"))
        assertEquals(0, count("search_quran_section_header"))
        assertEquals(0, composeRule.onAllNodesWithText("Searched in the Hafs text").fetchSemanticsNodes().size)
    }

    @Test
    fun aSuggestionAloneHasNoAyahHeader() =
        withSearch("فقه", rewayah = RewayahId.WARSH) { assertOnlyASuggestion(it) }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun aSuggestionAloneHasNoAyahCountOnTheTablet() =
        withSearch("فقه", rewayah = RewayahId.WARSH) { gateway ->
            assertOnlyASuggestion(gateway)
            val texts = composeRule.onNodeWithTag("tablet_search_scope_ayahs").fetchSemanticsNode()
                .config[SemanticsProperties.Text].map { it.text }
            assertEquals(1, texts.size)
            click("tablet_search_scope_ayahs")
            assertOnlyASuggestion(gateway)
        }

    // ── Widths and size class ────────────────────────────────────────────────

    private fun widthOf(tag: String): Float =
        composeRule.onNodeWithTag(tag).getUnclippedBoundsInRoot().width.value

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun theTabletRecentsColumnIsLimited() = withSearch("") {
        assertEquals(720f, widthOf("search_idle_list"), 1f)
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun theTabletTopCardIsLimited() = withSearch("the") {
        assertEquals(380f, widthOf("tablet_search_top_result"), 1f)
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun theTabletAyahColumnIsLimited() = withSearch("الرحمن") { gateway ->
        click("tablet_search_scope_ayahs")
        val first = composeRule.onNodeWithTag(hitTag(hits(gateway, "الرحمن").first())).getUnclippedBoundsInRoot()
        assertEquals(680f, first.width.value, 1f)
        assertEquals(640f, (first.left.value + first.right.value) / 2, 1f)
    }

    private fun assertLayout(tablet: Boolean) {
        assertEquals(if (tablet) 1 else 0, count("tablet_search_results"))
        assertEquals(if (tablet) 0 else 1, count("search_results_list"))
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w673dp-h841dp-xhdpi")
    fun aSmallTabletBesideItsSidebarIsATablet() =
        withSearch("الرحمن", paneWidth = 585.dp) { assertLayout(tablet = true) }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h891dp-xhdpi")
    fun aPhoneIsAPhone() = withSearch("الرحمن") { assertLayout(tablet = false) }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w891dp-h411dp-xhdpi")
    fun aPhoneInLandscapeIsAPhone() = withSearch("الرحمن") { assertLayout(tablet = false) }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1024dp-h768dp-xhdpi")
    fun aWideWindowHasTwoColumnsBesideItsSidebar() = withSearch("the", paneWidth = 784.dp) { gateway ->
        val top = runBlocking { gateway.searchUniversal("the") }.catalogHits
        val surah = top.drop(1).filterIsInstance<UniversalCatalogHitItem.Surah>().first().surah
        val card = composeRule.onNodeWithTag("tablet_search_top_result").getUnclippedBoundsInRoot()
        val row = composeRule.onNodeWithTag("tablet_search_surah_${surah.id}").getUnclippedBoundsInRoot()
        assertTrue("Surahs start beside the card", row.left >= card.right)
    }
}
