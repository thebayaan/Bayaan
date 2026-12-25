package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan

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
                // The corpus numbers homonym lemmas (`RootLemmaChips.tsx`).
                label = rawLemma?.let { strings.localizeDigits(it) } ?: otherFormsLabel,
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
