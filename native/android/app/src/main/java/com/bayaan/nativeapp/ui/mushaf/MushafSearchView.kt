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
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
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
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.fieldPlaceholder
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.components.textFieldLabel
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
import com.bayaan.nativeapp.ui.search.effectiveLemmaId
import com.bayaan.nativeapp.ui.search.rememberQuranSnippetFont
import com.bayaan.nativeapp.ui.search.rememberUthmaniLemmaFont
import com.bayaan.nativeapp.ui.search.rtlMirror
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.DialogSystemBars
import com.bayaan.nativeapp.ui.theme.LocalBayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.windowDp
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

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
 *   search bar (`1dp text@6%` border, no white fill). While searching: the bar and Cancel, no back.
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
    // The form it was opened with, so that the search stays when a foldable is unfolded.
    val isCard = remember { isTablet }
    if (isCard) {
        Dialog(
            onDismissRequest = onDismiss,
            properties = DialogProperties(
                usePlatformDefaultWidth = false,
                dismissOnBackPress = false,
            ),
        ) {
            DialogSystemBars(isDark = themeSpec.isDark)
            Surface(
                shape = RoundedCornerShape(20.dp),
                color = themeSpec.sheetBackground,
                border = BorderStroke(1.dp, themeSpec.text.copy(alpha = 0.08f)),
                shadowElevation = 12.dp,
                // `TabletDialog.tsx`: 560 by 740, or what the window leaves.
                modifier = Modifier
                    .padding(24.dp)
                    .widthIn(max = windowDp(560f))
                    .fillMaxWidth()
                    .heightIn(max = windowDp(740f))
                    .fillMaxHeight()
                    .skipLayoutWithoutRoom(),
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
            parseJump = { orDefault(null) { repository.parseSearchJump(it, script, shownRewayah) } },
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
    // The chips of the last root stay up while the next one is searched, and a tap can still land on them.
    val activeLemmaId = effectiveLemmaId(selectedLemmaId, rootResult)
    LaunchedEffect(rootResult, activeLemmaId) {
        val lemma = activeLemmaId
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

    fun openHit(target: MushafVerseTarget) {
        if (target.rewayah == RewayahId.HAFS || target.unit != null) {
            openFoundVerse(target)
        } else {
            // The basmala that Warsh and others do not count: no verse the search history could name.
            openVerse(target)
        }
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
        // 1. RN's two headers: back and field while browsing, field and Cancel while searching.
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(
                    start = if (isSearchEngaged) 16.dp else 12.dp,
                    end = if (isSearchEngaged) 16.dp else 12.dp,
                    top = if (isSearchEngaged) 4.dp else 10.dp,
                    bottom = if (isSearchEngaged) 4.dp else 6.dp,
                ),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(if (isSearchEngaged) 8.dp else 4.dp),
        ) {
            if (!isSearchEngaged) {
                IconButton(
                    onClick = onDismiss,
                    modifier = Modifier
                        .size(windowDp(44f))
                        .testTag("mushaf_search_back_button"),
                ) {
                    Icon(
                        imageVector = if (isTabletCard) BayaanMushafIcons.Close else BayaanMushafIcons.ChevronLeft,
                        contentDescription = strings.get("common:actions.back", fallback = "Back"),
                        tint = themeSpec.text.copy(alpha = 0.60f),
                        modifier = Modifier
                            .size(20.dp)
                            .rtlMirror(strings.isRtl),
                    )
                }
            }

            // text@4% search bar (NO white fill); it grows with a large font
            Row(
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = if (isSearchEngaged) 40.dp else 42.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(themeSpec.text.copy(alpha = 0.04f))
                    .border(1.dp, themeSpec.text.copy(alpha = 0.06f), RoundedCornerShape(12.dp))
                    .clickable {
                        searchModeActive = true
                        runCatching { focusRequester.requestFocus() }
                    }
                    .padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(
                    imageVector = BayaanMushafIcons.Search,
                    contentDescription = null,
                    tint = themeSpec.textSecondary.copy(alpha = if (isSearchEngaged) 0.80f else 0.25f),
                    modifier = Modifier
                        .padding(horizontal = 8.dp)
                        .size(16.dp),
                )
                Box(
                    modifier = Modifier.weight(1f),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    val placeholder = strings.get(
                        "reader:search.placeholder",
                        fallback = "Search surahs, ayahs, pages, or juz…",
                    )
                    if (query.isEmpty()) {
                        Text(
                            text = placeholder,
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Medium,
                            color = themeSpec.text.copy(alpha = if (isSearchEngaged) 0.60f else 0.35f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.fieldPlaceholder(),
                        )
                    }
                    // A query that comes from outside, such as a root or a recent search, puts the cursor behind it.
                    var field by remember { mutableStateOf(TextFieldValue(query, TextRange(query.length))) }
                    BasicTextField(
                        value = if (field.text == query) field else TextFieldValue(query, TextRange(query.length)),
                        onValueChange = {
                            field = it
                            query = it.text
                            if (it.text.isNotEmpty()) searchModeActive = true
                        },
                        singleLine = true,
                        textStyle = TextStyle(
                            fontFamily = Bayaan.type.family,
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Medium,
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
                            .textFieldLabel(placeholder, query)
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
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            }

            if (isSearchEngaged) {
                Text(
                    text = strings.get("common:actions.cancel", fallback = "Cancel"),
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                    color = themeSpec.text.copy(alpha = 0.80f),
                    modifier = Modifier
                        .clickable(role = Role.Button, onClick = ::exitSearch)
                        .padding(vertical = 4.dp)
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
                contentPadding = PaddingValues(top = 8.dp, bottom = 40.dp),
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
                                selectedLemmaId = activeLemmaId,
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
                        onClick = { openHit(hitTarget(hit)) },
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
            MushafSearchBrowseList(
                recentReads = recentReads,
                savedVerses = savedVerses,
                verseUnits = verseUnits,
                shownRewayah = shownRewayah,
                surahById = surahById,
                sortOrder = sortOrder,
                juzGroups = juzGroups,
                revSortedSurahs = revSortedSurahs,
                surahGlyphFont = surahGlyphFont,
                themeSpec = themeSpec,
                strings = strings,
                onResumeRead = onResumeRead,
                onClearRecentReads = onClearRecentReads,
                openSaved = ::openSaved,
                changeSort = ::changeSort,
                onJumpToSurah = onJumpToSurah,
                onJumpToJuz = onJumpToJuz,
            )
        }
    }
}
