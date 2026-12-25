package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.hifz.RecitationAvailability
import com.bayaan.nativeapp.ui.hifz.ReciteToSearchRow
import com.bayaan.nativeapp.ui.theme.Bayaan

@Composable
internal fun SearchIdleContent(
    isTablet: Boolean,
    recentItems: List<SearchRecentItem>,
    recentsLoaded: Boolean,
    surahsById: Map<Int, SurahMeta>,
    recitersById: Map<String, SearchReciterItem>,
    surahGlyphFont: androidx.compose.ui.text.font.FontFamily,
    recitationAvailable: Boolean,
    bottomContentPadding: Dp,
    rewayah: RewayahId,
    verseUnitAyahs: Map<String, Int>,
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
                                rewayah = rewayah,
                                unitAyah = verseUnitAyahs[recent.targetId],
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
