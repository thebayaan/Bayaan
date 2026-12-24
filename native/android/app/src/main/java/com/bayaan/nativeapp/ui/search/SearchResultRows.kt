package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.MakkahPlaceIcon
import com.bayaan.nativeapp.ui.surahs.SurahGlyphMap
import com.bayaan.nativeapp.ui.theme.Bayaan

@Composable
internal fun rememberSurahNamesGlyphFont(): FontFamily {
    val context = LocalContext.current
    return remember(context) {
        MushafFontLoader.loadSurahNamesGlyphFontFamily(context)
    }
}

@Composable
internal fun rememberQuranSnippetFont(): FontFamily {
    val context = LocalContext.current
    return remember(context) {
        MushafFontLoader.loadMushafFontFamily(
            context = context,
            script = MushafScript.MADANI_1421,
            rewayah = RewayahId.HAFS,
        )
    }
}

@Composable
internal fun rememberUthmaniLemmaFont(): FontFamily {
    val context = LocalContext.current
    return remember(context) {
        MushafFontLoader.loadArabicReadingFontFamily(context)
    }
}

internal fun isolateBidi(value: String): String = "\u2068$value\u2069"

internal fun localizedSurahName(surah: SurahMeta, isArabic: Boolean): String =
    if (isArabic) surah.nameArabic else surah.name

internal fun formatLocalizedVerseLabel(
    verseKey: VerseKey,
    surah: SurahMeta?,
    strings: BayaanStrings,
): String {
    val surahName = if (surah != null) {
        localizedSurahName(surah, strings.isRtl)
    } else {
        strings.format(
            key = "common:labels.surahNumber",
            params = mapOf("number" to strings.formatNumber(verseKey.surah)),
            fallback = "Surah ${verseKey.surah}",
        )
    }
    return strings.format(
        key = "reader:verseLabel",
        params = mapOf(
            "surah" to surahName,
            "surahNumber" to strings.formatNumber(verseKey.surah),
            "ayah" to strings.formatNumber(verseKey.ayah),
        ),
        fallback = "$surahName ${verseKey.surah}:${verseKey.ayah}",
    )
}

/**
 * Exact `origin/develop` `SurahItem.tsx` row inside Search results and Recent Searches:
 * - Leading `60×45dp` calligraphic `surah_names.ttf` glyph (`20sp`)
 * - Title: `${num}. ${name}` (`13sp Bold`), subtitle meaning/ayahs (`11sp Medium`),
 *   compact Makkah/Madinah location pill (`9sp Medium`, `3dp` radius)
 * - Optional trailing remove (`×`) button in Recents or Play/More controls on Tablet.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun SurahSearchRow(
    surah: SurahMeta,
    surahGlyphFont: FontFamily,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    onRemove: (() -> Unit)? = null,
    testTagPrefix: String = "search_surah_row",
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val glyph = surahCalligraphyGlyph(surah.id)
    val isMakki = surah.revelationPlace == RevelationPlace.MAKKAH
    val placeLabel = if (isMakki) {
        strings.get("home:surahItem.makkah", fallback = "Makkah")
    } else {
        strings.get("home:surahItem.madinah", fallback = "Madinah")
    }
    val displayTitle = "${strings.formatNumber(surah.id)}. ${localizedSurahName(surah, strings.isRtl)}"
    val secondaryText = if (strings.isRtl) {
        strings.plural(
            key = "home:surahItem.verses",
            count = surah.versesCount.toLong(),
            fallback = "${surah.versesCount} verses",
        )
    } else {
        surah.translatedNameEnglish
    }

    Row(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 61.dp)
            .combinedClickable(
                role = Role.Button,
                onClick = onClick,
                onLongClick = onLongClick,
            )
            .padding(start = 12.dp, end = 12.dp, top = 8.dp, bottom = 8.dp)
            .testTag("${testTagPrefix}_${surah.id}"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            modifier = Modifier.size(width = 60.dp, height = 45.dp),
            contentAlignment = Alignment.Center,
        ) {
            if (glyph != null) {
                Text(
                    text = glyph,
                    fontFamily = surahGlyphFont,
                    fontSize = 20.sp,
                    color = colors.text,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                )
            } else {
                Text(
                    text = surah.nameArabic,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold, letterSpacing = 0.sp),
                    color = colors.text,
                    maxLines = 1,
                )
            }
        }

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = displayTitle,
                style = Bayaan.type.style(13f, FontWeight.Bold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = secondaryText,
                style = Bayaan.type.style(11f, FontWeight.Medium),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Row(
                modifier = Modifier
                    .padding(top = 1.dp)
                    .clip(RoundedCornerShape(3.dp))
                    .background(colors.card.copy(alpha = 0.80f))
                    .border(1.dp, colors.border.copy(alpha = 0.12f), RoundedCornerShape(3.dp))
                    .padding(horizontal = 5.dp, vertical = 1.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                if (isMakki) {
                    MakkahPlaceIcon(
                        color = colors.textSecondary,
                        secondaryColor = colors.card.copy(alpha = 0.80f),
                        modifier = Modifier.size(13.dp),
                    )
                } else {
                    BayaanIconImage(
                        icon = BayaanIcon.Madinah,
                        contentDescription = null,
                        modifier = Modifier.size(13.dp),
                        tint = colors.textSecondary,
                    )
                }
                Text(
                    text = placeLabel,
                    style = Bayaan.type.style(9f, FontWeight.Medium),
                    color = colors.textSecondary,
                    maxLines = 1,
                )
            }
        }

        if (onRemove != null) {
            RecentRemoveIconButton(
                onClick = onRemove,
                tag = "${testTagPrefix}_remove_${surah.id}",
            )
        }
    }
}

/**
 * Exact `origin/develop` `ReciterItem.tsx` row:
 * `50dp` circular avatar (`marginEnd: 12dp`), `14sp SemiBold` localized reciter display name,
 * `12sp Regular` rewayat subtitle (`paddingVertical: 8dp`, `paddingHorizontal: 18dp`).
 */
