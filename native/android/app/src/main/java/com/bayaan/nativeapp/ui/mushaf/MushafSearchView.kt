package com.bayaan.nativeapp.ui.mushaf

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SearchJumpTarget
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private enum class QuickJumpSort { ASC, DESC, REV }

private const val MUSHAF_SEARCH_HISTORY_SCOPE = "mushaf"

/**
 * Exact `origin/develop` Mushaf Search & Quick Jump Overlay (`MushafSearchView.tsx`,
 * `BookmarkChips.tsx`, `SurahItem.tsx`):
 * - Two-step Back handling (`MAJOR-7`): first Back exits active search / clears focus & query;
 *   second Back dismisses the overlay.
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
    onRecordSearchHistory: ((String) -> Unit)? = null,
) {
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
                MushafSearchContent(
                    currentPage = currentPage,
                    script = script,
                    bookmarks = bookmarks,
                    repository = repository,
                    themeSpec = themeSpec,
                    isTabletCard = true,
                    autoFocusSearch = autoFocusSearch,
                    onJumpToPage = onJumpToPage,
                    onJumpToSurah = onJumpToSurah,
                    onJumpToVerse = onJumpToVerse,
                    onJumpToJuz = onJumpToJuz,
                    onDismiss = onDismiss,
                    onRecordSearchHistory = onRecordSearchHistory,
                )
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
            MushafSearchContent(
                currentPage = currentPage,
                script = script,
                bookmarks = bookmarks,
                repository = repository,
                themeSpec = themeSpec,
                isTabletCard = false,
                autoFocusSearch = autoFocusSearch,
                onJumpToPage = onJumpToPage,
                onJumpToSurah = onJumpToSurah,
                onJumpToVerse = onJumpToVerse,
                onJumpToJuz = onJumpToJuz,
                onDismiss = onDismiss,
                onRecordSearchHistory = onRecordSearchHistory,
            )
        }
    }
}

@Composable
private fun MushafSearchContent(
    currentPage: Int,
    script: MushafScript,
    bookmarks: List<Bookmark>,
    repository: BayaanRepository,
    themeSpec: ReadingThemeSpec,
    isTabletCard: Boolean,
    autoFocusSearch: Boolean,
    onJumpToPage: (Int) -> Unit,
    onJumpToSurah: (Int) -> Unit,
    onJumpToVerse: (VerseKey) -> Unit,
    onJumpToJuz: (Int) -> Unit,
    onDismiss: () -> Unit,
    onRecordSearchHistory: ((String) -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val scope = rememberCoroutineScope()
    val focusManager = LocalFocusManager.current
    val focusRequester = remember { FocusRequester() }
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()

    var query by rememberSaveable { mutableStateOf("") }
    var searchModeActive by rememberSaveable { mutableStateOf(autoFocusSearch) }
    var sortOrder by rememberSaveable { mutableStateOf(QuickJumpSort.ASC) }
    var surahs by remember { mutableStateOf<List<SurahMeta>>(emptyList()) }
    var juzStartPages by remember { mutableStateOf<List<Pair<Int, Int>>>(emptyList()) }
    var searchHistory by remember { mutableStateOf<List<String>>(emptyList()) }
    var smartJump by remember { mutableStateOf<SearchJumpTarget?>(null) }
    var ftsHits by remember { mutableStateOf<List<SearchHit>>(emptyList()) }
    var isSearching by remember { mutableStateOf(false) }

    val isSearchEngaged = searchModeActive || query.isNotBlank()

    // Two-step BackHandler (ANDROID_SPEC.md:129 & MAJOR-7):
    // 1st Back exits active search mode & clears query/focus; 2nd Back dismisses overlay.
    BackHandler(enabled = true) {
        if (isSearchEngaged) {
            query = ""
            searchModeActive = false
            focusManager.clearFocus()
        } else {
            onDismiss()
        }
    }

    LaunchedEffect(autoFocusSearch) {
        if (autoFocusSearch) {
            runCatching { focusRequester.requestFocus() }
        }
    }

    // Hydrate 114 surahs, Rust Juz start pages (1..30), and recent search history
    LaunchedEffect(repository, script) {
        surahs = try {
            repository.getSurahs()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            emptyList()
        }
        juzStartPages = try {
            (1..30).map { juz -> juz to repository.getPageForJuz(juz, script) }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            emptyList()
        }
        searchHistory = try {
            repository.getSearchHistory(MUSHAF_SEARCH_HISTORY_SCOPE).take(10)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            emptyList()
        }
    }

    // Instant Rust smart-jump + 250ms debounced FTS search
    LaunchedEffect(query, script) {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) {
            smartJump = null
            ftsHits = emptyList()
            isSearching = false
            return@LaunchedEffect
        }
        smartJump = try {
            repository.parseSearchJump(trimmed, script)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            null
        }
        isSearching = true
        try {
            delay(250L)
            ftsHits = repository.searchQuranCancellable(trimmed, limit = 30)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            ftsHits = emptyList()
        } finally {
            isSearching = false
        }
    }

    val surahById = remember(surahs) { surahs.associateBy { it.id } }

    fun persistSearchThenExecute(rawQuery: String, executeJump: () -> Unit) {
        val trimmed = rawQuery.trim()
        if (trimmed.isEmpty()) {
            executeJump()
            return
        }
        if (onRecordSearchHistory != null) {
            onRecordSearchHistory(trimmed)
            executeJump()
        } else {
            // When used standalone without a ViewModel scope, persist via NonCancellable BEFORE
            // invoking executeJump so synchronous overlay dismissal never cancels the IO write.
            scope.launch {
                val updated = runCatching {
                    withContext(NonCancellable) {
                        repository.pushSearchHistory(
                            scope = MUSHAF_SEARCH_HISTORY_SCOPE,
                            query = trimmed,
                        )
                    }
                }.getOrNull()
                if (updated != null) {
                    searchHistory = updated.take(10)
                }
                executeJump()
            }
        }
    }

    fun recordAndExecuteJump(target: SearchJumpTarget) {
        persistSearchThenExecute(query) {
            when (target) {
                is SearchJumpTarget.Page -> onJumpToPage(target.pageNumber)
                is SearchJumpTarget.Verse -> onJumpToVerse(target.verseKey)
                is SearchJumpTarget.Surah -> onJumpToSurah(target.surah.id)
                is SearchJumpTarget.Juz -> onJumpToJuz(target.juzNumber)
            }
        }
    }

    val juzGroups: List<Pair<Int, List<SurahMeta>>> = remember(surahs, juzStartPages, sortOrder) {
        if (surahs.isEmpty() || sortOrder == QuickJumpSort.REV) {
            emptyList()
        } else {
            val ordered = when (sortOrder) {
                QuickJumpSort.ASC -> surahs.sortedBy { it.id }
                QuickJumpSort.DESC -> surahs.sortedByDescending { it.id }
                QuickJumpSort.REV -> surahs.sortedBy { it.revelationOrder }
            }
            if (juzStartPages.isEmpty()) {
                listOf(1 to ordered)
            } else {
                val grouped = LinkedHashMap<Int, MutableList<SurahMeta>>()
                for (surah in ordered) {
                    val juzNum = juzStartPages
                        .lastOrNull { (_, startPage) -> surah.startPage >= startPage }
                        ?.first
                        ?: 1
                    grouped.getOrPut(juzNum) { mutableListOf() }.add(surah)
                }
                grouped.entries.map { it.key to it.value }
            }
        }
    }

    val revSortedSurahs = remember(surahs, sortOrder) {
        if (sortOrder == QuickJumpSort.REV) surahs.sortedBy { it.revelationOrder } else emptyList()
    }

    val filteredSurahs = remember(surahs, query) {
        val q = query.trim().lowercase()
        if (q.isEmpty()) {
            emptyList()
        } else {
            surahs.filter { s ->
                s.name.lowercase().contains(q) ||
                    s.translatedNameEnglish.lowercase().contains(q) ||
                    s.nameArabic.contains(query.trim()) ||
                    s.id.toString() == q
            }.take(8)
        }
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
                onClick = {
                    if (isSearchEngaged) {
                        query = ""
                        searchModeActive = false
                        focusManager.clearFocus()
                    } else {
                        onDismiss()
                    }
                },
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
                    modifier = Modifier.size(22.dp),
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
                                smartJump?.let(::recordAndExecuteJump)
                                    ?: ftsHits.firstOrNull()?.let { hit ->
                                        persistSearchThenExecute(query) {
                                            onJumpToVerse(hit.verseKey)
                                        }
                                    }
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
                        .clickable {
                            query = ""
                            searchModeActive = false
                            focusManager.clearFocus()
                        }
                        .padding(horizontal = 8.dp, vertical = 8.dp),
                )
            }
        }

        // 2. Active Search View vs Browse View
        if (isSearchEngaged) {
            ActiveSearchResultsList(
                query = query,
                smartJump = smartJump,
                filteredSurahs = filteredSurahs,
                ftsHits = ftsHits,
                isSearching = isSearching,
                searchHistory = searchHistory,
                surahById = surahById,
                surahGlyphFont = surahGlyphFont,
                themeSpec = themeSpec,
                onSelectJump = ::recordAndExecuteJump,
                onSelectSurah = { surah ->
                    persistSearchThenExecute(query) {
                        onJumpToSurah(surah.id)
                    }
                },
                onSelectVerse = { vk ->
                    persistSearchThenExecute(query) {
                        onJumpToVerse(vk)
                    }
                },
                onSelectHistory = { term -> query = term },
                onClearHistory = {
                    scope.launch {
                        runCatching { repository.clearSearchHistory(MUSHAF_SEARCH_HISTORY_SCOPE) }
                        searchHistory = emptyList()
                    }
                },
            )
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f),
                contentPadding = PaddingValues(bottom = 44.dp),
            ) {
                // Bookmarks Section (neutral 10dp text@5% chips with outline bookmark icon)
                if (bookmarks.isNotEmpty()) {
                    item(key = "bookmarks_section") {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(top = 4.dp, bottom = 12.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Text(
                                text = strings.get("common:terms.bookmarks", fallback = "Bookmarks").uppercase(),
                                fontSize = 10.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                letterSpacing = 0.8.sp,
                                color = themeSpec.textSecondary.copy(alpha = 0.72f),
                                modifier = Modifier.padding(horizontal = 16.dp),
                            )
                            LazyRow(
                                contentPadding = PaddingValues(horizontal = 16.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                items(bookmarks, key = { it.id }) { bm ->
                                    val surahName = surahById[bm.verseKey.surah]?.let { s ->
                                        if (strings.isRtl) s.nameArabic else s.name
                                    }.orEmpty()
                                    val label = if (surahName.isNotBlank()) {
                                        "$surahName ${bm.verseKey.asKeyString()}"
                                    } else {
                                        bm.verseKey.asKeyString()
                                    }
                                    Row(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(10.dp))
                                            .background(themeSpec.text.copy(alpha = 0.05f))
                                            .border(
                                                1.dp,
                                                themeSpec.text.copy(alpha = 0.08f),
                                                RoundedCornerShape(10.dp),
                                            )
                                            .clickable { onJumpToVerse(bm.verseKey) }
                                            .padding(horizontal = 14.dp, vertical = 10.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                    ) {
                                        Icon(
                                            imageVector = BayaanMushafIcons.BookmarkOutline,
                                            contentDescription = null,
                                            tint = themeSpec.textSecondary,
                                            modifier = Modifier.size(12.dp),
                                        )
                                        Text(
                                            text = label,
                                            fontSize = 12.5.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = themeSpec.text,
                                            maxLines = 1,
                                        )
                                    }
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
                            onClick = { sortOrder = QuickJumpSort.ASC },
                        )
                        SortPillButton(
                            label = strings.get("reader:search.sortDesc", fallback = "Desc"),
                            icon = BayaanMushafIcons.ArrowDown,
                            active = sortOrder == QuickJumpSort.DESC,
                            themeSpec = themeSpec,
                            onClick = { sortOrder = QuickJumpSort.DESC },
                        )
                        SortPillButton(
                            label = strings.get("reader:search.sortRevelation", fallback = "Rev"),
                            icon = BayaanMushafIcons.Calendar,
                            active = sortOrder == QuickJumpSort.REV,
                            themeSpec = themeSpec,
                            onClick = { sortOrder = QuickJumpSort.REV },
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
                        item(key = "juz_hdr_$juzNumber") {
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
    val label = if (juzNumber == 30 && !strings.isRtl) {
        "JUZ 'AMMA"
    } else {
        strings.juzLabel(juzNumber).uppercase()
    }
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(themeSpec.background)
            .clickable(onClick = onClick)
            .padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 6.dp),
    ) {
        Text(
            text = label,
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
    val glyph = surahNamesGlyphFor(surah.id)
    val isMakki = surah.revelationPlace == RevelationPlace.MAKKAH
    val placeLabel = if (isMakki) {
        strings.get("home:surahItem.makkah", fallback = "Makkah")
    } else {
        strings.get("home:surahItem.madinah", fallback = "Madinah")
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(start = 12.dp, end = 16.dp, top = 8.dp, bottom = 8.dp),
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

@Composable
private fun ActiveSearchResultsList(
    query: String,
    smartJump: SearchJumpTarget?,
    filteredSurahs: List<SurahMeta>,
    ftsHits: List<SearchHit>,
    isSearching: Boolean,
    searchHistory: List<String>,
    surahById: Map<Int, SurahMeta>,
    surahGlyphFont: androidx.compose.ui.text.font.FontFamily,
    themeSpec: ReadingThemeSpec,
    onSelectJump: (SearchJumpTarget) -> Unit,
    onSelectSurah: (SurahMeta) -> Unit,
    onSelectVerse: (VerseKey) -> Unit,
    onSelectHistory: (String) -> Unit,
    onClearHistory: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 44.dp),
    ) {
        if (query.isBlank()) {
            if (searchHistory.isNotEmpty()) {
                item(key = "recent_hdr") {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 10.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = strings.get("reader:search.recentSearches", fallback = "Recent searches").uppercase(),
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            letterSpacing = 0.8.sp,
                            color = themeSpec.textSecondary.copy(alpha = 0.72f),
                        )
                        Text(
                            text = strings.get("common:actions.clear", fallback = "Clear"),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = themeSpec.textSecondary,
                            modifier = Modifier.clickable(onClick = onClearHistory),
                        )
                    }
                }
                items(searchHistory, key = { "hist_$it" }) { term ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onSelectHistory(term) }
                            .padding(horizontal = 16.dp, vertical = 11.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Icon(
                            imageVector = BayaanMushafIcons.Search,
                            contentDescription = null,
                            tint = themeSpec.textSecondary,
                            modifier = Modifier.size(15.dp),
                        )
                        Text(
                            text = term,
                            fontSize = 14.sp,
                            color = themeSpec.text,
                            modifier = Modifier.weight(1f),
                        )
                    }
                    HorizontalDivider(
                        color = themeSpec.hairlineDivider,
                        modifier = Modifier.padding(horizontal = 16.dp),
                    )
                }
            } else {
                item(key = "search_hint") {
                    Text(
                        text = strings.get(
                            "reader:search.emptySubtitle",
                            fallback = "Find words of the Quran, surahs, pages, or juz",
                        ),
                        fontSize = 13.sp,
                        color = themeSpec.textSecondary,
                        textAlign = TextAlign.Center,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 32.dp, vertical = 32.dp),
                    )
                }
            }
            return@LazyColumn
        }

        // Instant Rust Smart Jump banner
        if (smartJump != null) {
            item(key = "smart_jump") {
                val jumpLabel = when (smartJump) {
                    is SearchJumpTarget.Page -> strings.pageLabel(smartJump.pageNumber)
                    is SearchJumpTarget.Verse -> {
                        val sName = surahById[smartJump.verseKey.surah]?.name.orEmpty()
                        "$sName ${smartJump.verseKey.asKeyString()} · ${strings.pageLabel(smartJump.pageNumber)}"
                    }
                    is SearchJumpTarget.Surah -> "${smartJump.surah.id}. ${smartJump.surah.name}"
                    is SearchJumpTarget.Juz -> "${strings.juzLabel(smartJump.juzNumber)} · ${strings.pageLabel(smartJump.startPage)}"
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 6.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(themeSpec.text.copy(alpha = 0.06f))
                        .border(1.dp, themeSpec.text.copy(alpha = 0.10f), RoundedCornerShape(12.dp))
                        .clickable { onSelectJump(smartJump) }
                        .padding(horizontal = 14.dp, vertical = 12.dp)
                        .testTag("mushaf_search_smart_jump"),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = strings.get("common:keyboard.menus.go", fallback = "Go").uppercase(),
                            fontSize = 10.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = themeSpec.sectionLabelColor,
                        )
                        Text(
                            text = jumpLabel,
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = themeSpec.text,
                        )
                    }
                    Icon(
                        imageVector = BayaanMushafIcons.ChevronRight,
                        contentDescription = null,
                        tint = themeSpec.textSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        }

        // Matching Surahs
        if (filteredSurahs.isNotEmpty()) {
            items(filteredSurahs, key = { "match_s_${it.id}" }) { surah ->
                SurahCalligraphyRow(
                    surah = surah,
                    surahGlyphFont = surahGlyphFont,
                    themeSpec = themeSpec,
                    onClick = { onSelectSurah(surah) },
                )
            }
        }

        // Loading indicator
        if (isSearching) {
            item(key = "searching_spinner") {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 20.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(22.dp),
                        strokeWidth = 2.dp,
                        color = themeSpec.textSecondary,
                    )
                }
            }
        }

        // Full-text Quran verse hits
        items(ftsHits, key = { "hit_${it.verseKey.asKeyString()}_${it.verseIndex}" }) { hit ->
            val sName = surahById[hit.verseKey.surah]?.name.orEmpty()
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { onSelectVerse(hit.verseKey) }
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = "$sName ${hit.verseKey.asKeyString()}".trim(),
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = themeSpec.text,
                    )
                    Text(
                        text = hit.verseKey.asKeyString(),
                        fontSize = 11.5.sp,
                        color = themeSpec.textSecondary,
                    )
                }
                val snippetText = hit.snippet.orEmpty()
                if (snippetText.isNotBlank()) {
                    Text(
                        text = snippetText,
                        fontSize = 14.sp,
                        color = themeSpec.text.copy(alpha = 0.85f),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            HorizontalDivider(
                color = themeSpec.hairlineDivider,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
    }
}

/** Exact `surah_names.ttf` PUA codepoint mapping ported 1:1 from `develop-ref/utils/surahGlyphMap.ts`. */
private fun surahNamesGlyphFor(surahId: Int): String? = SURAH_GLYPH_MAP[surahId]

