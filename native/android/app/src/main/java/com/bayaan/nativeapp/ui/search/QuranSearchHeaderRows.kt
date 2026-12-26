package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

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