@Composable
internal fun ReciterSearchRow(
    reciter: SearchReciterItem,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onRemove: (() -> Unit)? = null,
    testTagPrefix: String = "search_reciter_row",
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val displayName = reciter.displayName(strings.isRtl)
    val localizedRewayah = reciter.localizedPrimaryRewayah(strings.isRtl)
    val subtitle = when {
        reciter.rewayatCount > 1 -> strings.plural(
            key = "home:reciterCard.rewayatAvailable",
            count = reciter.rewayatCount.toLong(),
            fallback = "${reciter.rewayatCount} rewayat available",
        )
        !localizedRewayah.isNullOrBlank() -> localizedRewayah
        else -> strings.get("common:terms.reciter", fallback = "Reciter")
    }

    Row(
        modifier = modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 8.dp)
            .testTag("${testTagPrefix}_${reciter.id}"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        ReciterPortrait(
            imageUrl = reciter.imageUrl,
            reciterName = reciter.name,
            displayName = displayName,
            shape = CircleShape,
            iconSize = 22.dp,
            modifier = Modifier.size(50.dp),
        )
        Spacer(Modifier.width(12.dp))
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = displayName,
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                style = Bayaan.type.style(12f, FontWeight.Normal),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (onRemove != null) {
            RecentRemoveIconButton(
                onClick = onRemove,
                tag = "${testTagPrefix}_remove_${reciter.id}",
            )
        }
    }
}

/**
 * Adhkar super-category catalog match row hydrated strictly from Rust `searchAdhkarLimited`.
 */
