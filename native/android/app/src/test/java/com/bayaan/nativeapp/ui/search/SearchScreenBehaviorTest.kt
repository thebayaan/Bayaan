// @ai-generated
package com.bayaan.nativeapp.ui.search

import android.app.Application
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
// @ai-start
import androidx.compose.ui.semantics.getOrNull
// @ai-end
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
// @ai-start
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onChildren
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
// @ai-end
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
// @ai-start
import androidx.compose.ui.text.TextLayoutResult
// @ai-end
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.DownloadSpec
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.analytics.LocalAnalyticsEvents
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BUILT_IN_DEFAULT_RECITER_ID
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
// @ai-start
import com.bayaan.nativeapp.core.model.MushafScript
// @ai-end
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchMatchSpan
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
// @ai-start
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
// @ai-end
import com.bayaan.nativeapp.ui.reciters.resolveDefaultReciterPlayback
import com.bayaan.nativeapp.ui.reciters.LocalReciterSyncImageLoad
import com.bayaan.nativeapp.ui.reciters.RecordingPlayerBridge
import com.bayaan.nativeapp.ui.reciters.SurahPlaybackTarget
import com.bayaan.nativeapp.ui.reciters.reciterHasSurah
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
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
    val composeRule = createMainThreadComposeRule()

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

    // @ai-start
    private lateinit var session: StagedRustSession

    /** What the screen calls out to, and what a test hands it. */
    private class Host {
        val player = RecordingPlayerBridge()
        val browsedSurahs = CopyOnWriteArrayList<Int>()
        val openedVerses = CopyOnWriteArrayList<VerseKey>()
        val openedHits = CopyOnWriteArrayList<Pair<VerseKey, List<Int>>>()
    }

    private class NoopWorkScheduler : DownloadWorkScheduler {
        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) = Unit

        override fun cancel(taskId: String) = Unit
    }

    private var host = Host()
    // @ai-end

    // @ai-start
    private val sentEvents = mutableListOf<Pair<String, Map<String, Any?>>>()
    // @ai-end

    private fun withSearch(
        query: String,
        paneWidth: Dp? = null,
        rewayah: RewayahId? = null,
        searchActive: Boolean = true,
        repositoryOf: (BayaanRepository) -> BayaanRepository = { it },
        prepare: suspend (RecordingGateway) -> Unit = {},
        // @ai-start
        /** Gives the screen the Rust gateway itself, from which it takes the engine. */
        engineBacked: Boolean = false,
        takesQuranHits: Boolean = false,
        // @ai-end
        // @ai-start
        language: LanguageCode = LanguageCode.EN,
        // @ai-end
        block: (RecordingGateway) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session: StagedRustSession ->
            this.session = session
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val rustGateway = RustUniversalSearchGateway(session.nativeEngine.engine, Dispatchers.Unconfined)
            val gateway = RecordingGateway(rustGateway)
            runBlocking {
                if (rewayah != null) {
                    session.repository.updatePreferences { it.copy(rewayah = rewayah) }
                }
                prepare(gateway)
            }
            val repository = repositoryOf(session.repository)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                // @ai-start
                initialLanguage = language,
                // @ai-end
            )
            val fonts = LocaleFontProvider(File(context.filesDir, "bayaan_data/fonts"), context.assets)
            val catalog = session.repository.getReadingThemeCatalog()
            // @ai-start
            val executor = BayaanDownloadExecutor(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                cachesDir = tempFolder.newFolder(),
                scheduler = NoopWorkScheduler(),
                okHttpClient = OkHttpClient(),
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            )
            // @ai-end
            composeRule.setContent {
                CompositionLocalProvider(
                    LocalBayaanRepository provides repository,
                    LocalReciterSyncImageLoad provides true,
                    LocalAnalyticsEvents provides BayaanAnalyticsEvents { name, values -> sentEvents += name to values },
                ) {
                    BayaanLocalizationProvider(controller = i18n, fontProvider = fonts) {
                        BayaanTheme(
                            readingTheme = catalog.defaultLight,
                            // @ai-start
                            language = language,
                            // @ai-end
                            themeCatalog = catalog,
                        ) {
                            Box(if (paneWidth != null) Modifier.width(paneWidth) else Modifier) {
                                nav = rememberNavController()
                                NavHost(nav, startDestination = "search") {
                                    composable("search") {
                                        SearchScreen(
                                            repository = repository,
                                            onOpenPage = {},
                                            onOpenVerse = {
                                                host.openedVerses += it
                                                nav.navigate("away")
                                            },
                                            onOpenSurah = {},
                                            searchGateway = if (engineBacked) rustGateway else gateway,
                                            // @ai-start
                                            onBrowseRecitersForSurah = { host.browsedSurahs += it.id },
                                            onOpenQuranHit = if (takesQuranHits) {
                                                { key, words -> host.openedHits += key to words }
                                            } else {
                                                null
                                            },
                                            playerBridge = host.player,
                                            downloadExecutor = executor,
                                            // @ai-end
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

    // @ai-start
    @Test
    fun aQueryTypedAgainAfterOneWithoutResultsStartsAtTheTop() = withSearch("الله") { gateway ->
        // Zero only with the first row at the top: rows of the catalogue come before the ayahs.
        fun scrolled(): Float = composeRule.onNodeWithTag("search_results_list").fetchSemanticsNode()
            .config[SemanticsProperties.VerticalScrollAxisRange].value()

        val all = hits(gateway, "الله")
        scrollListTo("search_quran_show_more")
        click("search_quran_show_more")
        scrollListTo(hitTag(all[45]))
        assertTrue("The case needs a scrolled list", scrolled() > 0f)

        gateway.intercept = { query -> if (query == "zzzz") emptyPayload(query) else null }
        type("zzzz")
        assertEquals("The case needs the list gone", 0, count("search_results_list"))
        type("الله")

        assertEquals(0f, scrolled(), 0f)
    }
    // @ai-end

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

    // @ai-start
    // ── Playing a surah without a chosen reciter ─────────────────────────────

    private val engine get() = session.nativeEngine.engine

    private fun setReciterChoice(askEveryTime: Boolean, selection: String) {
        val settings = RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined)
        settings.update { it.copy(askEveryTime = askEveryTime, defaultReciterSelection = selection) }
        settings.close()
    }

    private suspend fun setDefaultReciter(id: String) {
        session.repository.updatePreferences { it.copy(reciterId = id) }
    }

    private fun reciterWithout(surahId: Int): String =
        engine.listRecitersSortedByName(false).first { !reciterHasSurah(it, surahId) }.id

    private fun recentSurahs(gateway: UniversalSearchGateway): List<String> =
        runBlocking { gateway.listRecentItems() }
            .filter { it.kind == SearchRecentKind.SURAH }
            .map { it.targetId }

    /** Runs the main looper between checks: results arrive there, outside composition. */
    private fun waitFor(condition: () -> Boolean) = composeRule.waitUntil(10_000L) {
        composeRule.waitForIdle()
        condition()
    }

    private fun longClick(tag: String) {
        composeRule.onNodeWithTag(tag).performSemanticsAction(SemanticsActions.OnLongClick)
        composeRule.waitForIdle()
    }

    private fun textCount(text: String): Int = composeRule.onAllNodesWithText(text).fetchSemanticsNodes().size

    private fun clickText(text: String) {
        composeRule.onNodeWithText(text).performSemanticsAction(SemanticsActions.OnClick)
        composeRule.waitForIdle()
    }

    private fun assertMulkIsTheTopResult(gateway: UniversalSearchGateway) {
        val top = runBlocking { gateway.searchUniversal("mulk") }.catalogHits.first()
        assertEquals(67, (top as UniversalCatalogHitItem.Surah).surah.id)
    }

    @Test
    fun aLongPressOnAPhoneAsksForTheReciterAndRemembersTheSurah() =
        withSearch("mulk", engineBacked = true) { gateway ->
            longClick("search_surah_row_67")

            waitFor { count("select_reciter_ask") == 1 }
            assertTrue(host.player.commands.isEmpty())
            assertEquals("No options sheet on a phone", 0, count("surah_option_learn_about"))
            assertEquals(listOf("67"), recentSurahs(gateway))
        }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun theTabletPlayButtonFollowsBrowseAll() =
        withSearch("mulk", engineBacked = true, prepare = {
            assertMulkIsTheTopResult(it)
            setReciterChoice(askEveryTime = false, selection = "browseAll")
        }) { gateway ->
            click("tablet_top_result_play")

            assertEquals(listOf(67), host.browsedSurahs.toList())
            assertTrue(host.player.commands.isEmpty())
            assertEquals(listOf("67"), recentSurahs(gateway))
        }

    @Test
    fun aDefaultReciterWithoutTheSurahIsNotReplacedByAnother() =
        withSearch("mulk", engineBacked = true, prepare = {
            setReciterChoice(askEveryTime = false, selection = "useDefault")
            setDefaultReciter(reciterWithout(67))
        }) {
            longClick("search_surah_row_67")

            waitFor { host.browsedSurahs.isNotEmpty() }
            assertEquals(listOf(67), host.browsedSurahs.toList())
            assertTrue(host.player.commands.isEmpty())
        }

    @Test
    fun useDefaultPlaysTheDefaultReciterOnALongPress() =
        withSearch("mulk", engineBacked = true, prepare = {
            setReciterChoice(askEveryTime = false, selection = "useDefault")
        }) {
            longClick("search_surah_row_67")

            waitFor { host.player.commands.isNotEmpty() }
            val load = host.player.commands.single() as AudioCommand.LoadQueue
            assertEquals(BUILT_IN_DEFAULT_RECITER_ID, load.tracks.single().reciterId)
            assertEquals(67, load.tracks.single().surah)
        }

    // ── Tablet surah options ─────────────────────────────────────────────────

    private fun openTopResultOptions() {
        click("tablet_top_result_more")
        waitFor { textCount("Play Now") == 1 }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun theTabletOptionsActOnTheDefaultReciter() =
        withSearch("mulk", engineBacked = true, prepare = { assertMulkIsTheTopResult(it) }) {
            val play = resolveDefaultReciterPlayback(engine, "", 67) as SurahPlaybackTarget.Play
            openTopResultOptions()
            assertEquals(1, textCount("Download"))
            assertEquals(1, textCount("Add to Collection"))
            assertEquals(1, textCount("Share"))

            clickText("Share")
            val chooser = shadowOf(ApplicationProvider.getApplicationContext<Application>()).nextStartedActivity
            @Suppress("DEPRECATION")
            val sent = chooser.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)!!.getStringExtra(Intent.EXTRA_TEXT)!!
            val link = "https://app.thebayaan.com/reciter/${play.reciter.slug}/67?rewayah=${play.stream.id}"
            assertTrue("Shared: $sent", sent.endsWith("\n$link"))

            openTopResultOptions()
            clickText("Add to Loved")
            waitFor {
                engine.listFavoriteSurahs().any {
                    it.surahNumber.toInt() == 67 && it.reciterId == play.reciter.id && it.rewayatId == play.stream.id
                }
            }

            openTopResultOptions()
            assertEquals(1, textCount("Remove from Loved"))
            clickText("Add to Collection")
            waitFor { count("playlist_picker_loved") == 1 }
        }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun theTabletOptionsOfferNothingTheDefaultReciterHasNotRecorded() =
        withSearch("mulk", engineBacked = true, prepare = {
            assertMulkIsTheTopResult(it)
            setDefaultReciter(reciterWithout(67))
        }) {
            openTopResultOptions()
            listOf("Add to Loved", "Download", "Add to Collection", "Share").forEach {
                assertEquals(it, 0, textCount(it))
            }

            clickText("Add to Queue")
            waitFor { host.browsedSurahs.isNotEmpty() }
            assertEquals(listOf(67), host.browsedSurahs.toList())
            assertTrue(host.player.commands.isEmpty())
        }

    // ── Opening an ayah ──────────────────────────────────────────────────────

    @Test
    fun openingAHitSendsItsMatchedWords() = withSearch("الشيطان", takesQuranHits = true) { gateway ->
        val hit = hits(gateway, "الشيطان").first()
        val words = hit.matchedWordPositions().distinct().sorted()
        assertTrue("The case needs matched words", words.isNotEmpty())
        scrollListTo(hitTag(hit))
        click(hitTag(hit))

        assertEquals(listOf(hit.verseKey to words), host.openedHits.toList())
        assertTrue(host.openedVerses.isEmpty())
    }

    private suspend fun RecordingGateway.seedRecentAyah(key: String, positions: List<Int>) {
        pushRecentItem(SearchRecentItem(SearchRecentKind.VERSE, key, positions, null, 1L))
    }

    @Test
    fun aRecentAyahSendsItsMatchedWordsInOrder() =
        withSearch("", takesQuranHits = true, prepare = { it.seedRecentAyah("2:255", listOf(2, 1)) }) {
            click("search_recent_verse_2:255")
            assertEquals(listOf(VerseKey(2, 255) to listOf(1, 2)), host.openedHits.toList())
        }

    // ── Recent ayahs in another rewayah ──────────────────────────────────────

    @Test
    fun aRecentAyahIsNumberedAsTheMushafNumbersIt() =
        withSearch(
            query = "",
            rewayah = RewayahId.WARSH,
            engineBacked = true,
            prepare = { it.seedRecentAyah("106:4", listOf(5)) },
        ) {
            waitFor { textCount("Quraysh 106:5 · Warsh") == 1 }
        }

    @Test
    fun aRecentAyahWhoseVersesFailToLoadSaysItIsHafs() =
        withSearch(
            query = "",
            rewayah = RewayahId.WARSH,
            engineBacked = true,
            repositoryOf = { real ->
                object : BayaanRepository by real {
                    override suspend fun rewayahVerseUnitsForSurah(
                        rewayah: RewayahId,
                        surah: Int,
                    ): List<FfiVerseUnit> = error("no units")
                }
            },
            prepare = { it.seedRecentAyah("106:4", listOf(1)) },
        ) {
            composeRule.waitForIdle()
            assertEquals(1, textCount("Quraysh 106:4 · Hafs"))
        }

    // ── The Explore position ─────────────────────────────────────────────────

    private fun lastExploreTile(gateway: UniversalSearchGateway): String {
        val tiles = runBlocking { gateway.loadSystemPlaylists() }
        val left = tiles.filter { it.column == SearchBentoColumn.LEFT }.maxByOrNull { it.order }!!
        return "explore_tile_${left.id}"
    }

    private fun topOf(tag: String): Float =
        composeRule.onNodeWithTag(tag).getUnclippedBoundsInRoot().top.value

    /** Scrolls Explore to [tile] and returns where it then is. */
    private fun scrollExploreTo(tile: String): Float {
        val start = topOf("explore_tile_all_reciters")
        composeRule.onNodeWithTag(tile).performScrollTo()
        composeRule.waitForIdle()
        assertTrue("The case needs a scrolled grid", topOf("explore_tile_all_reciters") < start)
        return topOf(tile)
    }

    @Test
    fun aCancelledSearchKeepsTheExplorePosition() = withSearch("", searchActive = false) { gateway ->
        val tile = lastExploreTile(gateway)
        val top = scrollExploreTo(tile)

        composeRule.onNodeWithTag("search_input_field").performSemanticsAction(SemanticsActions.RequestFocus)
        composeRule.waitForIdle()
        assertEquals(0, count(tile))
        click("search_cancel_button")

        composeRule.onNodeWithTag(tile).assertIsDisplayed()
        assertEquals(top, topOf(tile), 1f)
    }

    @Test
    fun comingBackToExploreKeepsItsPosition() = withSearch("", searchActive = false) { gateway ->
        val tile = lastExploreTile(gateway)
        val top = scrollExploreTo(tile)

        awayAndBack()

        composeRule.onNodeWithTag(tile).assertIsDisplayed()
        assertEquals(top, topOf(tile), 1f)
    }
    // @ai-end

    // @ai-start
    // ── What the rows show and say ───────────────────────────────────────────

    private fun surah(gateway: UniversalSearchGateway, id: Int) =
        runBlocking { gateway.loadSurahs() }.first { it.id == id }

    @Test
    fun aLemmaNumberIsInTheAppsDigits() = withSearch("root:عود", language = LanguageCode.AR) { gateway ->
        val lemma = root(gateway, "root:عود").lemmas.first { it.lemma.orEmpty().contains('2') }
        val chip = "search_lemma_chip_${lemma.id}"
        composeRule.onNodeWithTag("search_root_lemma_chips").performScrollToNode(hasTestTag(chip))
        val label = composeRule.onNodeWithTag(chip).fetchSemanticsNode().config[SemanticsProperties.Text].first().text
        assertEquals(lemma.lemma!!.replace('2', '٢'), label)
    }

    @Test
    fun ayahResultsAreDrawnInTheMushafsFont() = withSearch(
        "الله",
        prepare = {
            MushafFontLoader.clearCache()
            session.repository.updatePreferences { it.copy(mushafScript = MushafScript.INDO_PAK) }
        },
    ) { gateway ->
        val tag = hitTag(hits(gateway, "الله").first())
        scrollListTo(tag)
        val layouts = mutableListOf<TextLayoutResult>()
        composeRule.onAllNodes(hasAnyAncestor(hasTestTag(tag)), useUnmergedTree = true).fetchSemanticsNodes()
            .forEach { it.config.getOrNull(SemanticsActions.GetTextLayoutResult)?.action?.invoke(layouts) }
        val context = ApplicationProvider.getApplicationContext<Context>()
        val indoPak = MushafFontLoader.loadMushafFontFamily(context, MushafScript.INDO_PAK, RewayahId.HAFS)
        assertTrue(layouts.any { it.layoutInput.style.fontFamily == indoPak })
    }

    @Test
    fun aSurahRowSaysItsSurahAndWhatAPressDoes() = withSearch("mulk") { gateway ->
        val mulk = surah(gateway, 67)
        val row = composeRule.onNodeWithTag("search_surah_row_67").fetchSemanticsNode().config
        assertEquals(
            listOf("Surah ${mulk.name}, ${mulk.translatedNameEnglish}, 30 verses"),
            row[SemanticsProperties.ContentDescription],
        )
        assertEquals("Opens the surah in the reader", row[SemanticsActions.OnClick].label)
        assertEquals("Play", row[SemanticsActions.OnLongClick].label)
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun theTabletButtonsNameTheirSurah() = withSearch("mulk") { gateway ->
        val name = surah(gateway, 67).name
        listOf("Play, $name", "More options, $name").forEach { label ->
            assertEquals(label, 1, composeRule.onAllNodesWithContentDescription(label).fetchSemanticsNodes().size)
        }
    }

    // ── The keyboard ─────────────────────────────────────────────────────────

    @Test
    fun aSearchIsReportedOnceWithItsNumberOfResults() = withSearch("mulk") { gateway ->
        composeRule.waitUntil(10_000L) { sentEvents.isNotEmpty() }
        composeRule.waitForIdle()
        val hits = runBlocking { gateway.searchUniversal("mulk") }.catalogHits.size
        assertEquals(listOf("search_performed" to mapOf("query" to "mulk", "results_count" to hits)), sentEvents)
    }

    @Test
    fun theEmptySearchFieldHasANameAndNothingInsideIt() = withSearch("") {
        val field = composeRule.onNodeWithTag("search_input_field", useUnmergedTree = true)
        field.assertContentDescriptionEquals("Search surahs, reciters or ayahs")
        // Compose keeps the name from Android when the field has children.
        field.onChildren().assertCountEquals(0)
    }

    @Test
    fun theSearchFieldKeepsItsNameOnceTyped() = withSearch("mulk") {
        composeRule.onNodeWithTag("search_input_field")
            .assertContentDescriptionEquals("mulk, Search surahs, reciters or ayahs")
    }

    private fun assertADragClosesTheKeyboard(listTag: String) {
        val field = composeRule.onNodeWithTag("search_input_field")
        field.performSemanticsAction(SemanticsActions.RequestFocus)
        composeRule.waitForIdle()
        field.assertIsFocused()
        composeRule.onNodeWithTag(listTag).performTouchInput { swipeUp() }
        composeRule.waitForIdle()
        field.assertIsNotFocused()
    }

    @Test
    fun draggingThePhoneResultsClosesTheKeyboard() =
        withSearch("الله") { assertADragClosesTheKeyboard("search_results_list") }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun draggingTheTabletResultsClosesTheKeyboard() = withSearch("الرحمن") {
        click("tablet_search_scope_ayahs")
        assertADragClosesTheKeyboard("tablet_search_results")
    }
    // @ai-end
}
