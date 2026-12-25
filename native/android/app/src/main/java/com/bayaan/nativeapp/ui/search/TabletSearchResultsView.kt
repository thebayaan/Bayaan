package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.foundReciterColumns
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.currentUiScale
import com.bayaan.nativeapp.ui.theme.inWindowDp

private val TABLET_TWO_COLUMN_MIN_WIDTH = 900.dp
private val TABLET_PANE_MARGIN = 24.dp
private val TABLET_COLUMN_GAP = 28.dp
private val TABLET_TOP_CARD_MAX_WIDTH = 380.dp
private val TABLET_RECITER_TILE_WIDTH = 104.dp
private val TABLET_RECITER_GAP = 20.dp
private val TABLET_AYAH_COLUMN_MAX_WIDTH = 680.dp
private const val TABLET_ALL_SURAH_LIMIT = 4
private const val TABLET_ALL_AYAH_LIMIT = 4
private const val TABLET_ALL_RECITER_LIMIT = 12

internal enum class TabletSearchScope {
    ALL,
    RECITERS,
    SURAHS,
    AYAHS,
    ADHKAR,
}

private data class ScopeChipModel(
    val scope: TabletSearchScope,
    val label: String,
    val count: Int?,
)

/**
 * Exact Android Tablet (`>= 600dp`) port of `develop-ref/components/search/TabletSearchResults.tsx`
 * (`VISUAL_SPEC_M5_M6_M7.json:519-528`), bypassed on root outcomes per `SearchView.tsx:827-831`.
 */
