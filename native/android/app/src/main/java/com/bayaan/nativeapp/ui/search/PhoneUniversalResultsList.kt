package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight

@Composable
internal fun PhoneUniversalResultsList(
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
    textWeight: MushafTextWeight,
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
                            textWeight = textWeight,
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
                                textWeight = textWeight,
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