private val SURAH_GLYPH_MAP: Map<Int, String> = mapOf(
    1 to "\uE904", 2 to "\uE905", 3 to "\uE906", 4 to "\uE907", 5 to "\uE908",
    6 to "\uE90B", 7 to "\uE90C", 8 to "\uE90D", 9 to "\uE90E", 10 to "\uE90F",
    11 to "\uE910", 12 to "\uE911", 13 to "\uE912", 14 to "\uE913", 15 to "\uE914",
    16 to "\uE915", 17 to "\uE916", 18 to "\uE917", 19 to "\uE918", 20 to "\uE919",
    21 to "\uE91A", 22 to "\uE91B", 23 to "\uE91C", 24 to "\uE91D", 25 to "\uE91E",
    26 to "\uE91F", 27 to "\uE920", 28 to "\uE921", 29 to "\uE922", 30 to "\uE923",
    31 to "\uE924", 32 to "\uE925", 33 to "\uE926", 34 to "\uE92E", 35 to "\uE92F",
    36 to "\uE930", 37 to "\uE931", 38 to "\uE909", 39 to "\uE90A", 40 to "\uE927",
    41 to "\uE928", 42 to "\uE929", 43 to "\uE92A", 44 to "\uE92B", 45 to "\uE92C",
    46 to "\uE92D", 47 to "\uE932", 48 to "\uE902", 49 to "\uE933", 50 to "\uE934",
    51 to "\uE935", 52 to "\uE936", 53 to "\uE937", 54 to "\uE938", 55 to "\uE939",
    56 to "\uE93A", 57 to "\uE93B", 58 to "\uE93C", 59 to "\uE900", 60 to "\uE901",
    61 to "\uE941", 62 to "\uE942", 63 to "\uE943", 64 to "\uE944", 65 to "\uE945",
    66 to "\uE946", 67 to "\uE947", 68 to "\uE948", 69 to "\uE949", 70 to "\uE94A",
    71 to "\uE94B", 72 to "\uE94C", 73 to "\uE94D", 74 to "\uE94E", 75 to "\uE94F",
    76 to "\uE950", 77 to "\uE951", 78 to "\uE952", 79 to "\uE93D", 80 to "\uE93E",
    81 to "\uE93F", 82 to "\uE940", 83 to "\uE953", 84 to "\uE954", 85 to "\uE955",
    86 to "\uE956", 87 to "\uE957", 88 to "\uE958", 89 to "\uE959", 90 to "\uE95A",
    91 to "\uE95B", 92 to "\uE95C", 93 to "\uE95D", 94 to "\uE95E", 95 to "\uE95F",
    96 to "\uE960", 97 to "\uE961", 98 to "\uE962", 99 to "\uE963", 100 to "\uE964",
    101 to "\uE965", 102 to "\uE966", 103 to "\uE967", 104 to "\uE968", 105 to "\uE969",
    106 to "\uE96A", 107 to "\uE96B", 108 to "\uE96C", 109 to "\uE96D", 110 to "\uE96E",
    111 to "\uE96F", 112 to "\uE970", 113 to "\uE971", 114 to "\uE972",
)