@Composable
internal fun AdhkarSearchRow(
    adhkar: SearchAdhkarItem,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val tintColor = parseSearchHexColor(adhkar.colorHex, colors.accent)
    val title = adhkar.localizedTitle(strings.isRtl)
    val subtitle = if (adhkar.itemCount > 0) {
        strings.plural(
            key = "home:adhkar.count",
            count = adhkar.itemCount.toLong(),
            fallback = "${adhkar.itemCount} adhkar",
        )
    } else {
        strings.get("common:terms.adhkar", fallback = "Adhkar")
    }

    Row(
        modifier = modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 8.dp)
            .testTag("search_adhkar_row_${adhkar.id}"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(50.dp)
                .clip(RoundedCornerShape(14.dp))
                .background(tintColor.copy(alpha = 0.14f))
                .border(1.dp, tintColor.copy(alpha = 0.35f), RoundedCornerShape(14.dp)),
            contentAlignment = Alignment.Center,
        ) {
            BayaanIconImage(
                icon = BayaanIcon.Tasbih,
                contentDescription = null,
                modifier = Modifier.size(22.dp),
                tint = colors.text,
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = title,
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                style = Bayaan.type.style(12f, FontWeight.Normal),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        BayaanIconImage(
            icon = BayaanIcon.ChevronRight,
            contentDescription = null,
            modifier = Modifier
                .size(16.dp)
                .rtlMirror(strings.isRtl),
            tint = colors.textSecondary.copy(alpha = 0.55f),
        )
    }
}

/**
 * Exact `origin/develop` `RecentVerseRow.tsx`:
 * `minHeight = 44dp`, leading `60×45dp` icon container aligning with Surah calligraphy rows,
 * `13sp Bold` localized verse reference.
 */
@Composable
internal fun RecentVerseRow(
    item: SearchRecentItem,
    surahById: Map<Int, SurahMeta>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onRemove: (() -> Unit)? = null,
    rewayah: RewayahId = RewayahId.HAFS,
    unitAyah: Int? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val parsedKey = remember(item.targetId) { VerseKey.parse(item.targetId) }
    val label = if (parsedKey != null) {
        recentVerseLabel(parsedKey, surahById[parsedKey.surah], rewayah, unitAyah, strings)
    } else {
        item.displayLabel ?: item.targetId
    }

    Row(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 44.dp)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(start = 12.dp, end = 12.dp, top = 8.dp, bottom = 8.dp)
            .testTag("search_recent_verse_${item.targetId}")
            .semantics { contentDescription = label },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            modifier = Modifier.size(width = 60.dp, height = 45.dp),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = A5FeatherIcons.BookOpen,
                contentDescription = null,
                modifier = Modifier.size(20.dp),
                tint = colors.text,
            )
        }
        Text(
            text = label,
            style = Bayaan.type.style(13f, FontWeight.Bold),
            color = colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (onRemove != null) {
            RecentRemoveIconButton(
                onClick = onRemove,
                tag = "search_recent_remove_verse_${item.targetId}",
            )
        }
    }
}

/**
 * Exact `origin/develop` `QuranResultRowView.tsx:155-176` section header (`Ayahs` + summary +
 * optional `allWordsNote` / `hafsNote`).
 */
@Composable
internal fun QuranSectionHeaderRow(
    ayahCount: Int,
    occurrenceCount: Int,
    matchKind: SearchQuranMatchKind,
    showHafsNote: Boolean,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val secondaryInk = colors.textSecondary.copy(alpha = 0.80f)
    val ayahsLabel = strings.plural(
        key = "reader:quranSearch.ayahCount",
        count = ayahCount.toLong(),
        fallback = "$ayahCount ayahs",
    )
    val matchesLabel = strings.plural(
        key = "reader:quranSearch.matchCount",
        count = occurrenceCount.toLong(),
        fallback = "$occurrenceCount matches",
    )
    val summary = strings.format(
        key = "reader:quranSearch.summary",
        params = mapOf("ayahs" to ayahsLabel, "matches" to matchesLabel),
        fallback = "$ayahsLabel · $matchesLabel",
    )

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = horizontalPadding, end = horizontalPadding, top = 20.dp, bottom = 6.dp)
            .testTag("search_quran_section_header"),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = strings.get("common:terms.ayahs", fallback = "Ayahs").uppercase(),
                style = Bayaan.type.style(12f, FontWeight.SemiBold, letterSpacing = 0.5.sp),
                color = secondaryInk,
                modifier = Modifier.semantics { heading() },
            )
            Text(
                text = summary,
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = secondaryInk,
            )
        }
        if (matchKind == SearchQuranMatchKind.ALL_WORDS) {
            Text(
                text = strings.get(
                    "reader:quranSearch.allWordsNote",
                    fallback = "No ayah has these words in this order. These ayahs have all of them:",
                ),
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.text,
            )
        } else if (showHafsNote) {
            Text(
                text = strings.get(
                    "reader:quranSearch.hafsNote",
                    fallback = "Searched in the Hafs text",
                ),
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.text,
            )
        }
    }
}