@Composable
internal fun TabletSearchResultsView(
    payload: UniversalSearchPayload,
    hydratedSnippets: Map<SnippetKey, SearchHydratedVerseData>,
    surahById: Map<Int, SurahMeta>,
    visibleVerseCount: Int,
    showHafsNote: Boolean,
    surahGlyphFont: FontFamily,
    quranFont: FontFamily,
    textWeight: MushafTextWeight,
    bottomContentPadding: Dp,
    onScrollStart: () -> Unit,
    onSelectSurah: (SurahMeta) -> Unit,
    onSelectReciter: (SearchReciterItem) -> Unit,
    onSelectAdhkar: (SearchAdhkarItem) -> Unit,
    onSelectVerse: (SearchVerseHit) -> Unit,
    onSelectRoot: (SearchRootInfo) -> Unit,
    onShowMoreVerses: () -> Unit,
    onPlaySurah: ((SurahMeta) -> Unit)? = null,
    onSurahOptions: ((SurahMeta) -> Unit)? = null,
    awaitingAssets: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current

    val topHit = payload.catalogHits.firstOrNull()
    val surahHits = remember(payload.catalogHits) {
        payload.catalogHits.filterIsInstance<UniversalCatalogHitItem.Surah>()
    }
    val reciterHits = remember(payload.catalogHits) {
        payload.catalogHits.filterIsInstance<UniversalCatalogHitItem.Reciter>()
    }
    val textOutcome = payload.quranOutcome as? SearchQuranOutcome.Text
    val verseHits = textOutcome?.hits.orEmpty()
    val rootSuggestions = textOutcome?.rootSuggestions.orEmpty()
    val hasAyahs = verseHits.isNotEmpty() || rootSuggestions.isNotEmpty()
    val hasAdhkar = payload.adhkarMatches.isNotEmpty()

    var scopeChoice by rememberSaveable { mutableStateOf(TabletSearchScope.ALL) }
    val effectiveScope = when (scopeChoice) {
        TabletSearchScope.AYAHS -> if (hasAyahs) TabletSearchScope.AYAHS else TabletSearchScope.ALL
        TabletSearchScope.ADHKAR -> if (hasAdhkar) TabletSearchScope.ADHKAR else TabletSearchScope.ALL
        else -> scopeChoice
    }

    val scrollState = rememberScrollState()
    OnDragStart(scrollState.interactionSource, onScrollStart)
    // Another query or scope starts at the top; coming back to the same one keeps its offset.
    var scrolledKey by rememberSaveable { mutableStateOf<String?>(null) }
    val scrollKey = "${effectiveScope.name}|${payload.query}"
    LaunchedEffect(scrollKey) {
        if (scrolledKey != null && scrolledKey != scrollKey) {
            scrollState.scrollTo(0)
        }
        scrolledKey = scrollKey
    }

    val scopes = buildList {
        add(
            ScopeChipModel(
                scope = TabletSearchScope.ALL,
                label = strings.get("home:search.all", fallback = "All"),
                count = null,
            ),
        )
        add(
            ScopeChipModel(
                scope = TabletSearchScope.RECITERS,
                label = strings.get("common:terms.reciters", fallback = "Reciters"),
                count = reciterHits.size,
            ),
        )
        add(
            ScopeChipModel(
                scope = TabletSearchScope.SURAHS,
                label = strings.get("common:terms.surahs", fallback = "Surahs"),
                count = surahHits.size,
            ),
        )
        if (hasAyahs) {
            add(
                ScopeChipModel(
                    scope = TabletSearchScope.AYAHS,
                    label = strings.get("common:terms.ayahs", fallback = "Ayahs"),
                    count = textOutcome?.ayahCount?.takeIf { verseHits.isNotEmpty() },
                ),
            )
        }
        if (hasAdhkar) {
            add(
                ScopeChipModel(
                    scope = TabletSearchScope.ADHKAR,
                    label = strings.get("common:terms.adhkar", fallback = "Adhkar"),
                    count = payload.adhkarMatches.size,
                ),
            )
        }
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .testTag("tablet_search_results"),
    ) {
        val availableWidth = maxWidth
        // The size class is the window's (`useResponsive.ts:37-46`), not the pane's beside the sidebar.
        val twoColumn = LocalConfiguration.current.screenWidthDp >= TABLET_TWO_COLUMN_MIN_WIDTH.value
        val topSurahs = remember(surahHits, topHit) {
            surahHits.filter { it != topHit }.take(TABLET_ALL_SURAH_LIMIT)
        }
        val shelfReciters = remember(reciterHits, topHit) {
            reciterHits.filter { it != topHit }.take(TABLET_ALL_RECITER_LIMIT)
        }
        val topCardWidth = minOf((availableWidth - TABLET_PANE_MARGIN * 2) * 0.40f, TABLET_TOP_CARD_MAX_WIDTH)
        val sideBySide = twoColumn && topHit != null && topSurahs.isNotEmpty()

        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(scrollState)
                .padding(top = 8.dp, bottom = bottomContentPadding),
        ) {
            // Scope filter chips (`height = 34dp`, `radius = 17dp`)
            LazyRow(
                contentPadding = PaddingValues(horizontal = TABLET_PANE_MARGIN),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 8.dp)
                    .testTag("tablet_search_scope_bar"),
            ) {
                items(scopes, key = { it.scope.name }) { chip ->
                    val isSelected = chip.scope == effectiveScope
                    val bg = if (isSelected) colors.text else colors.text(0.06f)
                    val fg = if (isSelected) colors.background else colors.text
                    Row(
                        modifier = Modifier
                            .height(34.dp)
                            .clip(RoundedCornerShape(17.dp))
                            .background(bg)
                            .clickable(role = Role.Tab) { scopeChoice = chip.scope }
                            .padding(horizontal = 14.dp)
                            .semantics { selected = isSelected }
                            .testTag("tablet_search_scope_${chip.scope.name.lowercase()}"),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Text(
                            text = chip.label,
                            style = Bayaan.type.style(14f, FontWeight.SemiBold),
                            color = fg,
                            maxLines = 1,
                        )
                        if (chip.count != null) {
                            Text(
                                text = strings.formatNumber(chip.count),
                                style = Bayaan.type.style(14f, FontWeight.Medium),
                                color = fg.copy(alpha = if (isSelected) 0.85f else 0.60f),
                                maxLines = 1,
                            )
                        }
                    }
                }
            }

            when (effectiveScope) {
                TabletSearchScope.ALL -> {
                    if (topHit != null) {
                        if (sideBySide) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = TABLET_PANE_MARGIN)
                                    .padding(top = 20.dp),
                                horizontalArrangement = Arrangement.spacedBy(TABLET_COLUMN_GAP),
                                verticalAlignment = Alignment.Top,
                            ) {
                                Column(modifier = Modifier.width(topCardWidth)) {
                                    TabletSectionHeader(
                                        title = strings.get("home:search.topResult", fallback = "Top result"),
                                    )
                                    TabletTopResultCard(
                                        hit = topHit,
                                        tall = true,
                                        surahGlyphFont = surahGlyphFont,
                                        onSelectSurah = onSelectSurah,
                                        onSelectReciter = onSelectReciter,
                                        onPlaySurah = onPlaySurah,
                                        onSurahOptions = onSurahOptions,
                                    )
                                }
                                Column(modifier = Modifier.weight(1f)) {
                                    TabletSectionHeader(
                                        title = strings.get("common:terms.surahs", fallback = "Surahs"),
                                        onSeeAll = if (surahHits.size > topSurahs.size) {
                                            { scopeChoice = TabletSearchScope.SURAHS }
                                        } else {
                                            null
                                        },
                                    )
                                    for (surahHit in topSurahs) {
                                        TabletSurahRow(
                                            surah = surahHit.surah,
                                            surahGlyphFont = surahGlyphFont,
                                            onSelect = { onSelectSurah(surahHit.surah) },
                                            onPlay = onPlaySurah?.let { fn -> { fn(surahHit.surah) } },
                                            onOptions = onSurahOptions?.let { fn -> { fn(surahHit.surah) } },
                                        )
                                    }
                                }
                            }
                        } else {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = TABLET_PANE_MARGIN)
                                    .padding(top = 20.dp),
                            ) {
                                TabletSectionHeader(
                                    title = strings.get("home:search.topResult", fallback = "Top result"),
                                )
                                TabletTopResultCard(
                                    hit = topHit,
                                    tall = false,
                                    surahGlyphFont = surahGlyphFont,
                                    onSelectSurah = onSelectSurah,
                                    onSelectReciter = onSelectReciter,
                                    onPlaySurah = onPlaySurah,
                                    onSurahOptions = onSurahOptions,
                                )
                            }
                            if (topSurahs.isNotEmpty()) {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(horizontal = TABLET_PANE_MARGIN)
                                        .padding(top = 20.dp),
                                ) {
                                    TabletSectionHeader(
                                        title = strings.get("common:terms.surahs", fallback = "Surahs"),
                                        onSeeAll = if (surahHits.size > topSurahs.size) {
                                            { scopeChoice = TabletSearchScope.SURAHS }
                                        } else {
                                            null
                                        },
                                    )
                                    for (surahHit in topSurahs) {
                                        TabletSurahRow(
                                            surah = surahHit.surah,
                                            surahGlyphFont = surahGlyphFont,
                                            onSelect = { onSelectSurah(surahHit.surah) },
                                            onPlay = onPlaySurah?.let { fn -> { fn(surahHit.surah) } },
                                            onOptions = onSurahOptions?.let { fn -> { fn(surahHit.surah) } },
                                        )
                                    }
                                }
                            }
                        }
                    }

                    // Ayahs preview section (up to 4 verses + See All)
                    if (hasAyahs) {
                        val previewHits = verseHits.take(TABLET_ALL_AYAH_LIMIT)
                        val hasMoreAyahs = verseHits.size > previewHits.size
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = TABLET_PANE_MARGIN)
                                .padding(top = 20.dp),
                        ) {
                            TabletSectionHeader(
                                title = strings.get("common:terms.ayahs", fallback = "Ayahs"),
                                onSeeAll = if (hasMoreAyahs) {
                                    { scopeChoice = TabletSearchScope.AYAHS }
                                } else {
                                    null
                                },
                            )
                            if (verseHits.isNotEmpty()) {
                                if (textOutcome?.kind == SearchQuranMatchKind.ALL_WORDS) {
                                    Text(
                                        text = strings.get(
                                            "reader:quranSearch.allWordsNote",
                                            fallback = "No ayah has these words in this order. These ayahs have all of them:",
                                        ),
                                        style = Bayaan.type.style(14f, FontWeight.Medium),
                                        color = colors.text,
                                        modifier = Modifier.padding(bottom = 8.dp),
                                    )
                                } else if (showHafsNote) {
                                    Text(
                                        text = strings.get(
                                            "reader:quranSearch.hafsNote",
                                            fallback = "Searched in the Hafs text",
                                        ),
                                        style = Bayaan.type.style(14f, FontWeight.Medium),
                                        color = colors.text,
                                        modifier = Modifier.padding(bottom = 8.dp),
                                    )
                                }
                            }
                            for (root in rootSuggestions) {
                                QuranRootSuggestionRow(
                                    root = root,
                                    onClick = { onSelectRoot(root) },
                                    horizontalPadding = 0.dp,
                                )
                            }
                            for (hit in previewHits) {
                                VerseHitRow(
                                    hit = hit,
                                    hydrated = hydratedSnippets[hit.snippetKey()],
                                    surah = surahById[hit.verseKey.surah],
                                    quranFont = quranFont,
                                    onClick = { onSelectVerse(hit) },
                                    horizontalPadding = 12.dp,
                                    modifier = Modifier.clip(RoundedCornerShape(12.dp)),
                                    textWeight = textWeight,
                                )
                            }
                        }
                    }

                    if (payload.quranFailed) {
                        QuranSearchFailureRow(
                            awaitingAssets = awaitingAssets,
                            modifier = Modifier.padding(horizontal = TABLET_PANE_MARGIN - 16.dp),
                        )
                    }

                    // Reciters horizontal shelf (up to 12 tiles + See All)
                    if (shelfReciters.isNotEmpty()) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(top = 20.dp),
                        ) {
                            Box(modifier = Modifier.padding(horizontal = TABLET_PANE_MARGIN)) {
                                TabletSectionHeader(
                                    title = strings.get("common:terms.reciters", fallback = "Reciters"),
                                    onSeeAll = if (reciterHits.size > shelfReciters.size) {
                                        { scopeChoice = TabletSearchScope.RECITERS }
                                    } else {
                                        null
                                    },
                                )
                            }
                            LazyRow(
                                contentPadding = PaddingValues(horizontal = TABLET_PANE_MARGIN),
                                horizontalArrangement = Arrangement.spacedBy(TABLET_RECITER_GAP),
                            ) {
                                items(shelfReciters, key = { it.reciter.id }) { item ->
                                    TabletReciterTile(
                                        reciter = item.reciter,
                                        tileWidth = TABLET_RECITER_TILE_WIDTH,
                                        onClick = { onSelectReciter(item.reciter) },
                                    )
                                }
                            }
                        }
                    }

                    // Adhkar section (when present)
                    if (hasAdhkar) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = TABLET_PANE_MARGIN)
                                .padding(top = 20.dp),
                        ) {
                            TabletSectionHeader(
                                title = strings.get("common:terms.adhkar", fallback = "Adhkar"),
                            )
                            for (adhkar in payload.adhkarMatches) {
                                AdhkarSearchRow(
                                    adhkar = adhkar,
                                    onClick = { onSelectAdhkar(adhkar) },
                                )
                            }
                        }
                    }
                }

                TabletSearchScope.SURAHS -> {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = TABLET_PANE_MARGIN)
                            .padding(top = 16.dp),
                    ) {
                        if (twoColumn) {
                            val pairs = remember(surahHits) { surahHits.chunked(2) }
                            for (pair in pairs) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.spacedBy(TABLET_COLUMN_GAP),
                                ) {
                                    for (item in pair) {
                                        Box(modifier = Modifier.weight(1f)) {
                                            TabletSurahRow(
                                                surah = item.surah,
                                                surahGlyphFont = surahGlyphFont,
                                                onSelect = { onSelectSurah(item.surah) },
                                                onPlay = onPlaySurah?.let { fn -> { fn(item.surah) } },
                                                onOptions = onSurahOptions?.let { fn -> { fn(item.surah) } },
                                            )
                                        }
                                    }
                                    if (pair.size == 1) {
                                        Spacer(Modifier.weight(1f))
                                    }
                                }
                            }
                        } else {
                            for (item in surahHits) {
                                TabletSurahRow(
                                    surah = item.surah,
                                    surahGlyphFont = surahGlyphFont,
                                    onSelect = { onSelectSurah(item.surah) },
                                    onPlay = onPlaySurah?.let { fn -> { fn(item.surah) } },
                                    onOptions = onSurahOptions?.let { fn -> { fn(item.surah) } },
                                )
                            }
                        }
                    }
                }

                TabletSearchScope.RECITERS -> {
                    val gridWidth = (availableWidth - TABLET_PANE_MARGIN * 2).coerceAtLeast(240.dp)
                    val cols = foundReciterColumns(gridWidth.inWindowDp.value, currentUiScale)
                    val tileWidth = (gridWidth - TABLET_RECITER_GAP * (cols - 1)) / cols
                    val rows = remember(reciterHits, cols) { reciterHits.chunked(cols) }

                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = TABLET_PANE_MARGIN)
                            .padding(top = 16.dp),
                        verticalArrangement = Arrangement.spacedBy(TABLET_RECITER_GAP),
                    ) {
                        for (rowItems in rows) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(TABLET_RECITER_GAP),
                            ) {
                                for (item in rowItems) {
                                    TabletReciterTile(
                                        reciter = item.reciter,
                                        tileWidth = tileWidth,
                                        onClick = { onSelectReciter(item.reciter) },
                                    )
                                }
                                repeat(cols - rowItems.size) {
                                    Spacer(Modifier.width(tileWidth))
                                }
                            }
                        }
                    }
                }

                TabletSearchScope.AYAHS -> {
                    val displayed = verseHits.take(visibleVerseCount)
                    val remaining = (verseHits.size - displayed.size).coerceAtLeast(0)
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = TABLET_PANE_MARGIN)
                            .padding(top = 12.dp),
                        contentAlignment = Alignment.TopCenter,
                    ) {
                        Column(
                            modifier = Modifier
                                .widthIn(max = TABLET_AYAH_COLUMN_MAX_WIDTH)
                                .fillMaxWidth(),
                        ) {
                            if (textOutcome != null && verseHits.isNotEmpty()) {
                                QuranSectionHeaderRow(
                                    ayahCount = textOutcome.ayahCount,
                                    occurrenceCount = textOutcome.occurrenceCount,
                                    matchKind = textOutcome.kind,
                                    showHafsNote = showHafsNote,
                                    horizontalPadding = 0.dp,
                                )
                            }
                            for (root in rootSuggestions) {
                                QuranRootSuggestionRow(
                                    root = root,
                                    onClick = { onSelectRoot(root) },
                                    horizontalPadding = 0.dp,
                                )
                            }
                            for (hit in displayed) {
                                VerseHitRow(
                                    hit = hit,
                                    hydrated = hydratedSnippets[hit.snippetKey()],
                                    surah = surahById[hit.verseKey.surah],
                                    quranFont = quranFont,
                                    onClick = { onSelectVerse(hit) },
                                    horizontalPadding = 12.dp,
                                    modifier = Modifier.clip(RoundedCornerShape(12.dp)),
                                    textWeight = textWeight,
                                )
                            }
                            if (remaining > 0) {
                                QuranShowMoreRow(
                                    remainingCount = remaining,
                                    onClick = onShowMoreVerses,
                                    horizontalPadding = 0.dp,
                                )
                            }
                        }
                    }
                }

                TabletSearchScope.ADHKAR -> {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = TABLET_PANE_MARGIN)
                            .padding(top = 12.dp),
                        contentAlignment = Alignment.TopCenter,
                    ) {
                        Column(
                            modifier = Modifier
                                .widthIn(max = TABLET_AYAH_COLUMN_MAX_WIDTH)
                                .fillMaxWidth(),
                        ) {
                            for (adhkar in payload.adhkarMatches) {
                                AdhkarSearchRow(
                                    adhkar = adhkar,
                                    onClick = { onSelectAdhkar(adhkar) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
