package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.search.SearchEmptyStateView
import com.bayaan.nativeapp.ui.search.SearchVerseHit
import com.bayaan.nativeapp.ui.search.SearchVerseSnippet
import com.bayaan.nativeapp.ui.search.localizedSurahName
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

internal fun commandKey(command: MushafSearchCommand): String = when (command) {
    is MushafSearchCommand.OpenSurah -> "cmd_surah_${command.surah.id}"
    is MushafSearchCommand.OpenJuz -> "cmd_juz_${command.juz}"
    is MushafSearchCommand.OpenPage -> "cmd_page_${command.page}"
    is MushafSearchCommand.OpenVerse -> "cmd_verse"
}

/** A command's title and the line under it, in the app's language and digits. */
internal fun commandLabel(
    command: MushafSearchCommand,
    surahById: Map<Int, SurahMeta>,
    surahs: List<SurahMeta>,
    strings: BayaanStrings,
): Pair<String, String> {
    fun surahOf(page: Int) = surahOfPage(page, surahs)?.let { localizedSurahName(it, strings.isRtl) }.orEmpty()
    return when (command) {
        is MushafSearchCommand.OpenSurah -> localizedSurahName(command.surah, strings.isRtl) to ""
        is MushafSearchCommand.OpenPage -> strings.pageLabel(command.page) to surahOf(command.page)
        is MushafSearchCommand.OpenJuz -> {
            val title = when (command.juz) {
                30 -> strings.get("reader:search.juzAmma", fallback = "Juz 'Amma")
                29 -> strings.get("reader:search.juzTabarak", fallback = "Juz Tabarak")
                else -> strings.juzLabel(command.juz)
            }
            title to strings.format(
                key = "reader:search.pageWithSurah",
                params = mapOf("page" to strings.formatNumber(command.page), "surah" to surahOf(command.page)),
                fallback = "Page ${command.page} · ${surahOf(command.page)}",
            )
        }
        is MushafSearchCommand.OpenVerse -> {
            val target = command.target
            val ayah = target.unit?.ayah?.toInt() ?: target.verseKey.ayah
            verseTargetLabel(target, surahById[target.verseKey.surah], strings) to strings.format(
                key = "reader:search.verse",
                params = mapOf("number" to strings.formatNumber(ayah)),
                fallback = "Verse $ayah",
            )
        }
    }
}

/** RN `SearchResultRow`. */
@Composable
internal fun SearchCommandRow(
    primary: String,
    secondary: String,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 48.dp)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 10.dp)
            .testTag("mushaf_search_smart_jump"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(
            imageVector = BayaanMushafIcons.Search,
            contentDescription = null,
            tint = themeSpec.textSecondary.copy(alpha = 0.55f),
            modifier = Modifier.size(16.dp),
        )
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = primary,
                style = Bayaan.type.style(14.5f, FontWeight.SemiBold),
                color = themeSpec.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (secondary.isNotBlank()) {
                Text(
                    text = secondary,
                    style = Bayaan.type.style(12f, FontWeight.Medium),
                    color = themeSpec.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** An ayah of the text search: its reference and the words around the match, the matched ones marked. */
@Composable
internal fun SearchHitRow(
    label: String,
    hit: SearchVerseHit,
    snippet: SearchVerseSnippet?,
    quranFont: FontFamily,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val ellipsis = strings.get("reader:quranSearch.ellipsis", fallback = "…")
    val prefix = if (snippet?.cutStart == true) "$ellipsis " else ""
    val text = prefix + (snippet?.text ?: "") + (if (snippet?.cutEnd == true) " $ellipsis" else "")
    val description = strings.format(
        key = "reader:quranSearch.hitLabel",
        params = mapOf("verse" to label, "text" to snippet?.text.orEmpty()),
        fallback = "$label: ${snippet?.text.orEmpty()}",
    )
    var layout by remember(text) { mutableStateOf<TextLayoutResult?>(null) }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = description }
            .padding(horizontal = 16.dp, vertical = 12.dp)
            .testTag("mushaf_search_hit_${hit.verseKey.asKeyString()}"),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = label,
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            if (hit.matches.size > 1) {
                Text(
                    text = strings.plural(
                        key = "reader:quranSearch.matchCount",
                        count = hit.matches.size.toLong(),
                        fallback = "${hit.matches.size} matches",
                    ),
                    style = Bayaan.type.style(11f, FontWeight.Medium),
                    color = colors.text,
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .background(colors.text(0.06f))
                        .padding(horizontal = 8.dp, vertical = 2.dp),
                )
            }
        }
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            Text(
                text = text,
                style = TextStyle(
                    fontFamily = quranFont,
                    fontSize = 22.sp,
                    lineHeight = 42.sp,
                    letterSpacing = 0.sp,
                    textDirection = TextDirection.Rtl,
                ),
                color = colors.text,
                onTextLayout = { layout = it },
                modifier = Modifier
                    .fillMaxWidth()
                    .drawBehind {
                        val result = layout ?: return@drawBehind
                        snippet?.highlights?.forEach { range ->
                            drawWordMark(
                                layout = result,
                                start = prefix.length + range.start,
                                end = prefix.length + range.endExclusive,
                                color = colors.text(if (colors.isDark) 0.22f else 0.25f),
                            )
                        }
                    },
            )
        }
    }
}

