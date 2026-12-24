package com.bayaan.nativeapp.ui.search

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.hifz.ReciteToSearchRow
import com.bayaan.nativeapp.ui.reciters.localizedRewayahShortName
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.SurahOptionsModalSheet
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Debounce interval matching `develop-ref/components/search/SearchView.tsx:84`. */
const val UNIVERSAL_SEARCH_DEBOUNCE_MS: Long = 300L

/** Longest wait for the first-launch assets before an empty answer is shown as "No results". */
private const val SEARCH_ASSET_WAIT_MS: Long = 10_000L

private val TABLET_READING_COLUMN_MAX_WIDTH = 720.dp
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
    val resolvedPlayerBridge = remember(appContext) {
        (appContext as? BayaanApplication)?.playerBridge
    }
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current
    var surahOptionsTarget by remember { mutableStateOf<SurahMeta?>(null) }

    val surahGlyphFont = rememberSurahNamesGlyphFont()
    val quranSnippetFont = rememberQuranSnippetFont()
    val uthmaniLemmaFont = rememberUthmaniLemmaFont()

    var query by rememberSaveable { mutableStateOf(initialQuery) }
    var isSearchActive by rememberSaveable {
        mutableStateOf(initialSearchActive || initialQuery.isNotEmpty())
    }
    val isSearchMode = isSearchActive || query.isNotEmpty()
    val trimmedQuery = query.trim()

    var surahsById by remember { mutableStateOf<Map<Int, SurahMeta>>(emptyMap()) }
    var recitersById by remember { mutableStateOf<Map<String, SearchReciterItem>>(emptyMap()) }
    var systemPlaylists by remember { mutableStateOf<List<SearchSystemPlaylistTile>>(emptyList()) }
    var recentItems by remember { mutableStateOf<List<SearchRecentItem>>(emptyList()) }
    var recentsLoaded by remember { mutableStateOf(false) }

    val holder: SearchResultsHolder = viewModel()
    val phoneListState = rememberLazyListState()
    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()

    // Initial hydration from Rust (`surahs`, `listSystemPlaylistsLocalized`, `recentSearchItemsList`,
    // and full 224+ reciters catalog for instant recent-row rendering), repeated once the bundled
    // assets are unpacked. An empty answer never replaces a filled one.
    LaunchedEffect(resolvedGateway, isHydrated) {
        val loadedSurahs = loadOrDefault(emptyList()) { resolvedGateway.loadSurahs() }
        if (loadedSurahs.isNotEmpty()) {
            surahsById = loadedSurahs.associateBy { it.id }
        }
        val loadedPlaylists = loadOrDefault(emptyList()) { resolvedGateway.loadSystemPlaylists() }
        if (loadedPlaylists.isNotEmpty()) {
            systemPlaylists = loadedPlaylists
        }
        val loadedReciters = loadOrDefault(emptyMap()) { resolvedGateway.loadRecitersById() }
        if (loadedReciters.isNotEmpty()) {
            recitersById = loadedReciters
        }
        loadOrDefault(null) { resolvedGateway.listRecentItems() }?.let { recentItems = it }
        recentsLoaded = true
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

    fun handleSelectSurah(surah: SurahMeta) {
        dismissKeyboard()
        recordRecent(
            SearchRecentItem(
                kind = SearchRecentKind.SURAH,
                targetId = surah.id.toString(),
                positions = emptyList(),
                displayLabel = localizedSurahName(surah, strings.isRtl),
                timestampMs = System.currentTimeMillis(),
            ),
        )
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
        onOpenVerse(hit.verseKey)
    }

    fun handleSelectRoot(root: SearchRootInfo) {
        val keyword = strings.get("reader:quranSearch.rootKeyword", fallback = "root")
        scope.launch {
            val formatted = resolvedGateway.formatRootQuery(root.root, keyword)
            query = formatted
            isSearchActive = true
        }
    }

    // M-03: Default Play & Options handlers so Tablet TopResultCard/rows and Phone long-press
    // ALWAYS work even when MainActivity leaves callbacks null.
    val effectivePlaySurah: (SurahMeta) -> Unit = { surah ->
        dismissKeyboard()
        if (onPlaySurah != null) {
            onPlaySurah(surah)
        } else {
            scope.launch {
                val track = buildDefaultSearchSurahTrack(
                    surah = surah,
                    engine = resolvedEngine,
                    repository = repository,
                    preferredReciterId = prefs.reciterId,
                    strings = strings,
                ) ?: return@launch
                resolvedPlayerBridge?.dispatch(
                    AudioCommand.LoadQueue(
                        source = AudioSourceKind.MAIN,
                        tracks = listOf(track),
                        startIndex = 0,
                        autoPlay = true,
                    ),
                )
            }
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
                    ExploreBentoView(
                        playlists = systemPlaylists,
                        onOpenBrowseReciters = onOpenBrowseReciters,
                        onOpenBrowseSurahs = onOpenBrowseSurahs,
                        onOpenSystemPlaylist = onOpenSystemPlaylist,
                        bottomContentPadding = bottomPadding,
                    )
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
                                onOpenVerse(parsed)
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
                                modifier = Modifier.widthIn(max = TABLET_READING_COLUMN_MAX_WIDTH),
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
                                modifier = Modifier.widthIn(max = TABLET_READING_COLUMN_MAX_WIDTH),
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
                                modifier = Modifier.widthIn(max = TABLET_READING_COLUMN_MAX_WIDTH),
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
                            bottomContentPadding = bottomPadding,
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
                            uthmaniLemmaFont = uthmaniLemmaFont,
                            bottomContentPadding = bottomPadding,
                            onSelectSurah = ::handleSelectSurah,
                            onLongPressSurah = effectiveSurahOptions,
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

    // Built-in Surah Options Modal Sheet for M-03 default onSurahOptions handling
    val optSurah = surahOptionsTarget
    if (optSurah != null) {
        val shareText = strings.format(
            key = "sheets:options.shareListenSurah",
            params = mapOf(
                "surah" to surahDisplayName(optSurah, strings.isRtl),
                "appName" to "Bayaan",
            ),
        )
        val shareUrl = remember(optSurah.id, resolvedEngine) {
            resolvedEngine?.let { eng ->
                runCatching {
                    eng.buildUniversalLinkUrl(
                        FfiDeepLinkRoute.QuranSurah(optSurah.id.toUShort(), null, null, null),
                    )
                }.getOrNull()
            }
        }
        SurahOptionsModalSheet(
            surah = optSurah,
            onDismiss = { surahOptionsTarget = null },
            onPlayNow = { effectivePlaySurah(optSurah) },
            onOpenInMushaf = { handleSelectSurah(optSurah) },
            onPlayNext = resolvedPlayerBridge?.let { bridge ->
                {
                    scope.launch {
                        val track = buildDefaultSearchSurahTrack(
                            surah = optSurah,
                            engine = resolvedEngine,
                            repository = repository,
                            preferredReciterId = prefs.reciterId,
                            strings = strings,
                        ) ?: return@launch
                        bridge.dispatch(AudioCommand.PlayNext(track = track))
                    }
                }
            },
            onAddToQueue = resolvedPlayerBridge?.let { bridge ->
                {
                    scope.launch {
                        val track = buildDefaultSearchSurahTrack(
                            surah = optSurah,
                            engine = resolvedEngine,
                            repository = repository,
                            preferredReciterId = prefs.reciterId,
                            strings = strings,
                        ) ?: return@launch
                        bridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                    }
                }
            },
            onShare = {
                val payloadText = if (!shareUrl.isNullOrBlank()) "$shareText\n$shareUrl" else shareText
                launchSystemShareText(context, payloadText)
            },
        )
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

private suspend fun buildDefaultSearchSurahTrack(
    surah: SurahMeta,
    engine: BayaanEngine?,
    repository: BayaanRepository,
    preferredReciterId: String,
    strings: BayaanStrings,
): AudioTrack? = withContext(Dispatchers.IO) {
    if (engine != null) {
        val explicit = preferredReciterId.takeIf { it.isNotBlank() }?.let { id ->
            runCatching { engine.getReciter(id) }.getOrNull()
        }
        val reciter = explicit?.takeIf { r -> r.rewayat.any { s -> s.surahList.any { it.toInt() == surah.id } } }
            ?: runCatching {
                engine.browseReciters(
                    filter = FfiBrowseRecitersFilter(
                        surahId = surah.id.toUShort(),
                        query = null,
                        teacher = null,
                        student = null,
                        styles = emptyList(),
                        rewayatChipKeys = emptyList(),
                        sortBy = FfiReciterBrowseSortMode.FEATURED,
                    ),
                    arabic = strings.isRtl,
                    cancel = null,
                ).firstOrNull()
            }.getOrNull()
            ?: return@withContext null
        val stream = reciter.rewayat.firstOrNull { s -> s.surahList.any { it.toInt() == surah.id } }
            ?: reciter.rewayat.firstOrNull()
            ?: return@withContext null
        val localPath = repository.resolveLocalSurahPath(reciter.id, stream.id, surah.id)
        val url = localPath ?: runCatching {
            engine.buildSurahAudioUrl(reciter.id, stream.id, surah.id.toUShort())
        }.getOrDefault("")
        if (url.isBlank()) return@withContext null
        AudioTrack(
            id = "${reciter.id}:${stream.id}:${surah.id}",
            source = AudioSourceKind.MAIN,
            title = surahDisplayName(surah, strings.isRtl),
            subtitle = localizedRewayahShortName(stream, engine, strings),
            artist = reciterLocalizedName(reciter, strings.isRtl),
            url = url,
            localPath = localPath,
            artworkUrl = reciter.imageUrl,
            surah = surah.id,
            reciterId = reciter.id,
            rewayahId = stream.id,
        )
    } else {
        val fallbackId = preferredReciterId.takeIf { it.isNotBlank() }
            ?: repository.getReciters().firstOrNull()?.id
            ?: return@withContext null
        runCatching { repository.buildSurahTrack(surah.id, fallbackId, null) }.getOrNull()
    }
}

/**
 * Exact `origin/develop` Android non-glass Search Bar (`app/(tabs)/(b.search)/index.tsx:161-266`):
 * `42dp` height, `12dp` corner radius, `text @ 0.06` fill, `18dp` Search icon (`0.40`),
 * `15sp` regular input, `16dp` clear `×`, and `14sp` medium Cancel button when active.
 */
@Composable
private fun AndroidUniversalSearchBar(
    query: String,
    isSearchActive: Boolean,
    onQueryChange: (String) -> Unit,
    onFocus: () -> Unit,
    onClear: () -> Unit,
    onCancel: () -> Unit,
    onSubmit: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val placeholder = strings.get(
        "home:search.placeholder",
        fallback = "Search surahs, reciters or ayahs",
    )

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .height(42.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(colors.text(0.06f))
                .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(
                imageVector = A5FeatherIcons.Search,
                contentDescription = null,
                modifier = Modifier.size(18.dp),
                tint = colors.text(0.40f),
            )
            Box(
                modifier = Modifier.weight(1f),
                contentAlignment = Alignment.CenterStart,
            ) {
                if (query.isEmpty()) {
                    Text(
                        text = placeholder,
                        style = Bayaan.type.style(15f, FontWeight.Normal),
                        color = colors.text(0.35f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                BasicTextField(
                    value = query,
                    onValueChange = onQueryChange,
                    singleLine = true,
                    textStyle = Bayaan.type.style(15f, FontWeight.Normal).copy(color = colors.text),
                    cursorBrush = SolidColor(colors.text),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = { onSubmit() }),
                    modifier = Modifier
                        .fillMaxWidth()
                        .onFocusChanged { state ->
                            if (state.isFocused) onFocus()
                        }
                        .testTag("search_input_field"),
                )
            }
            if (query.isNotEmpty()) {
                Box(
                    modifier = Modifier
                        .size(28.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .clickable(role = Role.Button, onClick = onClear)
                        .testTag("search_clear_query_button"),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = A5FeatherIcons.Close,
                        contentDescription = strings.get("common:actions.clear", fallback = "Clear"),
                        modifier = Modifier.size(16.dp),
                        tint = colors.text(0.40f),
                    )
                }
            }
        }

        if (isSearchActive) {
            Text(
                text = strings.get("common:actions.cancel", fallback = "Cancel"),
                style = Bayaan.type.style(14f, FontWeight.Medium),
                color = colors.text,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(role = Role.Button, onClick = onCancel)
                    .padding(vertical = 6.dp)
                    .testTag("search_cancel_button"),
            )
        }
    }
}

@Composable
private fun SearchIdleContent(
    isTablet: Boolean,
    recentItems: List<SearchRecentItem>,
    recentsLoaded: Boolean,
    surahsById: Map<Int, SurahMeta>,
    recitersById: Map<String, SearchReciterItem>,
    surahGlyphFont: androidx.compose.ui.text.font.FontFamily,
    recitationAvailable: Boolean,
    bottomContentPadding: Dp,
    onReciteToSearch: () -> Unit,
    onSelectSurah: (SurahMeta) -> Unit,
    onSelectReciter: (SearchReciterItem) -> Unit,
    onSelectRecentVerse: (SearchRecentItem) -> Unit,
    onClearAllRecents: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current

    Box(
        modifier = Modifier.fillMaxSize(),
        contentAlignment = Alignment.TopCenter,
    ) {
        val columnModifier = if (isTablet) {
            Modifier.widthIn(max = TABLET_READING_COLUMN_MAX_WIDTH).fillMaxWidth()
        } else {
            Modifier.fillMaxWidth()
        }

        LazyColumn(
            modifier = columnModifier.testTag("search_idle_list"),
            contentPadding = PaddingValues(top = 4.dp, bottom = bottomContentPadding),
        ) {
            // Entry point 2 (`ReciteToSearchRow.tsx:25`): emits ZERO nodes when RECITATION_AVAILABLE == false.
            if (RecitationAvailability.isReciteToSearchVisible(recitationAvailable)) {
                item(key = "recite_to_search") {
                    ReciteToSearchRow(
                        onClick = onReciteToSearch,
                        recitationAvailable = recitationAvailable,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
                    )
                }
            }

            if (recentItems.isNotEmpty()) {
                item(key = "recent_header") {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 12.dp)
                            .testTag("search_recent_section"),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = strings.get("home:search.recentSearches", fallback = "Recent searches").uppercase(),
                            style = Bayaan.type.style(10.5f, FontWeight.SemiBold, letterSpacing = 1.0.sp),
                            color = colors.textSecondary.copy(alpha = 0.50f),
                        )
                        Text(
                            text = strings.get("common:actions.clear", fallback = "Clear"),
                            style = Bayaan.type.style(11f, FontWeight.Medium),
                            color = colors.textSecondary.copy(alpha = 0.50f),
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .clickable(role = Role.Button, onClick = onClearAllRecents)
                                .padding(vertical = 4.dp)
                                .testTag("search_clear_recents_button"),
                        )
                    }
                }

                items(
                    items = recentItems,
                    key = { "${it.kind.name}_${it.targetId}" },
                ) { recent ->
                    when (recent.kind) {
                        SearchRecentKind.SURAH -> {
                            val sid = recent.targetId.toIntOrNull()
                            val surah = sid?.let { surahsById[it] }
                            if (surah != null) {
                                SurahSearchRow(
                                    surah = surah,
                                    surahGlyphFont = surahGlyphFont,
                                    onClick = { onSelectSurah(surah) },
                                    testTagPrefix = "search_recent_surah",
                                )
                            }
                        }
                        SearchRecentKind.RECITER -> {
                            val reciter = recitersById[recent.targetId]
                                ?: recent.displayLabel?.takeIf { it.isNotBlank() }?.let { label ->
                                    SearchReciterItem(
                                        id = recent.targetId,
                                        name = label,
                                        nameArabic = label,
                                        displayNameEn = label,
                                        displayNameAr = label,
                                        imageUrl = null,
                                        rewayatCount = 0,
                                        primaryRewayahName = null,
                                        hasFollowAlong = false,
                                    )
                                }
                            if (reciter != null) {
                                ReciterSearchRow(
                                    reciter = reciter,
                                    onClick = { onSelectReciter(reciter) },
                                    testTagPrefix = "search_recent_reciter",
                                )
                            }
                        }
                        SearchRecentKind.VERSE -> {
                            RecentVerseRow(
                                item = recent,
                                surahById = surahsById,
                                onClick = { onSelectRecentVerse(recent) },
                            )
                        }
                    }
                }
            } else if (recentsLoaded) {
                item(key = "empty_recents") {
                    SearchEmptyStateView(
                        title = strings.get("home:search.noRecent", fallback = "No recent searches"),
                        subtitle = strings.get(
                            "home:search.noRecentHint",
                            fallback = "Your search history will appear here",
                        ),
                        testTag = "search_empty_recents_state",
                    )
                }
            }
        }
    }
}

@Composable
private fun PhoneUniversalResultsList(
    payload: UniversalSearchPayload,
    listState: LazyListState,
    awaitingAssets: Boolean,
    hydratedSnippets: Map<SnippetKey, SearchHydratedVerseData>,
    surahById: Map<Int, SurahMeta>,
    visibleQuranCount: Int,
    selectedLemmaId: Int?,
    lemmaFilteredHits: List<SearchVerseHit>?,
    showHafsNote: Boolean,
    isTablet: Boolean,
    surahGlyphFont: androidx.compose.ui.text.font.FontFamily,
    quranFont: androidx.compose.ui.text.font.FontFamily,
    uthmaniLemmaFont: androidx.compose.ui.text.font.FontFamily,
    bottomContentPadding: Dp,
    onSelectSurah: (SurahMeta) -> Unit,
    onLongPressSurah: ((SurahMeta) -> Unit)?,
    onSelectReciter: (SearchReciterItem) -> Unit,
    onSelectAdhkar: (SearchAdhkarItem) -> Unit,
    onSelectVerse: (SearchVerseHit) -> Unit,
    onSelectRoot: (SearchRootInfo) -> Unit,
    onSelectLemma: (Int?) -> Unit,
    onShowMoreVerses: () -> Unit,
) {
    val strings = LocalBayaanStrings.current

    Box(
        modifier = Modifier.fillMaxSize(),
        contentAlignment = Alignment.TopCenter,
    ) {
        val listModifier = if (isTablet) {
            Modifier.widthIn(max = TABLET_READING_COLUMN_MAX_WIDTH).fillMaxWidth()
        } else {
            Modifier.fillMaxWidth()
        }

        LazyColumn(
            state = listState,
            modifier = listModifier.testTag("search_results_list"),
            contentPadding = PaddingValues(top = 8.dp, bottom = bottomContentPadding),
        ) {
            // 1. Unified Ranked Catalog Rows (Surahs + Reciters — hidden on Root outcome per SearchView.tsx:311-314)
            if (!payload.isRootOutcome && payload.catalogHits.isNotEmpty()) {
                items(
                    items = payload.catalogHits,
                    key = { hit ->
                        when (hit) {
                            is UniversalCatalogHitItem.Surah -> "cat_surah_${hit.surah.id}"
                            is UniversalCatalogHitItem.Reciter -> "cat_reciter_${hit.reciter.id}"
                        }
                    },
                ) { hit ->
                    when (hit) {
                        is UniversalCatalogHitItem.Surah -> SurahSearchRow(
                            surah = hit.surah,
                            surahGlyphFont = surahGlyphFont,
                            onClick = { onSelectSurah(hit.surah) },
                            onLongClick = onLongPressSurah?.let { fn -> { fn(hit.surah) } },
                        )
                        is UniversalCatalogHitItem.Reciter -> ReciterSearchRow(
                            reciter = hit.reciter,
                            onClick = { onSelectReciter(hit.reciter) },
                        )
                    }
                }
            }

            // 2. Adhkar Catalog Results from Rust `searchAdhkarLimited` (hidden on Root outcome)
            if (!payload.isRootOutcome && payload.adhkarMatches.isNotEmpty()) {
                item(key = "adhkar_section_header") {
                    SearchCatalogSectionHeader(
                        title = strings.get("common:terms.adhkar", fallback = "Adhkar"),
                    )
                }
                items(
                    items = payload.adhkarMatches,
                    key = { "adhkar_${it.id}" },
                ) { adhkar ->
                    AdhkarSearchRow(
                        adhkar = adhkar,
                        onClick = { onSelectAdhkar(adhkar) },
                    )
                }
            }

            if (payload.quranFailed) {
                item(key = "quran_error") {
                    QuranSearchFailureRow(awaitingAssets = awaitingAssets)
                }
            }

            // 3. Offline Quran Text / Root Outcome (`QuranResultRowView.tsx` 1:1)
            when (val outcome = payload.quranOutcome) {
                SearchQuranOutcome.None -> Unit

                is SearchQuranOutcome.Text -> {
                    if (outcome.hits.isNotEmpty()) {
                        item(key = "quran_header") {
                            QuranSectionHeaderRow(
                                ayahCount = outcome.ayahCount,
                                occurrenceCount = outcome.occurrenceCount,
                                matchKind = outcome.kind,
                                showHafsNote = showHafsNote,
                            )
                        }
                    }
                    items(
                        items = outcome.rootSuggestions,
                        key = { "root_sugg_${it.id}" },
                    ) { root ->
                        QuranRootSuggestionRow(
                            root = root,
                            onClick = { onSelectRoot(root) },
                        )
                    }
                    val displayed = outcome.hits.take(visibleQuranCount)
                    items(
                        items = displayed,
                        key = { "verse_${it.verseKey.asKeyString()}_${it.verseIndex}" },
                    ) { hit ->
                        VerseHitRow(
                            hit = hit,
                            hydrated = hydratedSnippets[hit.snippetKey()],
                            surah = surahById[hit.verseKey.surah],
                            quranFont = quranFont,
                            onClick = { onSelectVerse(hit) },
                        )
                    }
                    val remaining = (outcome.hits.size - displayed.size).coerceAtLeast(0)
                    if (remaining > 0) {
                        item(key = "quran_show_more") {
                            QuranShowMoreRow(
                                remainingCount = remaining,
                                onClick = onShowMoreVerses,
                            )
                        }
                    }
                }

                is SearchQuranOutcome.Root -> {
                    val primaryResult = outcome.result
                    val otherCandidates = if (primaryResult != null) {
                        outcome.candidates.filter { it.id != primaryResult.root.id }
                    } else {
                        outcome.candidates
                    }

                    if (primaryResult != null) {
                        item(key = "root_header_${primaryResult.root.id}") {
                            QuranRootHeaderRow(
                                root = primaryResult.root,
                                showHafsNote = showHafsNote,
                            )
                        }
                        if (primaryResult.lemmas.isNotEmpty()) {
                            item(key = "root_lemmas_${primaryResult.root.id}") {
                                QuranRootLemmaChipsRow(
                                    root = primaryResult.root,
                                    lemmas = primaryResult.lemmas,
                                    selectedLemmaId = selectedLemmaId,
                                    uthmaniFont = uthmaniLemmaFont,
                                    onSelectLemma = onSelectLemma,
                                )
                            }
                        }
                        val activeHits = lemmaFilteredHits ?: primaryResult.hits
                        val displayed = activeHits.take(visibleQuranCount)
                        items(
                            items = displayed,
                            key = { "root_verse_${it.verseKey.asKeyString()}_${it.verseIndex}" },
                        ) { hit ->
                            VerseHitRow(
                                hit = hit,
                                hydrated = hydratedSnippets[hit.snippetKey()],
                                surah = surahById[hit.verseKey.surah],
                                quranFont = quranFont,
                                onClick = { onSelectVerse(hit) },
                            )
                        }
                        val remaining = (activeHits.size - displayed.size).coerceAtLeast(0)
                        if (remaining > 0) {
                            item(key = "root_show_more") {
                                QuranShowMoreRow(
                                    remainingCount = remaining,
                                    onClick = onShowMoreVerses,
                                )
                            }
                        }
                    }

                    items(
                        items = otherCandidates,
                        key = { "root_cand_${it.id}" },
                    ) { candidate ->
                        QuranRootSuggestionRow(
                            root = candidate,
                            onClick = { onSelectRoot(candidate) },
                        )
                    }
                }
            }

            item(key = "results_footer") {
                Spacer(Modifier.height(20.dp))
            }
        }
    }
}