/** A failed Quran search: still pending while the bundled assets are being unpacked, else an error. */
@Composable
internal fun QuranSearchFailureRow(awaitingAssets: Boolean, modifier: Modifier = Modifier) {
    if (awaitingAssets) {
        SearchLoadingIndicatorRow(showSearchingLabel = true, modifier = modifier)
    } else {
        QuranSearchErrorRow(modifier = modifier)
    }
}

/** `QuranResultRowView.tsx:149-154`: the Quran text could not be searched. */
@Composable
internal fun QuranSearchErrorRow(modifier: Modifier = Modifier) {
    Text(
        text = LocalBayaanStrings.current.get(
            "reader:quranSearch.loadFailed",
            fallback = "Couldn't search the Quran text.",
        ),
        style = Bayaan.type.style(13f, FontWeight.Medium),
        color = Bayaan.colors.textSecondary.copy(alpha = 0.80f),
        modifier = modifier
            .fillMaxWidth()
            .padding(16.dp)
            .semantics { liveRegion = LiveRegionMode.Polite }
            .testTag("search_quran_error"),
    )
}

/**
 * Exact `origin/develop` `QuranResultRowView.tsx:44-96` Root suggestion row.
 */
@Composable
internal fun QuranRootSuggestionRow(
    root: SearchRootInfo,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val title = strings.format(
        key = "reader:quranSearch.rootSuggestion",
        params = mapOf("root" to isolateBidi(root.root)),
        fallback = "Root ${root.root}",
    )
    val hint = strings.get(
        "reader:quranSearch.rootSuggestionHint",
        fallback = "Every word from this root",
    )

    Row(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 44.dp)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = horizontalPadding, vertical = 10.dp)
            .testTag("search_root_suggestion_${root.id}"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = Bayaan.type.style(15f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = hint,
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.textSecondary.copy(alpha = 0.80f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        BayaanIconImage(
            icon = BayaanIcon.ChevronRight,
            contentDescription = null,
            modifier = Modifier
                .size(18.dp)
                .rtlMirror(strings.isRtl),
            tint = colors.text(0.70f),
        )
    }
}

/**
 * Exact `origin/develop` `QuranResultRowView.tsx:187-204` Root search header.
 */
@Composable
internal fun QuranRootHeaderRow(
    root: SearchRootInfo,
    showHafsNote: Boolean,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val title = strings.format(
        key = "reader:quranSearch.rootTitle",
        params = mapOf("root" to isolateBidi(root.root)),
        fallback = "Root ${root.root}",
    )
    val wordsStr = strings.plural(
        key = "reader:quranSearch.wordCount",
        count = root.words.toLong(),
        fallback = "${root.words} words",
    )
    val ayahsStr = strings.plural(
        key = "reader:quranSearch.inAyahCount",
        count = root.ayahs.toLong(),
        fallback = "${root.ayahs} ayahs",
    )
    val summary = strings.format(
        key = "reader:quranSearch.rootSummary",
        params = mapOf("words" to wordsStr, "ayahs" to ayahsStr),
        fallback = "$wordsStr in $ayahsStr",
    )

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 8.dp)
            .testTag("search_root_header_${root.id}"),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(20f, FontWeight.SemiBold),
            color = colors.text,
            modifier = Modifier.semantics { heading() },
        )
        Text(
            text = summary,
            style = Bayaan.type.style(13f, FontWeight.Medium),
            color = colors.textSecondary.copy(alpha = 0.80f),
        )
        if (showHafsNote) {
            Text(
                text = strings.get(
                    "reader:quranSearch.hafsNote",
                    fallback = "Searched in the Hafs text",
                ),
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.text,
            )
        }
    }
}

/**
 * Exact `origin/develop` `RootLemmaChips.tsx` (`minHeight = 34dp`, `borderRadius = 17dp`,
 * Uthmani lemma label at `18sp`, selected `text`/`background`, unselected `text@0.06f`/`text`).
 */
