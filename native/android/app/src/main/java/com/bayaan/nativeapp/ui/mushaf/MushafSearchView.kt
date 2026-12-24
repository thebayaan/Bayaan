package com.bayaan.nativeapp.ui.mushaf

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.DragInteraction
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.search.QURAN_SEARCH_PAGE_SIZE
import com.bayaan.nativeapp.ui.search.QuranRootHeaderRow
import com.bayaan.nativeapp.ui.search.QuranRootLemmaChipsRow
import com.bayaan.nativeapp.ui.search.QuranRootSuggestionRow
import com.bayaan.nativeapp.ui.search.QuranSectionHeaderRow
import com.bayaan.nativeapp.ui.search.QuranShowMoreRow
import com.bayaan.nativeapp.ui.search.RepositoryFallbackSearchGateway
import com.bayaan.nativeapp.ui.search.RustUniversalSearchGateway
import com.bayaan.nativeapp.ui.search.SearchEmptyStateView
import com.bayaan.nativeapp.ui.search.SearchHydratedVerseData
import com.bayaan.nativeapp.ui.search.SearchLoadingIndicatorRow
import com.bayaan.nativeapp.ui.search.SearchQuranOutcome
import com.bayaan.nativeapp.ui.search.SearchRootInfo
import com.bayaan.nativeapp.ui.search.SearchVerseHit
import com.bayaan.nativeapp.ui.search.UniversalSearchGateway
import com.bayaan.nativeapp.ui.search.localizedSurahName
import com.bayaan.nativeapp.ui.search.rememberQuranSnippetFont
import com.bayaan.nativeapp.ui.search.rememberUthmaniLemmaFont
import com.bayaan.nativeapp.ui.search.rtlMirror
import com.bayaan.nativeapp.ui.search.surahCalligraphyGlyph
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private enum class QuickJumpSort(val wireValue: String) {
    ASC("asc"),
    DESC("desc"),
    REV("revelation"),
}

/** Shared with the Surahs tab and the browse screen. */
private const val BROWSE_SORT_PREFERENCE = "browseSortOption"

private const val TEXT_SEARCH_DEBOUNCE_MS = 250L

/**
 * Exact `origin/develop` Mushaf Search & Quick Jump Overlay (`MushafSearchView.tsx`,
 * `BookmarkChips.tsx`, `SurahItem.tsx`):
 * - Two-step Back handling (`MAJOR-7`): first Back exits active search / clears focus & query;
 *   second Back dismisses the overlay. Opened with [autoFocusSearch], one Back returns to the page.
 * - Verses are typed, listed and opened in the numbering of [rewayah]; null reads the saved choice.
 * - [onOpenVerse] opens a verse with its words and rewayah; without it [onJumpToVerse] opens its Hafs verse.
 * - Browse header: LEFT flat chevron-left back (`text@60%`) + RIGHT subtle `42dp` `text@4%`
 *   search bar (`1dp text@6%` border, no white fill, no circular `×`).
 * - Flat `BOOKMARKS` section header + neutral `10dp` `text@5%` chips with outline bookmark icon.
 * - Single sort row (`Asc | Desc | Rev`) — ZERO 4-tab bar.
 * - Sticky/grouped `JUZ 1`..`JUZ 30` headers derived from Rust `getPageForJuz(1..30, script)`.
 * - Calligraphic `SurahItem` rows using `surah_names.ttf` + Makkah/Madinah pill badges.
 * - Zero bottom-row mid-glyph clipping (`LazyColumn` `contentPadding(bottom = 44.dp)`).
 */