/** Marks one word. It never breaks over two lines, so one box holds its letters and signs. */
private fun DrawScope.drawWordMark(layout: TextLayoutResult, start: Int, end: Int, color: Color) {
    val length = layout.layoutInput.text.length
    val boxes = (start until end.coerceAtMost(length)).map(layout::getBoundingBox).filter { it.width > 0f }
    if (boxes.isEmpty()) return
    val line = layout.getLineForOffset(start)
    val baseline = layout.getLineBaseline(line)
    val fontSize = 22.sp.toPx()
    val left = boxes.minOf { it.left } - 1.5.dp.toPx()
    val right = boxes.maxOf { it.right } + 1.5.dp.toPx()
    val top = (baseline - fontSize * 1.18f).coerceAtLeast(layout.getLineTop(line))
    val bottom = (baseline + fontSize * 0.60f).coerceAtMost(layout.getLineBottom(line))
    drawRoundRect(
        color = color,
        topLeft = Offset(left, top),
        size = Size(right - left, bottom - top),
        cornerRadius = CornerRadius(4.dp.toPx()),
    )
}

/** The places opened before, or what the search can find when there are none. */
@Composable
internal fun SearchHistoryList(
    entries: List<MushafSearchHistoryEntry>,
    shownRewayah: RewayahId,
    themeSpec: ReadingThemeSpec,
    onOpen: (MushafSearchHistoryEntry) -> Unit,
    onClear: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 44.dp),
    ) {
        if (entries.isEmpty()) {
            item(key = "search_hint") {
                SearchEmptyStateView(
                    title = strings.get("reader:search.emptyTitle", fallback = "Search the Mushaf"),
                    subtitle = strings.get(
                        "reader:search.emptySubtitle",
                        fallback = "Find words of the Quran, surahs, pages, or juz",
                    ),
                    testTag = "mushaf_search_hint",
                )
            }
            return@LazyColumn
        }
        item(key = "recent_hdr") {
            SectionTitleRow(
                title = strings.get("reader:search.recentSearches", fallback = "Recent searches"),
                themeSpec = themeSpec,
                onClear = onClear,
            )
        }
        itemsIndexed(entries, key = { index, _ -> index }) { _, entry ->
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button) { onOpen(entry) }
                    .padding(horizontal = 16.dp, vertical = 11.dp)
                    .testTag("mushaf_search_history_row"),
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
                    text = entry.labelIn(shownRewayah, strings),
                    fontSize = 14.sp,
                    color = themeSpec.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
            }
            HorizontalDivider(
                color = themeSpec.hairlineDivider,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
    }
}

@Composable
private fun SectionTitleRow(title: String, themeSpec: ReadingThemeSpec, onClear: (() -> Unit)?) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = title.uppercase(),
            fontSize = 10.5.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = if (strings.allowsLetterSpacing) 0.8.sp else 0.sp,
            color = themeSpec.textSecondary.copy(alpha = 0.72f),
        )
        if (onClear != null) {
            Text(
                text = strings.get("common:actions.clear", fallback = "Clear"),
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                color = themeSpec.textSecondary,
                modifier = Modifier
                    .clickable(role = Role.Button, onClick = onClear)
                    .padding(vertical = 10.dp),
            )
        }
    }
}

/** A titled row of chips above the surah list. */
@Composable
internal fun ChipSection(
    title: String,
    themeSpec: ReadingThemeSpec,
    onClear: (() -> Unit)? = null,
    chips: LazyListScope.() -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp, bottom = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        SectionTitleRow(title = title, themeSpec = themeSpec, onClear = onClear)
        LazyRow(
            contentPadding = PaddingValues(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            content = chips,
        )
    }
}

/** Neutral 10dp `text@5%` chip. */
@Composable
internal fun SearchChip(
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
    content: @Composable RowScope.() -> Unit,
) {
    val shape = RoundedCornerShape(10.dp)
    Row(
        modifier = Modifier
            .clip(shape)
            .background(themeSpec.text.copy(alpha = 0.05f))
            .border(1.dp, themeSpec.text.copy(alpha = 0.08f), shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        content = content,
    )
}

@Composable
internal fun ChipText(text: String, color: Color) {
    Text(text = text, fontSize = 12.5.sp, fontWeight = FontWeight.Medium, color = color, maxLines = 1)
}