@Composable
internal fun QuranRootLemmaChipsRow(
    root: SearchRootInfo,
    lemmas: List<SearchRootLemma>,
    selectedLemmaId: Int?,
    uthmaniFont: FontFamily,
    onSelectLemma: (Int?) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val allFormsLabel = strings.get("reader:quranSearch.allForms", fallback = "All forms")
    val otherFormsLabel = strings.get("reader:quranSearch.otherForms", fallback = "Other forms")

    LazyRow(
        modifier = modifier
            .fillMaxWidth()
            .testTag("search_root_lemma_chips"),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        item(key = "lemma_all") {
            LemmaChipPill(
                label = allFormsLabel,
                count = root.words,
                isQuranic = false,
                uthmaniFont = uthmaniFont,
                isSelected = selectedLemmaId == null,
                onClick = { onSelectLemma(null) },
                testTag = "search_lemma_chip_all",
            )
        }
        items(lemmas, key = { "lemma_${it.id}" }) { lemma ->
            val rawLemma = lemma.lemma
            val isQuranic = !rawLemma.isNullOrBlank()
            LemmaChipPill(
                label = rawLemma ?: otherFormsLabel,
                count = lemma.words,
                isQuranic = isQuranic,
                uthmaniFont = uthmaniFont,
                isSelected = selectedLemmaId == lemma.id,
                onClick = { onSelectLemma(lemma.id) },
                testTag = "search_lemma_chip_${lemma.id}",
            )
        }
    }
}

@Composable
private fun LemmaChipPill(
    label: String,
    count: Int,
    isQuranic: Boolean,
    uthmaniFont: FontFamily,
    isSelected: Boolean,
    onClick: () -> Unit,
    testTag: String,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bg = if (isSelected) colors.text else colors.text(0.06f)
    val fg = if (isSelected) colors.background else colors.text
    val countFg = if (isSelected) colors.background else colors.text(0.80f)
    val wordsStr = strings.plural(
        key = "reader:quranSearch.wordCount",
        count = count.toLong(),
        fallback = "$count words",
    )
    val a11yLabel = strings.format(
        key = "reader:quranSearch.lemmaChip",
        params = mapOf("lemma" to label, "words" to wordsStr),
        fallback = "$label, $wordsStr",
    )

    Row(
        modifier = Modifier
            .defaultMinSize(minHeight = 34.dp)
            .clip(RoundedCornerShape(17.dp))
            .background(bg)
            .clickable(role = Role.Tab, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 6.dp)
            .semantics {
                selected = isSelected
                contentDescription = a11yLabel
            }
            .testTag(testTag),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(
            text = label,
            style = if (isQuranic) {
                TextStyle(
                    fontFamily = uthmaniFont,
                    fontSize = 18.sp,
                    letterSpacing = 0.sp,
                    textDirection = TextDirection.Rtl,
                )
            } else {
                Bayaan.type.style(14f, FontWeight.SemiBold)
            },
            color = fg,
            maxLines = 1,
        )
        Text(
            text = strings.formatNumber(count),
            style = Bayaan.type.style(14f, FontWeight.Medium),
            color = countFg,
            maxLines = 1,
        )
    }
}

/**
 * Exact `origin/develop` `VerseHitRow.tsx` (`VISUAL_SPEC_M5_M6_M7.json:488-506`):
 * - Verse reference (`14sp SemiBold`, `reader:verseLabel`), optional match count badge
 *   (`11sp Medium`, `text@0.06f`, `8dp` radius), and localized page number.
 * - RTL Uthmanic/Digital Khatt Arabic snippet (`22sp`, `0.sp` letter spacing) with Rust-supplied
 *   matched word highlight tint (`text@0.22f` dark / `text@0.25f` light, NO font weight change!).
 */
