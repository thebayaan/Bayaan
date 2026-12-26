package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.MakkahPlaceIcon
import com.bayaan.nativeapp.ui.surahs.SurahGlyphMap
import com.bayaan.nativeapp.ui.surahs.surahMeaningOrNull
import com.bayaan.nativeapp.ui.surahs.surahRowA11yLabel
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.withRnHeight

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
    val versesLabel = strings.plural(
        key = "home:surahItem.verses",
        count = surah.versesCount.toLong(),
        fallback = "${surah.versesCount} verses",
    )
    val secondaryText = if (strings.isRtl) versesLabel else surah.translatedNameEnglish
    val a11yLabel = surahRowA11yLabel(
        name = strings.format(
            key = "home:surahItem.a11yName",
            params = mapOf("name" to localizedSurahName(surah, strings.isRtl)),
        ),
        meaning = surahMeaningOrNull(surah, strings.isRtl),
        verses = versesLabel,
        playing = null,
        downloaded = null,
        separator = strings.get("home:surahItem.a11ySeparator"),
    )
    val readHint = strings.get("home:surahItem.a11yReadHint")
    val playAction = strings.get("home:surahItem.a11yPlayAction")

    Row(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 61.dp)
            .combinedClickable(
                role = Role.Button,
                onClickLabel = readHint,
                onLongClickLabel = onLongClick?.let { playAction },
                onClick = onClick,
                onLongClick = onLongClick,
            )
            .semantics { contentDescription = a11yLabel }
            .padding(start = 12.dp, end = 12.dp, top = 8.dp, bottom = 8.dp)
            .testTag("${testTagPrefix}_${surah.id}"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        // The row's label speaks for the glyph and the texts.
        Box(
            modifier = Modifier
                .size(width = 60.dp, height = 45.dp)
                .semantics { hideFromAccessibility() },
            contentAlignment = Alignment.Center,
        ) {
            if (glyph != null) {
                Text(
                    text = glyph,
                    fontFamily = surahGlyphFont,
                    // An image of the name beside it: it keeps to its box when the text grows.
                    fontSize = with(LocalDensity.current) { 20.dp.toSp() },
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
            modifier = Modifier
                .weight(1f)
                .semantics { hideFromAccessibility() },
        ) {
            Text(
                text = displayTitle,
                style = Bayaan.type.style(13f, FontWeight.Bold).withRnHeight(),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = secondaryText,
                style = Bayaan.type.style(11f, FontWeight.Medium).withRnHeight(),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Row(
                modifier = Modifier
                    .padding(top = 3.dp)
                    .clip(RoundedCornerShape(3.dp))
                    .background(colors.card.copy(alpha = 0.80f))
                    .border(1.dp, colors.border.copy(alpha = 0.12f), RoundedCornerShape(3.dp))
                    .padding(horizontal = 6.dp, vertical = 2.dp),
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
                    style = Bayaan.type.style(9f, FontWeight.Medium).withRnHeight(),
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
