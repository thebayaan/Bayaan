package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.search.localizedSurahName
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

internal enum class QuickJumpSort(val wireValue: String) {
    ASC("asc"),
    DESC("desc"),
    REV("revelation"),
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun ColumnScope.MushafSearchBrowseList(
    recentReads: List<MushafRecentRead>,
    savedVerses: List<MushafSavedVerse>,
    verseUnits: SnapshotStateMap<Pair<RewayahId, Int>, List<FfiVerseUnit>>,
    shownRewayah: RewayahId,
    surahById: Map<Int, SurahMeta>,
    sortOrder: QuickJumpSort,
    juzGroups: List<Pair<Int, List<SurahMeta>>>,
    revSortedSurahs: List<SurahMeta>,
    surahGlyphFont: FontFamily,
    themeSpec: ReadingThemeSpec,
    strings: BayaanStrings,
    onResumeRead: (Int) -> Unit,
    onClearRecentReads: () -> Unit,
    openSaved: (MushafSavedVerse) -> Unit,
    changeSort: (QuickJumpSort) -> Unit,
    onJumpToSurah: (Int) -> Unit,
    onJumpToJuz: (Int) -> Unit,
) {
    LazyColumn(
        modifier = Modifier
            .fillMaxWidth()
            .weight(1f)
            .testTag("mushaf_search_browse"),
        contentPadding = PaddingValues(bottom = 40.dp),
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
                            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(
                                    text = surahById[read.surahId]
                                        ?.let { localizedSurahName(it, strings.isRtl) }
                                        .orEmpty(),
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = themeSpec.text,
                                    maxLines = 1,
                                )
                                Text(
                                    text = strings.pageLabel(read.page),
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = themeSpec.textSecondary.copy(alpha = 0.50f),
                                    maxLines = 1,
                                )
                            }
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
                    .padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 4.dp),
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