@Composable
internal fun VerseHitRow(
    hit: SearchVerseHit,
    hydrated: SearchHydratedVerseData?,
    surah: SurahMeta?,
    quranFont: FontFamily,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
    showDivider: Boolean = false,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val reference = formatLocalizedVerseLabel(hit.verseKey, surah, strings)
    val matchCount = hit.matches.size
    val highlightBg = colors.text(if (colors.isDark) 0.22f else 0.25f)
    val ellipsis = strings.get("reader:quranSearch.ellipsis", fallback = "…")
    val snippet = hydrated?.snippet
    val plainText = snippet?.text ?: hit.rawSnippet.orEmpty()
    val a11yLabel = strings.format(
        key = "reader:quranSearch.hitLabel",
        params = mapOf("verse" to reference, "text" to plainText),
        fallback = "$reference: $plainText",
    )

    Column(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 44.dp)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = a11yLabel }
            .testTag("search_verse_hit_${hit.verseKey.asKeyString()}"),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = horizontalPadding, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = reference,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (matchCount > 1) {
                    Text(
                        text = strings.plural(
                            key = "reader:quranSearch.matchCount",
                            count = matchCount.toLong(),
                            fallback = "$matchCount matches",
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

            if (snippet != null && snippet.text.isNotEmpty()) {
                val displayText = remember(snippet, ellipsis) {
                    buildString {
                        if (snippet.cutStart) {
                            append(ellipsis)
                            append(' ')
                        }
                        append(snippet.text)
                        if (snippet.cutEnd) {
                            append(' ')
                            append(ellipsis)
                        }
                    }
                }
                val prefixOffset = if (snippet.cutStart) ellipsis.length + 1 else 0
                var textLayoutResult by remember(displayText) { mutableStateOf<TextLayoutResult?>(null) }

                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Text(
                        text = displayText,
                        style = TextStyle(
                            fontFamily = quranFont,
                            fontSize = 22.sp,
                            lineHeight = 42.sp,
                            lineHeightStyle = LineHeightStyle(
                                alignment = LineHeightStyle.Alignment.Proportional,
                                trim = LineHeightStyle.Trim.None,
                            ),
                            letterSpacing = 0.sp,
                            textDirection = TextDirection.Rtl,
                            textAlign = TextAlign.Start,
                        ),
                        color = colors.text,
                        onTextLayout = { textLayoutResult = it },
                        modifier = Modifier
                            .fillMaxWidth()
                            .drawBehind {
                                val layout = textLayoutResult ?: return@drawBehind
                                if (snippet.highlights.isEmpty()) return@drawBehind
                                val textLen = displayText.length
                                val fontSizePx = 22.sp.toPx()
                                val hPadPx = 1.5.dp.toPx()
                                val cornerPx = 4.dp.toPx()

                                for (range in snippet.highlights) {
                                    val start = (prefixOffset + range.start).coerceIn(0, textLen)
                                    val end = (prefixOffset + range.endExclusive).coerceIn(start, textLen)
                                    if (end <= start) continue

                                    // Merge glyph bounds per line with full diacritic-safe vertical bounds (A5B-R2-V03)
                                    val lineBounds = HashMap<Int, FloatArray>()
                                    for (idx in start until end) {
                                        val line = layout.getLineForOffset(idx)
                                        val box = layout.getBoundingBox(idx)
                                        if (box.width <= 0f && box.height <= 0f) continue
                                        val acc = lineBounds.getOrPut(line) {
                                            floatArrayOf(Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)
                                        }
                                        if (box.left < acc[0]) acc[0] = box.left
                                        if (box.right > acc[1]) acc[1] = box.right
                                    }

                                    for ((line, lr) in lineBounds) {
                                        if (!lr[0].isFinite() || !lr[1].isFinite() || lr[1] <= lr[0]) continue
                                        val lineTop = layout.getLineTop(line)
                                        val lineBottom = layout.getLineBottom(line)
                                        val baseline = layout.getLineBaseline(line)
                                        val top = (baseline - fontSizePx * 1.18f).coerceAtLeast(lineTop)
                                        val bottom = (baseline + fontSizePx * 0.60f).coerceAtMost(lineBottom)
                                        val left = (lr[0] - hPadPx).coerceAtLeast(0f)
                                        val right = (lr[1] + hPadPx).coerceAtMost(size.width)
                                        if (right > left && bottom > top) {
                                            drawRoundRect(
                                                color = highlightBg,
                                                topLeft = Offset(left, top),
                                                size = Size(right - left, bottom - top),
                                                cornerRadius = CornerRadius(cornerPx, cornerPx),
                                            )
                                        }
                                    }
                                }
                            },
                    )
                }
            } else if (!hit.rawSnippet.isNullOrBlank()) {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Text(
                        text = hit.rawSnippet,
                        style = TextStyle(
                            fontFamily = quranFont,
                            fontSize = 22.sp,
                            lineHeight = 42.sp,
                            lineHeightStyle = LineHeightStyle(
                                alignment = LineHeightStyle.Alignment.Proportional,
                                trim = LineHeightStyle.Trim.None,
                            ),
                            letterSpacing = 0.sp,
                            textDirection = TextDirection.Rtl,
                            textAlign = TextAlign.Start,
                        ),
                        color = colors.text,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            } else {
                Spacer(Modifier.height(42.dp))
            }
        }

        if (showDivider) {
            HorizontalDivider(
                thickness = 0.5.dp,
                color = colors.border.copy(alpha = 0.12f),
                modifier = Modifier.padding(horizontal = horizontalPadding),
            )
        }
    }
}

