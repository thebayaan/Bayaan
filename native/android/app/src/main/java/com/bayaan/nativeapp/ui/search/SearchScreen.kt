package com.bayaan.nativeapp.ui.search

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.analytics.currentAnalyticsEvents
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.reciters.rememberSurahPlaybackChooser
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.windowDp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Debounce interval matching `develop-ref/components/search/SearchView.tsx:84`. */
const val UNIVERSAL_SEARCH_DEBOUNCE_MS: Long = 300L

/** Longest wait for the first-launch assets before an empty answer is shown as "No results". */
private const val SEARCH_ASSET_WAIT_MS: Long = 10_000L

/** The widest a list of results gets on a tablet (`SearchView.tsx:934`). */
internal val resultsColumnMaxWidth: Dp
    @Composable @ReadOnlyComposable
    get() = windowDp(720f)

private val TABLET_BOTTOM_CONTENT_INSET = 40.dp

/**
 * Authoritative Android Universal Search screen (`origin/develop@e7495f2e` parity):
 * - Strictly backed by Rust `BayaanEngine` (`searchUniversal`, `searchAdhkarLimited`,
 *   `searchRootById`, `mushafVerseWords`, `listSystemPlaylistsLocalized`, `recentSearchItems*`)
 *   with real cooperative `FfiCancellationToken` cancellation on every keystroke.
 * - ZERO local XML preference recent stores, ZERO Kotlin query classifiers, ZERO RFC-024
 *   reference-jump UI bleed (reference jumps belong strictly in `MushafSearchView`).
 * - Hides `ReciteToSearchRow` cleanly (emits zero nodes) whenever `RECITATION_AVAILABLE == false`.
 * - Full Android non-glass Material 3 / solid surface styling across Phone + Tablet (`>= 600dp`
 *   & `>= 900dp`), Light/Dark themes, and English LTR / Arabic RTL with bundled `Manrope`,
 *   `IBMPlexSansArabic`, `surah_names.ttf`, and Digital Khatt / Uthmani fonts.
 */