@Composable
fun MushafSearchView(
    currentPage: Int,
    script: MushafScript,
    bookmarks: List<Bookmark>,
    repository: BayaanRepository,
    themeSpec: ReadingThemeSpec,
    isTablet: Boolean,
    onJumpToPage: (Int) -> Unit,
    onJumpToSurah: (Int) -> Unit,
    onJumpToVerse: (VerseKey) -> Unit,
    onJumpToJuz: (Int) -> Unit,
    onDismiss: () -> Unit,
    autoFocusSearch: Boolean = false,
    rewayah: RewayahId? = null,
    onOpenVerse: ((MushafVerseTarget) -> Unit)? = null,
    recentReads: List<MushafRecentRead> = emptyList(),
    onResumeRead: (Int) -> Unit = {},
    onClearRecentReads: () -> Unit = {},
    searchGateway: UniversalSearchGateway? = null,
) {
    val savedPreferences by repository.observePreferences().collectAsStateWithLifecycle()
    val shownRewayah = rewayah ?: savedPreferences.rewayah
    val content: @Composable (Boolean) -> Unit = { isTabletCard ->
        CompositionLocalProvider(LocalBayaanColors provides remember(themeSpec) { themeSpec.toBayaanColors() }) {
            MushafSearchContent(
                script = script,
                bookmarks = bookmarks,
                repository = repository,
                themeSpec = themeSpec,
                isTabletCard = isTabletCard,
                autoFocusSearch = autoFocusSearch,
                shownRewayah = shownRewayah,
                searchGateway = searchGateway,
                onJumpToPage = onJumpToPage,
                onJumpToSurah = onJumpToSurah,
                onJumpToVerse = onJumpToVerse,
                onOpenVerse = onOpenVerse,
                recentReads = recentReads,
                onResumeRead = onResumeRead,
                onClearRecentReads = onClearRecentReads,
                onJumpToJuz = onJumpToJuz,
                onDismiss = onDismiss,
            )
        }
    }
    if (isTablet) {
        Dialog(
            onDismissRequest = onDismiss,
            properties = DialogProperties(
                usePlatformDefaultWidth = false,
                dismissOnBackPress = false,
            ),
        ) {
            Surface(
                shape = RoundedCornerShape(20.dp),
                color = themeSpec.sheetBackground,
                border = BorderStroke(1.dp, themeSpec.text.copy(alpha = 0.08f)),
                shadowElevation = 12.dp,
                modifier = Modifier
                    .width(560.dp)
                    .height(740.dp)
                    .padding(16.dp),
            ) {
                content(true)
            }
        }
    } else {
        Surface(
            color = themeSpec.background,
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding()
                .imePadding(),
        ) {
            content(false)
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun MushafSearchContent(
    script: MushafScript,
    bookmarks: List<Bookmark>,
    repository: BayaanRepository,
    themeSpec: ReadingThemeSpec,
    isTabletCard: Boolean,
    autoFocusSearch: Boolean,
    shownRewayah: RewayahId,
    searchGateway: UniversalSearchGateway?,
    onJumpToPage: (Int) -> Unit,
    onJumpToSurah: (Int) -> Unit,
    onJumpToVerse: (VerseKey) -> Unit,
    onOpenVerse: ((MushafVerseTarget) -> Unit)?,
    recentReads: List<MushafRecentRead>,
    onResumeRead: (Int) -> Unit,
    onClearRecentReads: () -> Unit,
    onJumpToJuz: (Int) -> Unit,
    onDismiss: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val scope = rememberCoroutineScope()
    val focusManager = LocalFocusManager.current
    val focusRequester = remember { FocusRequester() }
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()
    val appContext = LocalContext.current.applicationContext
    val source = remember(repository, searchGateway, appContext) {
        MushafSearchSource(
            repository = repository,
            gateway = searchGateway
                ?: (appContext as? BayaanApplication)?.let { app ->
                    RustUniversalSearchGateway(engineProvider = { app.nativeEngine.engine })
                }
                ?: RepositoryFallbackSearchGateway(repository),
        )
    }

    var query by rememberSaveable { mutableStateOf("") }
    var searchModeActive by rememberSaveable { mutableStateOf(autoFocusSearch) }
    var sortOrder by rememberSaveable {
        val saved = repository.getPreferenceSync(BROWSE_SORT_PREFERENCE)
        mutableStateOf(QuickJumpSort.entries.firstOrNull { it.wireValue == saved } ?: QuickJumpSort.ASC)
    }
    var surahs by remember { mutableStateOf<List<SurahMeta>>(emptyList()) }
    var juzStartPages by remember { mutableStateOf<Map<Int, Int>>(emptyMap()) }
    var searchHistory by remember { mutableStateOf<List<MushafSearchHistoryEntry>>(emptyList()) }
    var savedVerses by remember { mutableStateOf<List<MushafSavedVerse>>(emptyList()) }
    val verseUnits = remember(source) { mutableStateMapOf<Pair<RewayahId, Int>, List<FfiVerseUnit>>() }

    // The places the query names, and the query they answer.
    var commands by remember { mutableStateOf("" to emptyList<MushafSearchCommand>()) }
    var textSearch by remember { mutableStateOf<MushafTextSearch>(MushafTextSearch.Idle) }
    var visibleHitCount by remember { mutableIntStateOf(QURAN_SEARCH_PAGE_SIZE) }
    var selectedLemmaId by remember { mutableStateOf<Int?>(null) }
    var lemmaHits by remember { mutableStateOf<List<SearchVerseHit>?>(null) }

    val isSearchEngaged = searchModeActive || query.isNotBlank()
    val trimmedQuery = query.trim()
    val surahById = remember(surahs) { surahs.associateBy { it.id } }

    suspend fun unitsOf(rewayah: RewayahId, surah: Int): List<FfiVerseUnit> =
        verseUnits[rewayah to surah]
            ?: source.verseUnits(rewayah, surah).also { if (it.isNotEmpty()) verseUnits[rewayah to surah] = it }

    fun exitSearch() {
        focusManager.clearFocus()
        if (autoFocusSearch) {
            onDismiss()
        } else {
            query = ""
            searchModeActive = false
        }
    }

    BackHandler(enabled = true) {
        if (isSearchEngaged) exitSearch() else onDismiss()
    }

    LaunchedEffect(autoFocusSearch) {
        if (autoFocusSearch) {
            runCatching { focusRequester.requestFocus() }
        }
    }

    LaunchedEffect(repository, script) {
        surahs = orDefault(emptyList()) { repository.getSurahs() }
        juzStartPages = orDefault(emptyMap()) {
            (1..30).associateWith { juz -> repository.getPageForJuz(juz, script) }
        }
        searchHistory = decodeSearchHistory(orDefault(null) { repository.getPreference(MUSHAF_SEARCH_HISTORY_KEY) })
    }

    LaunchedEffect(source, bookmarks) {
        savedVerses = source.savedVerses(bookmarks)
        savedVerses.forEach { saved -> saved.rewayah?.let { unitsOf(it, saved.anchor.surah) } }
    }

    LaunchedEffect(trimmedQuery, surahs, juzStartPages, shownRewayah, source) {
        commands = trimmedQuery to mushafSearchCommands(
            query = trimmedQuery,
            surahs = surahs,
            juzStartPages = juzStartPages,
            rankSurahs = { source.rankSurahs(it, surahs) },
            parseJump = { orDefault(null) { repository.parseSearchJump(it, script) } },
            typedVerse = { surah, ayah ->
                typedVerseTarget(surah, ayah, shownRewayah, unitsOf(shownRewayah, surah.id))
            },
            hafsVerse = { surah, ayah ->
                storedVerseTarget(HafsAnchor(surah.id, ayah), shownRewayah, unitsOf(shownRewayah, surah.id))
            },
        )
    }

    LaunchedEffect(trimmedQuery, source) {
        visibleHitCount = QURAN_SEARCH_PAGE_SIZE
        selectedLemmaId = null
        lemmaHits = null
        if (trimmedQuery.isEmpty() || !source.isQuranQuery(trimmedQuery)) {
            textSearch = MushafTextSearch.Idle
            return@LaunchedEffect
        }
        textSearch = MushafTextSearch.Searching(textSearch.shown)
        delay(TEXT_SEARCH_DEBOUNCE_MS)
        textSearch = orDefault(MushafTextSearch.Failed) { MushafTextSearch.Done(source.searchText(trimmedQuery)) }
    }

    val outcome = textSearch.shown
    val rootResult = (outcome as? SearchQuranOutcome.Root)?.result
    LaunchedEffect(rootResult, selectedLemmaId) {
        val lemma = selectedLemmaId
        visibleHitCount = QURAN_SEARCH_PAGE_SIZE
        lemmaHits = if (rootResult == null || lemma == null) {
            null
        } else {
            orDefault(null) { source.gateway.searchRootById(rootResult.root.id, lemma)?.hits }
        }
    }

    val hits = when (outcome) {
        SearchQuranOutcome.None -> emptyList()
        is SearchQuranOutcome.Text -> outcome.hits
        is SearchQuranOutcome.Root -> lemmaHits ?: rootResult?.hits.orEmpty()
    }
    val visibleHits = remember(hits, visibleHitCount) { hits.take(visibleHitCount) }
    var snippets by remember(hits) { mutableStateOf<Map<VerseKey, SearchHydratedVerseData>>(emptyMap()) }
    // Two hit lists can share their first page, so the page alone does not say that the snippets were emptied.
    LaunchedEffect(hits, visibleHits, shownRewayah) {
        visibleHits.map { it.verseKey.surah }.distinct().forEach { unitsOf(shownRewayah, it) }
        val missing = visibleHits.filter { it.verseKey !in snippets }
        if (missing.isNotEmpty()) {
            val loaded = orDefault<Map<VerseKey, SearchHydratedVerseData>>(emptyMap()) {
                source.gateway.hydrateVerseSnippets(missing)
            }
            snippets = snippets + loaded
        }
    }

    /** Runs to its end even when the overlay closes at once. */
    fun save(write: suspend () -> Unit) {
        scope.launch(start = CoroutineStart.UNDISPATCHED) { withContext(NonCancellable) { write() } }
    }

    fun record(entry: MushafSearchHistoryEntry) = save {
        val updated = decodeSearchHistory(repository.getPreference(MUSHAF_SEARCH_HISTORY_KEY)).withEntry(entry)
        repository.setPreference(MUSHAF_SEARCH_HISTORY_KEY, encodeSearchHistory(updated))
        searchHistory = updated
    }

    fun openVerse(target: MushafVerseTarget) {
        focusManager.clearFocus()
        when {
            onOpenVerse != null -> onOpenVerse(target)
            target.rewayah == shownRewayah -> onJumpToVerse(target.verseKey)
            else -> save {
                repository.updatePreferences { current ->
                    // IndoPak draws Hafs only.
                    val showsRewayah = target.rewayah == RewayahId.HAFS || current.mushafScript != MushafScript.INDO_PAK
                    current.copy(
                        rewayah = target.rewayah,
                        mushafScript = if (showsRewayah) current.mushafScript else MushafScript.MADANI_1421,
                    )
                }
                onJumpToVerse(target.verseKey)
            }
        }
    }

    fun openFoundVerse(target: MushafVerseTarget) {
        val label = verseTargetLabel(target, surahById[target.verseKey.surah], strings)
        record(MushafSearchHistoryEntry.ofVerse(target, label, System.currentTimeMillis()))
        openVerse(target)
    }

    fun openCommand(command: MushafSearchCommand) {
        focusManager.clearFocus()
        val label = commandLabel(command, surahById, surahs, strings).first
        val now = System.currentTimeMillis()
        when (command) {
            is MushafSearchCommand.OpenVerse -> openFoundVerse(command.target)
            is MushafSearchCommand.OpenSurah -> {
                record(MushafSearchHistoryEntry("surah", label, surahId = command.surah.id, timestamp = now))
                onJumpToSurah(command.surah.id)
            }
            is MushafSearchCommand.OpenPage -> {
                record(MushafSearchHistoryEntry("page", label, page = command.page, timestamp = now))
                onJumpToPage(command.page)
            }
            is MushafSearchCommand.OpenJuz -> {
                record(
                    MushafSearchHistoryEntry("juz", label, page = command.page, juz = command.juz, timestamp = now),
                )
                onJumpToJuz(command.juz)
            }
        }
    }

    fun hitTarget(hit: SearchVerseHit): MushafVerseTarget = hitVerseTarget(
        verseKey = hit.verseKey,
        positions = hit.matchedWordPositions().toSet(),
        rewayah = shownRewayah,
        units = verseUnits[shownRewayah to hit.verseKey.surah].orEmpty(),
    )

    fun openHistory(entry: MushafSearchHistoryEntry) {
        focusManager.clearFocus()
        val anchor = entry.hafsAnchor
        val flashVerse = entry.flash?.let { HafsAnchor.parse(it.verseKey) }?.verseKey
        when {
            anchor != null -> scope.launch {
                val target = storedVerseTarget(anchor, shownRewayah, unitsOf(shownRewayah, anchor.surah))
                openVerse(
                    if (flashVerse == null) {
                        target
                    } else {
                        target.copy(verseKey = flashVerse, flashPositions = entry.flash?.positions.orEmpty().toSet())
                    },
                )
            }
            entry.type == "juz" && entry.juz != null -> onJumpToJuz(entry.juz)
            entry.page != null -> onJumpToPage(entry.page)
            entry.surahId != null -> onJumpToSurah(entry.surahId)
        }
    }

    fun openSaved(saved: MushafSavedVerse) {
        val rewayah = saved.rewayah ?: shownRewayah
        scope.launch {
            openVerse(storedVerseTarget(saved.anchor, rewayah, unitsOf(rewayah, saved.anchor.surah)))
        }
    }

    fun changeSort(order: QuickJumpSort) {
        sortOrder = order
        save { repository.setPreference(BROWSE_SORT_PREFERENCE, order.wireValue) }
    }

    val mayBeRoot = remember(source, trimmedQuery) { source.mayBeRootQuery(trimmedQuery) }
    val commandsShown = showsSearchCommands(textSearch, mayBeRoot)

    val juzGroups: List<Pair<Int, List<SurahMeta>>> = remember(surahs, juzStartPages, sortOrder) {
        if (surahs.isEmpty() || sortOrder == QuickJumpSort.REV) {
            emptyList()
        } else {
            val ordered = if (sortOrder == QuickJumpSort.DESC) {
                surahs.sortedByDescending { it.id }
            } else {
                surahs.sortedBy { it.id }
            }
            ordered.groupBy { surah ->
                juzStartPages.filterValues { surah.startPage >= it }.keys.maxOrNull() ?: 1
            }.toList()
        }
    }

    val revSortedSurahs = remember(surahs, sortOrder) {
        if (sortOrder == QuickJumpSort.REV) surahs.sortedBy { it.revelationOrder } else emptyList()
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .testTag("mushaf_search_root"),
    ) {
        // 1. Exact develop-ref header: LEFT flat chevron-left back + RIGHT subtle 42dp search input
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 10.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            IconButton(
                onClick = { if (isSearchEngaged) exitSearch() else onDismiss() },
                modifier = Modifier
                    .size(44.dp)
                    .testTag("mushaf_search_back_button"),
            ) {
                Icon(
                    imageVector = if (isTabletCard && !isSearchEngaged) {
                        BayaanMushafIcons.Close
                    } else {
                        BayaanMushafIcons.ChevronLeft
                    },
                    contentDescription = strings.get("common:actions.back", fallback = "Back"),
                    tint = themeSpec.text.copy(alpha = 0.60f),
                    modifier = Modifier
                        .size(22.dp)
                        .rtlMirror(strings.isRtl),
                )
            }

            // Subtle 42dp text@4% search bar (NO white fill, NO circular X)
            Row(
                modifier = Modifier
                    .weight(1f)
                    .height(42.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(themeSpec.text.copy(alpha = 0.04f))
                    .border(1.dp, themeSpec.text.copy(alpha = 0.06f), RoundedCornerShape(10.dp))
                    .clickable {
                        searchModeActive = true
                        runCatching { focusRequester.requestFocus() }
                    }
                    .padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(
                    imageVector = BayaanMushafIcons.Search,
                    contentDescription = null,
                    tint = themeSpec.textSecondary.copy(alpha = if (isSearchEngaged) 0.55f else 0.25f),
                    modifier = Modifier.size(16.dp),
                )
                Box(
                    modifier = Modifier.weight(1f),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    if (query.isEmpty()) {
                        Text(
                            text = strings.get(
                                "reader:search.placeholder",
                                fallback = "Search surahs, ayahs, pages, or juz…",
                            ),
                            fontSize = 13.5.sp,
                            color = themeSpec.text.copy(alpha = if (isSearchEngaged) 0.45f else 0.35f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    BasicTextField(
                        value = query,
                        onValueChange = {
                            query = it
                            if (it.isNotEmpty()) searchModeActive = true
                        },
                        singleLine = true,
                        textStyle = TextStyle(
                            fontFamily = Bayaan.type.family,
                            fontSize = 14.sp,
                            color = themeSpec.text,
                        ),
                        cursorBrush = SolidColor(themeSpec.text),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                        keyboardActions = KeyboardActions(
                            onSearch = {
                                // Opens the one page, juz or verse the query names; otherwise shows the results.
                                val named = commands.second.singleOrNull()
                                    ?.takeIf { commands.first == trimmedQuery && commandsShown }
                                    ?.takeIf { it !is MushafSearchCommand.OpenSurah }
                                if (named != null) openCommand(named) else focusManager.clearFocus()
                            },
                        ),
                        modifier = Modifier
                            .fillMaxWidth()
                            .focusRequester(focusRequester)
                            .onFocusChanged { st ->
                                if (st.isFocused) searchModeActive = true
                            }
                            .testTag("mushaf_search_input"),
                    )
                }
                if (query.isNotEmpty()) {
                    IconButton(
                        onClick = { query = "" },
                        modifier = Modifier
                            .size(26.dp)
                            .testTag("mushaf_search_clear"),
                    ) {
                        Icon(
                            imageVector = BayaanMushafIcons.Close,
                            contentDescription = strings.get("common:actions.clear", fallback = "Clear"),
                            tint = themeSpec.textSecondary,
                            modifier = Modifier.size(15.dp),
                        )
                    }
                }
            }

            if (isSearchEngaged) {
                Text(
                    text = strings.get("common:actions.cancel", fallback = "Cancel"),
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = themeSpec.textSecondary,
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(role = Role.Button, onClick = ::exitSearch)
                        .padding(horizontal = 8.dp, vertical = 8.dp)
                        .testTag("mushaf_search_cancel"),
                )
            }
        }

        // 2. Active Search View vs Browse View
        if (isSearchEngaged && trimmedQuery.isEmpty()) {
            SearchHistoryList(
                entries = searchHistory,
                shownRewayah = shownRewayah,
                themeSpec = themeSpec,
                onOpen = ::openHistory,
                onClear = {
                    searchHistory = emptyList()
                    save { repository.setPreference(MUSHAF_SEARCH_HISTORY_KEY, encodeSearchHistory(emptyList())) }
                },
            )
        } else if (isSearchEngaged) {
            val listState = rememberLazyListState()
            var userDragged by remember { mutableStateOf(false) }
            LaunchedEffect(listState) {
                listState.interactionSource.interactions.collect {
                    if (it is DragInteraction.Start) {
                        userDragged = true
                        focusManager.clearFocus()
                    }
                }
            }
            // The rows of a query arrive in steps, and the list would follow its old first row past better
            // matches. It stays at the top until the user drags it. Not a LaunchedEffect: that one runs after
            // the new rows are laid out.
            DisposableEffect(trimmedQuery) {
                userDragged = false
                onDispose {}
            }
            DisposableEffect(trimmedQuery, commands, textSearch) {
                if (!userDragged) listState.requestScrollToItem(0)
                onDispose {}
            }
            val shownCommands = if (commandsShown) commands.second else emptyList()
            val quranFont = rememberQuranSnippetFont()
            val lemmaFont = rememberUthmaniLemmaFont()
            val showHafsNote = shownRewayah != RewayahId.HAFS

            fun LazyListScope.rootSuggestions(roots: List<SearchRootInfo>) {
                items(roots, key = { "root_${it.id}" }) { root ->
                    QuranRootSuggestionRow(
                        root = root,
                        onClick = {
                            scope.launch {
                                query = source.gateway.formatRootQuery(
                                    root = root.root,
                                    keyword = strings.get("reader:quranSearch.rootKeyword", fallback = "root"),
                                )
                            }
                        },
                    )
                }
            }

            LazyColumn(
                state = listState,
                modifier = Modifier
                    .fillMaxSize()
                    .testTag("mushaf_search_results"),
                contentPadding = PaddingValues(bottom = 44.dp),
            ) {
                items(shownCommands, key = ::commandKey) { command ->
                    if (command is MushafSearchCommand.OpenSurah) {
                        SurahCalligraphyRow(
                            surah = command.surah,
                            surahGlyphFont = surahGlyphFont,
                            themeSpec = themeSpec,
                            onClick = { openCommand(command) },
                        )
                    } else {
                        val (primary, secondary) = commandLabel(command, surahById, surahs, strings)
                        SearchCommandRow(
                            primary = primary,
                            secondary = secondary,
                            themeSpec = themeSpec,
                            onClick = { openCommand(command) },
                        )
                    }
                }

                when (outcome) {
                    SearchQuranOutcome.None -> Unit
                    is SearchQuranOutcome.Text -> {
                        if (outcome.hits.isNotEmpty()) {
                            item(key = "text_header") {
                                QuranSectionHeaderRow(
                                    ayahCount = outcome.ayahCount,
                                    occurrenceCount = outcome.occurrenceCount,
                                    matchKind = outcome.kind,
                                    showHafsNote = showHafsNote,
                                )
                            }
                        }
                        rootSuggestions(outcome.rootSuggestions)
                    }
                    is SearchQuranOutcome.Root -> if (rootResult != null) {
                        item(key = "root_header") {
                            QuranRootHeaderRow(root = rootResult.root, showHafsNote = showHafsNote)
                        }
                        item(key = "root_lemmas") {
                            QuranRootLemmaChipsRow(
                                root = rootResult.root,
                                lemmas = rootResult.lemmas,
                                selectedLemmaId = selectedLemmaId,
                                uthmaniFont = lemmaFont,
                                onSelectLemma = { selectedLemmaId = it },
                            )
                        }
                    }
                }

                items(visibleHits, key = { "hit_${it.verseKey.asKeyString()}" }) { hit ->
                    SearchHitRow(
                        label = verseTargetLabel(hitTarget(hit), surahById[hit.verseKey.surah], strings),
                        hit = hit,
                        snippet = snippets[hit.verseKey]?.snippet,
                        quranFont = quranFont,
                        onClick = { openFoundVerse(hitTarget(hit)) },
                    )
                }
                if (hits.size > visibleHits.size) {
                    item(key = "show_more") {
                        QuranShowMoreRow(
                            remainingCount = hits.size - visibleHits.size,
                            onClick = { visibleHitCount += QURAN_SEARCH_PAGE_SIZE },
                        )
                    }
                }
                if (outcome is SearchQuranOutcome.Root && rootResult != null) {
                    rootSuggestions(outcome.candidates.filter { it.id != rootResult.root.id })
                }

                val state = textSearch
                val hasTextRows = when (outcome) {
                    SearchQuranOutcome.None -> false
                    is SearchQuranOutcome.Text -> outcome.hits.isNotEmpty() || outcome.rootSuggestions.isNotEmpty()
                    is SearchQuranOutcome.Root -> rootResult != null
                }
                when {
                    state is MushafTextSearch.Searching && !hasTextRows -> item(key = "searching") {
                        SearchLoadingIndicatorRow(showSearchingLabel = true)
                    }
                    state is MushafTextSearch.Failed -> item(key = "failed") {
                        Text(
                            text = strings.get(
                                "reader:quranSearch.loadFailed",
                                fallback = "Couldn't search the Quran text.",
                            ),
                            style = Bayaan.type.style(13f, FontWeight.Medium),
                            color = themeSpec.textSecondary,
                            modifier = Modifier.padding(16.dp),
                        )
                    }
                    !hasTextRows && shownCommands.isEmpty() && surahs.isNotEmpty() && commands.first == trimmedQuery ->
                        item(key = "no_results") {
                            SearchEmptyStateView(
                                title = strings.statusNoResults,
                                subtitle = if (state is MushafTextSearch.Done) {
                                    strings.get(
                                        "reader:quranSearch.noAyahsHint",
                                        fallback = "Try fewer words or another spelling",
                                    )
                                } else {
                                    ""
                                },
                                testTag = "mushaf_search_no_results",
                            )
                        }
                }
            }
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .testTag("mushaf_search_browse"),
                contentPadding = PaddingValues(bottom = 44.dp),
            ) {
                if (recentReads.isNotEmpty()) {
                    item(key = "recent_reads") {
                        ChipSection(
                            title = strings.get("reader:search.recentReads", fallback = "Recent reads"),
                            themeSpec = themeSpec,
                            onClear = onClearRecentReads,
                        ) {
                            itemsIndexed(recentReads) { index, read ->
                                SearchChip(themeSpec = themeSpec, onClick = { onResumeRead(index) }) {
                                    ChipText(
                                        text = surahById[read.surahId]?.let { localizedSurahName(it, strings.isRtl) }.orEmpty(),
                                        color = themeSpec.text,
                                    )
                                    ChipText(
                                        text = strings.pageLabel(read.page),
                                        color = themeSpec.textSecondary.copy(alpha = 0.72f),
                                    )
                                }
                            }
                        }
                    }
                }

                if (savedVerses.isNotEmpty()) {
                    item(key = "bookmarks_section") {
                        ChipSection(
                            title = strings.get("common:terms.bookmarks", fallback = "Bookmarks"),
                            themeSpec = themeSpec,
                        ) {
                            items(savedVerses, key = { it.id }) { saved ->
                                SearchChip(themeSpec = themeSpec, onClick = { openSaved(saved) }) {
                                    Icon(
                                        imageVector = BayaanMushafIcons.BookmarkOutline,
                                        contentDescription = null,
                                        tint = themeSpec.textSecondary,
                                        modifier = Modifier.size(12.dp),
                                    )
                                    ChipText(
                                        text = savedVerseLabel(
                                            saved = saved,
                                            units = saved.rewayah
                                                ?.let { verseUnits[it to saved.anchor.surah] }
                                                .orEmpty(),
                                            shown = shownRewayah,
                                            surah = surahById[saved.anchor.surah],
                                            strings = strings,
                                        ),
                                        color = themeSpec.text,
                                    )
                                }
                            }
                        }
                    }
                }

                // Sort Bar: Asc | Desc | Rev (NO 4-tab bar!)
                item(key = "sort_bar") {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 6.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        SortPillButton(
                            label = strings.get("reader:search.sortAsc", fallback = "Asc"),
                            icon = BayaanMushafIcons.ArrowUp,
                            active = sortOrder == QuickJumpSort.ASC,
                            themeSpec = themeSpec,
                            onClick = { changeSort(QuickJumpSort.ASC) },
                        )
                        SortPillButton(
                            label = strings.get("reader:search.sortDesc", fallback = "Desc"),
                            icon = BayaanMushafIcons.ArrowDown,
                            active = sortOrder == QuickJumpSort.DESC,
                            themeSpec = themeSpec,
                            onClick = { changeSort(QuickJumpSort.DESC) },
                        )
                        SortPillButton(
                            label = strings.get("reader:search.sortRevelation", fallback = "Rev"),
                            icon = BayaanMushafIcons.Calendar,
                            active = sortOrder == QuickJumpSort.REV,
                            themeSpec = themeSpec,
                            onClick = { changeSort(QuickJumpSort.REV) },
                        )
                    }
                    Spacer(modifier = Modifier.height(4.dp))
                }

                // Grouped by JUZ (Asc / Desc) or flat Revelation Order (Rev)
                if (sortOrder == QuickJumpSort.REV) {
                    items(revSortedSurahs, key = { "rev_${it.id}" }) { surah ->
                        SurahCalligraphyRow(
                            surah = surah,
                            surahGlyphFont = surahGlyphFont,
                            themeSpec = themeSpec,
                            onClick = { onJumpToSurah(surah.id) },
                        )
                    }
                } else {
                    juzGroups.forEach { (juzNumber, juzSurahs) ->
                        stickyHeader(key = "juz_hdr_$juzNumber") {
                            JuzSectionHeader(
                                juzNumber = juzNumber,
                                themeSpec = themeSpec,
                                onClick = { onJumpToJuz(juzNumber) },
                            )
                        }
                        items(juzSurahs, key = { "surah_${juzNumber}_${it.id}" }) { surah ->
                            SurahCalligraphyRow(
                                surah = surah,
                                surahGlyphFont = surahGlyphFont,
                                themeSpec = themeSpec,
                                onClick = { onJumpToSurah(surah.id) },
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SortPillButton(
    label: String,
    icon: ImageVector,
    active: Boolean,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .clip(RoundedCornerShape(16.dp))
            .background(if (active) themeSpec.text.copy(alpha = 0.10f) else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = if (active) themeSpec.text else themeSpec.textSecondary,
            modifier = Modifier.size(14.dp),
        )
        Text(
            text = label,
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (active) themeSpec.text else themeSpec.textSecondary,
        )
    }
}

@Composable
private fun JuzSectionHeader(
    juzNumber: Int,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val label = if (juzNumber == 30) {
        strings.get("reader:search.juzAmma", fallback = "Juz 'Amma")
    } else {
        strings.juzLabel(juzNumber)
    }
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(themeSpec.background)
            .clickable(onClick = onClick)
            .padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 6.dp),
    ) {
        Text(
            text = label.uppercase(),
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = if (strings.allowsLetterSpacing) 0.8.sp else 0.sp,
            color = themeSpec.textSecondary,
        )
    }
}

/**
 * Exact `develop-ref` `SurahItem.tsx:297-331,460-542` row:
 * - Left: `60×45dp` calligraphic `surah_names.ttf` glyph (`20sp`)
 * - Center column: `"1. Al-Fatihah"` (`13sp Bold`), English meaning (`11sp Medium`), and stacked
 *   compact `3dp`-radius Makkah/Madinah location pill (`9sp Medium`) underneath (`alignStart`)
 * - ZERO horizontal dividers between Surah rows.
 */
@Composable
private fun SurahCalligraphyRow(
    surah: SurahMeta,
    surahGlyphFont: androidx.compose.ui.text.font.FontFamily,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val glyph = surahCalligraphyGlyph(surah.id)
    val isMakki = surah.revelationPlace == RevelationPlace.MAKKAH
    val placeLabel = if (isMakki) {
        strings.get("home:surahItem.makkah", fallback = "Makkah")
    } else {
        strings.get("home:surahItem.madinah", fallback = "Madinah")
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .padding(start = 12.dp, end = 16.dp, top = 8.dp, bottom = 8.dp)
            .testTag("mushaf_search_surah_${surah.id}"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        // Left: Calligraphic surah_names.ttf glyph (60x45dp)
        Box(
            modifier = Modifier.size(width = 60.dp, height = 45.dp),
            contentAlignment = Alignment.Center,
        ) {
            if (glyph != null) {
                Text(
                    text = glyph,
                    fontFamily = surahGlyphFont,
                    fontSize = 20.sp,
                    color = themeSpec.text,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                )
            } else {
                Text(
                    text = surah.nameArabic,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = themeSpec.text,
                    maxLines = 1,
                )
            }
        }

        // Center info column: Name, meaning, and compact stacked Makkah/Madinah badge
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = if (strings.isRtl) {
                    "${strings.formatNumber(surah.id)}. ${surah.nameArabic}"
                } else {
                    "${surah.id}. ${surah.name}"
                },
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold,
                color = themeSpec.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = if (strings.isRtl) {
                    strings.ayahCount(surah.versesCount)
                } else {
                    surah.translatedNameEnglish
                },
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium,
                color = themeSpec.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Row(
                modifier = Modifier
                    .padding(top = 1.dp)
                    .clip(RoundedCornerShape(3.dp))
                    .background(themeSpec.card.copy(alpha = 0.80f))
                    .border(1.dp, themeSpec.text.copy(alpha = 0.10f), RoundedCornerShape(3.dp))
                    .padding(horizontal = 5.dp, vertical = 1.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                BayaanIconImage(
                    icon = if (isMakki) BayaanIcon.Makkah else BayaanIcon.Madinah,
                    contentDescription = null,
                    modifier = Modifier.size(13.dp),
                    tint = themeSpec.textSecondary,
                )
                Text(
                    text = placeLabel,
                    fontSize = 9.sp,
                    fontWeight = FontWeight.Medium,
                    color = themeSpec.textSecondary,
                )
            }
        }
    }
}