/**
 * Exact `origin/develop` `QuranResultRowView.tsx:98-125` 30-per-page pagination CTA.
 */
@Composable
internal fun QuranShowMoreRow(
    remainingCount: Int,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val nextBatch = remainingCount.coerceAtMost(QURAN_SEARCH_PAGE_SIZE)
    val label = strings.plural(
        key = "reader:quranSearch.showMore",
        count = nextBatch.toLong(),
        fallback = "Show $nextBatch more",
    )

    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalPadding, vertical = 8.dp)
            .defaultMinSize(minHeight = 44.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(colors.text(0.04f))
            .clickable(role = Role.Button, onClick = onClick)
            .testTag("search_quran_show_more"),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(14f, FontWeight.SemiBold),
            color = colors.text,
        )
    }
}

/**
 * Exact `origin/develop` `SearchView.tsx:794-825,869-903,967-981` centered empty / no-results view.
 */
@Composable
internal fun SearchEmptyStateView(
    title: String,
    subtitle: String,
    testTag: String,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(top = 120.dp, start = 24.dp, end = 24.dp)
            .testTag(testTag),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Icon(
            imageVector = A5FeatherIcons.Search,
            contentDescription = null,
            modifier = Modifier.size(36.dp),
            tint = colors.textSecondary.copy(alpha = 0.12f),
        )
        Text(
            text = title,
            style = Bayaan.type.style(15f, FontWeight.SemiBold),
            color = colors.textSecondary.copy(alpha = 0.35f),
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 14.dp),
        )
        Text(
            text = subtitle,
            style = Bayaan.type.style(12.5f, FontWeight.Medium),
            color = colors.textSecondary.copy(alpha = 0.20f),
            textAlign = TextAlign.Center,
        )
    }
}

@Composable
internal fun SearchLoadingIndicatorRow(
    modifier: Modifier = Modifier,
    showSearchingLabel: Boolean = false,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = 20.dp, horizontal = 16.dp)
            .testTag("search_loading_indicator"),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CircularProgressIndicator(
            modifier = Modifier.size(24.dp),
            strokeWidth = 2.dp,
            color = colors.textSecondary,
        )
        if (showSearchingLabel) {
            Spacer(Modifier.width(10.dp))
            Text(
                text = strings.get("reader:quranSearch.searching", fallback = "Searching the Quran…"),
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.textSecondary.copy(alpha = 0.80f),
            )
        }
    }
}

@Composable
internal fun SearchCatalogSectionHeader(
    title: String,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
) {
    val colors = Bayaan.colors
    Text(
        text = title.uppercase(),
        style = Bayaan.type.style(10.5f, FontWeight.SemiBold, letterSpacing = 1.0.sp),
        color = colors.textSecondary.copy(alpha = 0.50f),
        modifier = modifier
            .fillMaxWidth()
            .padding(start = horizontalPadding, end = horizontalPadding, top = 16.dp, bottom = 6.dp)
            .semantics { heading() },
    )
}

@Composable
private fun RecentRemoveIconButton(
    onClick: () -> Unit,
    tag: String,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    IconButton(
        onClick = onClick,
        modifier = Modifier
            .size(36.dp)
            .testTag(tag),
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Close,
            contentDescription = strings.get("common:actions.remove", fallback = "Remove"),
            modifier = Modifier.size(15.dp),
            tint = colors.textSecondary.copy(alpha = 0.55f),
        )
    }
}

internal fun Modifier.rtlMirror(isRtl: Boolean): Modifier =
    if (isRtl) graphicsLayer { scaleX = -1f } else this

/** Single canonical `surah_names.ttf` PUA lookup delegating to [SurahGlyphMap] (`m-04`). */
internal fun surahCalligraphyGlyph(surahId: Int): String? =
    SurahGlyphMap.glyphFor(surahId).takeIf { it.isNotEmpty() }