@Composable
fun SearchScreen(
    repository: BayaanRepository,
    onOpenPage: (Int) -> Unit,
    onOpenVerse: (VerseKey) -> Unit,
    onOpenSurah: (SurahMeta) -> Unit,
    modifier: Modifier = Modifier,
    onOpenReciter: (String) -> Unit = {},
    onOpenAdhkar: (String) -> Unit = {},
    onReciteToSearch: () -> Unit = {},
    onOpenBrowseReciters: () -> Unit = {},
    onOpenBrowseSurahs: () -> Unit = {},
    onOpenSystemPlaylist: (String) -> Unit = {},
    onPlaySurah: ((SurahMeta) -> Unit)? = null,
    onSurahOptions: ((SurahMeta) -> Unit)? = null,
    searchGateway: UniversalSearchGateway? = null,
    recitationAvailable: Boolean = RecitationAvailability.isRecitationAvailable,
    debounceMs: Long = UNIVERSAL_SEARCH_DEBOUNCE_MS,
    initialQuery: String = "",
    initialSearchActive: Boolean = false,
    onBrowseRecitersForSurah: (SurahMeta) -> Unit = { onOpenBrowseReciters() },
    onOpenQuranHit: ((VerseKey, List<Int>) -> Unit)? = null,
    playerBridge: PlayerBridge? = null,
    downloadExecutor: BayaanDownloadExecutor? = null,
) {
    // Kept in public signature for binary/source compatibility with MainActivity & BayaanDestinations
    // while strictly enforcing origin/develop's no-RFC-024 boundary on Universal Search.
    @Suppress("UNUSED_VARIABLE")
    val ignoredPageCallback = onOpenPage

    val context = LocalContext.current
    val appContext = context.applicationContext
    val focusManager = LocalFocusManager.current
    val keyboardController = LocalSoftwareKeyboardController.current
    val scope = rememberCoroutineScope()
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current

    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val showHafsNote = prefs.rewayah != RewayahId.HAFS
    val appSettings by repository.observeAppSettings().collectAsStateWithLifecycle()
    val textWeight = MushafTextWeight.fromId(appSettings.arabicTextWeight)

    val resolvedGateway = remember(searchGateway, repository, appContext) {
        searchGateway
            ?: (appContext as? BayaanApplication)?.let { app ->
                RustUniversalSearchGateway(engineProvider = { app.nativeEngine.engine })
            }
            ?: RepositoryFallbackSearchGateway(repository)
    }
    val resolvedEngine: BayaanEngine? = remember(resolvedGateway, appContext) {
        (resolvedGateway as? RustUniversalSearchGateway)?.let { runCatching { it.engine }.getOrNull() }
            ?: (appContext as? BayaanApplication)?.nativeEngine?.engine
    }
    val resolvedPlayerBridge = remember(playerBridge, appContext) {
        playerBridge ?: (appContext as? BayaanApplication)?.playerBridge
    }
    // Follows the "Reciter choice" setting and hosts its Select Reciter sheet.
    val chooser = resolvedPlayerBridge?.let { bridge ->
        rememberSurahPlaybackChooser(
            repository = repository,
            playerBridge = bridge,
            onBrowseRecitersForSurah = onBrowseRecitersForSurah,
            engine = resolvedEngine,
        )
    }
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current
    var surahOptionsTarget by remember { mutableStateOf<SurahMeta?>(null) }

    val analyticsEvents = currentAnalyticsEvents()
    val surahGlyphFont = rememberSurahNamesGlyphFont()
    val quranSnippetFont = rememberQuranSnippetFont(prefs.mushafScript)
    val uthmaniLemmaFont = rememberUthmaniLemmaFont()

    var query by rememberSaveable { mutableStateOf(initialQuery) }
    var isSearchActive by rememberSaveable {
        mutableStateOf(initialSearchActive || initialQuery.isNotEmpty())
    }
    val isSearchMode = isSearchActive || query.isNotEmpty()
    val trimmedQuery = query.trim()

    var surahsById by remember { mutableStateOf<Map<Int, SurahMeta>>(emptyMap()) }
    var recitersById by remember { mutableStateOf<Map<String, SearchReciterItem>>(emptyMap()) }
    var recentItems by remember { mutableStateOf<List<SearchRecentItem>>(emptyList()) }
    var recentsLoaded by remember { mutableStateOf(false) }

    val holder: SearchResultsHolder = viewModel()
    val phoneListState = rememberLazyListState()
    // Above the Explore/search crossfade, which disposes Explore while searching.
    val exploreScrollState = rememberScrollState()
    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()

    // Initial hydration from Rust (`surahs`, `listSystemPlaylistsLocalized`, `recentSearchItemsList`,
    // and full 224+ reciters catalog for instant recent-row rendering), repeated once the bundled
    // assets are unpacked. An empty answer never replaces a filled one.
    LaunchedEffect(resolvedGateway, isHydrated) {
        holder.storePlaylists(loadOrDefault(emptyList()) { resolvedGateway.loadSystemPlaylists() })
        val loadedSurahs = loadOrDefault(emptyList()) { resolvedGateway.loadSurahs() }
        if (loadedSurahs.isNotEmpty()) {
            surahsById = loadedSurahs.associateBy { it.id }
        }
        val loadedReciters = loadOrDefault(emptyMap()) { resolvedGateway.loadRecitersById() }
        if (loadedReciters.isNotEmpty()) {
            recitersById = loadedReciters
        }
        loadOrDefault(null) { resolvedGateway.listRecentItems() }?.let { recentItems = it }
        recentsLoaded = true
    }

    // The numbers the recent ayahs have in the mushaf's rewayah, kept with that rewayah so another
    // one never shows them.
    var recentUnits by remember { mutableStateOf<Pair<RewayahId, Map<String, Int>>?>(null) }
    LaunchedEffect(recentItems, prefs.rewayah, isHydrated, resolvedEngine) {
        val rewayah = prefs.rewayah
        val engine = resolvedEngine
        if (rewayah == RewayahId.HAFS || engine == null) return@LaunchedEffect
        recentUnits = rewayah to loadRecentUnitAyahs(recentItems, rewayah, engine, repository)
    }

    // Debounced Universal Search wired strictly to Rust `searchUniversal` + `FfiCancellationToken`.
    // Every keystroke cancels the previous coroutine and cooperatively cancels the in-flight Rust token.
    LaunchedEffect(trimmedQuery, resolvedGateway, debounceMs, isHydrated) {
        if (trimmedQuery.isEmpty()) {
            holder.clear()
            return@LaunchedEffect
        }
        if (holder.hasAnswerFor(trimmedQuery, isHydrated)) {
            return@LaunchedEffect
        }

        try {
            if (debounceMs > 0L) {
                delay(debounceMs)
            }
            val result = resolvedGateway.searchUniversal(trimmedQuery)
            val newReciters = result.catalogHits
                .filterIsInstance<UniversalCatalogHitItem.Reciter>()
                .associate { it.reciter.id to it.reciter }
            if (newReciters.isNotEmpty()) {
                recitersById = recitersById + newReciters
            }
            if (holder.searchedQuery == trimmedQuery && !phoneListState.canScrollBackward) {
                // A repeated search can put better matches first; without this the list stays on its
                // old first row and hides them above the top.
                phoneListState.requestScrollToItem(0)
            }
            // The assets' arrival searches the same words again.
            if (holder.searchedQuery != trimmedQuery) {
                analyticsEvents?.searchPerformed(trimmedQuery, result.catalogHits.size)
            }
            holder.store(result, trimmedQuery, isHydrated)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            holder.store(
                result = UniversalSearchPayload(
                    query = trimmedQuery,
                    catalogHits = emptyList(),
                    adhkarMatches = emptyList(),
                    quranOutcome = SearchQuranOutcome.None,
                    swappedQuranQuery = null,
                    isQuranQuery = false,
                ),
                query = trimmedQuery,
                isHydrated = isHydrated,
                failed = true,
            )
        }
    }

    // While the first launch still unpacks the assets an empty answer means "not searchable yet",
    // but a failed unpack must not leave the spinner on for ever.
    var assetWaitOver by remember(isHydrated, trimmedQuery) { mutableStateOf(false) }
    LaunchedEffect(isHydrated, trimmedQuery) {
        if (!isHydrated && trimmedQuery.isNotEmpty()) {
            delay(SEARCH_ASSET_WAIT_MS)
            assetWaitOver = true
        }
    }
    val awaitingAssets = !isHydrated && !assetWaitOver

    // Root lemma filter reload via Rust `searchRootById(rootId, lemmaId)`.
    val activeRootResult = (holder.payload?.quranOutcome as? SearchQuranOutcome.Root)?.result
    val activeLemmaId = effectiveLemmaId(holder.selectedLemmaId, activeRootResult)
    LaunchedEffect(activeRootResult?.root?.id, activeLemmaId, resolvedGateway) {
        val rootId = activeRootResult?.root?.id
        if (activeLemmaId == null || rootId == null) {
            holder.lemmaFilteredHits = null
            return@LaunchedEffect
        }
        try {
            holder.lemmaFilteredHits = resolvedGateway.searchRootById(rootId = rootId, lemmaId = activeLemmaId)?.hits
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            holder.lemmaFilteredHits = null
        }
    }

    // Compute currently visible verse hits so snippet hydration only touches displayed pages.
    val visibleVerseHits = remember(holder.payload, holder.lemmaFilteredHits, holder.visibleQuranCount) {
        val payload = holder.payload ?: return@remember emptyList<SearchVerseHit>()
        val hits = holder.lemmaFilteredHits?.takeIf { payload.isRootOutcome } ?: payload.verseHits()
        hits.take(holder.visibleQuranCount)
    }

    LaunchedEffect(visibleVerseHits, resolvedGateway, isHydrated) {
        val missing = holder.hitsMissingSnippets(visibleVerseHits, isHydrated)
        if (missing.isEmpty()) return@LaunchedEffect
        try {
            val loaded = resolvedGateway.hydrateVerseSnippets(missing)
            if (loaded.isNotEmpty()) {
                val byHit = missing.mapNotNull { hit -> loaded[hit.verseKey]?.let { hit.snippetKey() to it } }
                holder.addSnippets(byHit.toMap(), isHydrated)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            // Keep graceful fallback rendering
        }
    }

    fun dismissKeyboard() {
        keyboardController?.hide()
        focusManager.clearFocus()
    }

    OnDragStart(phoneListState.interactionSource, ::dismissKeyboard)

    fun cancelSearch() {
        query = ""
        isSearchActive = false
        dismissKeyboard()
    }

    // Hardware Back handling: clear active query first, then exit search mode back to Explore.
    BackHandler(enabled = isSearchMode) {
        if (query.isNotEmpty()) {
            query = ""
        } else {
            cancelSearch()
        }
    }

    fun recordRecent(item: SearchRecentItem) {
        scope.launch {
            val updated = withContext(NonCancellable) {
                runCatching { resolvedGateway.pushRecentItem(item) }.getOrNull()
            }
            if (updated != null) {
                recentItems = updated
            }
        }
    }

    fun clearAllRecents() {
        recentItems = emptyList()
        scope.launch {
            withContext(NonCancellable) {
                runCatching { resolvedGateway.clearRecentItems() }
            }
        }
    }

    fun recordSurahRecent(surah: SurahMeta) {
        recordRecent(
            SearchRecentItem(
                kind = SearchRecentKind.SURAH,
                targetId = surah.id.toString(),
                positions = emptyList(),
                displayLabel = localizedSurahName(surah, strings.isRtl),
                timestampMs = System.currentTimeMillis(),
            ),
        )
    }

    fun handleSelectSurah(surah: SurahMeta) {
        dismissKeyboard()
        recordSurahRecent(surah)
        onOpenSurah(surah)
    }

    fun handleSelectReciter(reciter: SearchReciterItem) {
        dismissKeyboard()
        recordRecent(
            SearchRecentItem(
                kind = SearchRecentKind.RECITER,
                targetId = reciter.id,
                positions = emptyList(),
                displayLabel = reciter.displayName(strings.isRtl),
                timestampMs = System.currentTimeMillis(),
            ),
        )
        onOpenReciter(reciter.id)
    }

    /** Opens an ayah with the words the search matched, where the reader can take them. */
    fun openVerse(verseKey: VerseKey, positions: List<Int>) {
        if (onOpenQuranHit != null) {
            onOpenQuranHit(verseKey, positions.distinct().sorted())
        } else {
            onOpenVerse(verseKey)
        }
    }

    fun handleSelectVerse(hit: SearchVerseHit) {
        dismissKeyboard()
        val label = formatLocalizedVerseLabel(hit.verseKey, surahsById[hit.verseKey.surah], strings)
        recordRecent(
            SearchRecentItem(
                kind = SearchRecentKind.VERSE,
                targetId = hit.verseKey.asKeyString(),
                positions = hit.matchedWordPositions(),
                displayLabel = label,
                timestampMs = System.currentTimeMillis(),
            ),
        )
        openVerse(hit.verseKey, hit.matchedWordPositions())
    }

    fun handleSelectRoot(root: SearchRootInfo) {
        val keyword = strings.get("reader:quranSearch.rootKeyword", fallback = "root")
        scope.launch {
            val formatted = resolvedGateway.formatRootQuery(root.root, keyword)
            query = formatted
            isSearchActive = true
        }
    }

    // Play without a chosen reciter, from a phone long-press and the tablet buttons
    // (`SearchView.tsx:550-604`): remembered like an opened surah, then the "Reciter choice" rule.
    val effectivePlaySurah: (SurahMeta) -> Unit = { surah ->
        dismissKeyboard()
        recordSurahRecent(surah)
        if (onPlaySurah != null) {
            onPlaySurah(surah)
        } else {
            chooser?.play(surah)
        }
    }
    val effectiveSurahOptions: (SurahMeta) -> Unit = { surah ->
        dismissKeyboard()
        if (onSurahOptions != null) {
            onSurahOptions(surah)
        } else {
            surahOptionsTarget = surah
        }
    }

    val resultsPending = trimmedQuery.isNotEmpty() &&
        (holder.searchedQuery != trimmedQuery || holder.searchedWhileHydrated != isHydrated)

    // The size class is the window's (`useResponsive.ts:37-46`), not the pane's beside the sidebar.
    val configuration = LocalConfiguration.current
    val isTablet = TabletLayout.usesSidebar(configuration.screenWidthDp, configuration.screenHeightDp)

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .statusBarsPadding()
            .imePadding()
            .testTag("search_screen"),
    ) {
        // Authoritative Android non-glass Search Bar (`app/(tabs)/(b.search)/index.tsx:161-266`)
        AndroidUniversalSearchBar(
            query = query,
            isSearchActive = isSearchMode,
            onQueryChange = { next ->
                query = next
                if (next.isNotEmpty()) {
                    isSearchActive = true
                }
            },
            onFocus = { isSearchActive = true },
            onClear = { query = "" },
            onCancel = ::cancelSearch,
            onSubmit = { dismissKeyboard() },
        )

        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            val bottomPadding = bottomChromePadding + if (isTablet) TABLET_BOTTOM_CONTENT_INSET else 24.dp

            AnimatedContent(
                targetState = isSearchMode,
                transitionSpec = {
                    fadeIn(animationSpec = tween(durationMillis = 200, delayMillis = 50)) togetherWith
                        fadeOut(animationSpec = tween(durationMillis = 150))
                },
                label = "search_mode_crossfade",
                modifier = Modifier.fillMaxSize(),
            ) { inSearchMode ->
                if (!inSearchMode) {
                    // Composed only with its tiles: an emptier grid would clamp the restored offset.
                    if (holder.playlistsLoaded) {
                        ExploreBentoView(
                            playlists = holder.systemPlaylists,
                            onOpenBrowseReciters = onOpenBrowseReciters,
                            onOpenBrowseSurahs = onOpenBrowseSurahs,
                            onOpenSystemPlaylist = onOpenSystemPlaylist,
                            bottomContentPadding = bottomPadding,
                            scrollState = exploreScrollState,
                        )
                    }
                } else if (trimmedQuery.isEmpty()) {
                    SearchIdleContent(
                        isTablet = isTablet,
                        recentItems = recentItems,
                        recentsLoaded = recentsLoaded,
                        surahsById = surahsById,
                        recitersById = recitersById,
                        surahGlyphFont = surahGlyphFont,
                        recitationAvailable = recitationAvailable,
                        bottomContentPadding = bottomPadding,
                        rewayah = prefs.rewayah,
                        verseUnitAyahs = recentUnits?.takeIf { it.first == prefs.rewayah }?.second.orEmpty(),
                        onReciteToSearch = {
                            dismissKeyboard()
                            onReciteToSearch()
                        },
                        onSelectSurah = ::handleSelectSurah,
                        onSelectReciter = ::handleSelectReciter,
                        onSelectRecentVerse = { recent ->
                            dismissKeyboard()
                            val parsed = VerseKey.parse(recent.targetId)
                            if (parsed != null) {
                                recordRecent(recent.copy(timestampMs = System.currentTimeMillis()))
                                openVerse(parsed, recent.positions)
                            }
                        },
                        onClearAllRecents = ::clearAllRecents,
                    )
                } else {
                    val activePayload = holder.payload
                    val hasResults = activePayload != null && activePayload.hasAnyResults
                    val showsLoading = !hasResults &&
                        (resultsPending || (awaitingAssets && !holder.searchError))
                    if (showsLoading) {
                        Box(
                            modifier = Modifier.fillMaxSize(),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            SearchLoadingIndicatorRow(
                                showSearchingLabel = activePayload?.isQuranQuery == true,
                                modifier = Modifier.widthIn(max = resultsColumnMaxWidth),
                            )
                        }
                    } else if (!hasResults && (holder.searchError || activePayload?.quranFailed == true)) {
                        Box(
                            modifier = Modifier.fillMaxSize(),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            SearchEmptyStateView(
                                title = strings.get(
                                    "reader:quranSearch.loadFailed",
                                    fallback = "Couldn't search the Quran text.",
                                ),
                                subtitle = strings.get(
                                    "home:search.noResultsHint",
                                    fallback = "Try different keywords or check the spelling",
                                ),
                                testTag = "search_error_state",
                                modifier = Modifier.widthIn(max = resultsColumnMaxWidth),
                            )
                        }
                    } else if (activePayload == null || !activePayload.hasAnyResults) {
                        val isQuranOnly = activePayload?.isQuranQuery == true
                        Box(
                            modifier = Modifier.fillMaxSize(),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            SearchEmptyStateView(
                                title = strings.get("common:status.noResults", fallback = "No results found"),
                                subtitle = if (isQuranOnly) {
                                    strings.get(
                                        "reader:quranSearch.noAyahsHint",
                                        fallback = "Try fewer words or another spelling",
                                    )
                                } else {
                                    strings.get(
                                        "home:search.noResultsHint",
                                        fallback = "Try different keywords or check the spelling",
                                    )
                                },
                                testTag = "search_no_results",
                                modifier = Modifier.widthIn(max = resultsColumnMaxWidth),
                            )
                        }
                    } else if (isTablet && !activePayload.isRootOutcome) {
                        TabletSearchResultsView(
                            payload = activePayload,
                            hydratedSnippets = holder.snippets,
                            surahById = surahsById,
                            visibleVerseCount = holder.visibleQuranCount,
                            showHafsNote = showHafsNote,
                            surahGlyphFont = surahGlyphFont,
                            quranFont = quranSnippetFont,
                            textWeight = textWeight,
                            bottomContentPadding = bottomPadding,
                            onScrollStart = ::dismissKeyboard,
                            onSelectSurah = ::handleSelectSurah,
                            onSelectReciter = ::handleSelectReciter,
                            onSelectAdhkar = { adhkar ->
                                dismissKeyboard()
                                onOpenAdhkar(adhkar.id)
                            },
                            onSelectVerse = ::handleSelectVerse,
                            onSelectRoot = ::handleSelectRoot,
                            onShowMoreVerses = holder::showMoreVerses,
                            onPlaySurah = effectivePlaySurah,
                            onSurahOptions = effectiveSurahOptions,
                            awaitingAssets = awaitingAssets,
                        )
                    } else {
                        LaunchedEffect(activePayload.query) {
                            if (holder.scrolledQuery != activePayload.query) {
                                phoneListState.scrollToItem(0)
                                holder.scrolledQuery = activePayload.query
                            }
                        }
                        PhoneUniversalResultsList(
                            payload = activePayload,
                            listState = phoneListState,
                            awaitingAssets = awaitingAssets,
                            hydratedSnippets = holder.snippets,
                            surahById = surahsById,
                            visibleQuranCount = holder.visibleQuranCount,
                            selectedLemmaId = activeLemmaId,
                            lemmaFilteredHits = holder.lemmaFilteredHits,
                            showHafsNote = showHafsNote,
                            isTablet = isTablet,
                            surahGlyphFont = surahGlyphFont,
                            quranFont = quranSnippetFont,
                            textWeight = textWeight,
                            uthmaniLemmaFont = uthmaniLemmaFont,
                            bottomContentPadding = bottomPadding,
                            onSelectSurah = ::handleSelectSurah,
                            onLongPressSurah = effectivePlaySurah,
                            onSelectReciter = ::handleSelectReciter,
                            onSelectAdhkar = { adhkar ->
                                dismissKeyboard()
                                onOpenAdhkar(adhkar.id)
                            },
                            onSelectVerse = ::handleSelectVerse,
                            onSelectRoot = ::handleSelectRoot,
                            onSelectLemma = holder::selectLemma,
                            onShowMoreVerses = holder::showMoreVerses,
                        )
                    }
                }
            }
        }
    }

    SearchSurahOptionsHost(
        surah = surahOptionsTarget,
        engine = resolvedEngine,
        repository = repository,
        dispatch = resolvedPlayerBridge?.let { bridge -> bridge::dispatch },
        onDismiss = { surahOptionsTarget = null },
        onPlay = effectivePlaySurah,
        onOpenInMushaf = ::handleSelectSurah,
        onBrowseRecitersForSurah = onBrowseRecitersForSurah,
        downloadExecutor = downloadExecutor,
    )
}

/** Runs [action] when a finger starts dragging what [source] scrolls (RN `onScrollBeginDrag`). */
@Composable
internal fun OnDragStart(source: InteractionSource, action: () -> Unit) {
    val latestAction by rememberUpdatedState(action)
    LaunchedEffect(source) {
        source.interactions.collect { if (it is DragInteraction.Start) latestAction() }
    }
}

/** [block]'s answer, or [default] when it fails. Cancellation is rethrown so a stale load stops. */
private suspend fun <T> loadOrDefault(default: T, block: suspend () -> T): T = try {
    block()
} catch (cancelled: CancellationException) {
    throw cancelled
} catch (_: Throwable) {
    default
}
