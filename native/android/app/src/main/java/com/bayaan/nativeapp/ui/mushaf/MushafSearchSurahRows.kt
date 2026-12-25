package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.search.surahCalligraphyGlyph
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

@Composable
internal fun JuzSectionHeader(
    juzNumber: Int,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val label = if (juzNumber == 30) {
        strings.get("reader:search.juzAmma", fallback = "Juz 'Amma")
    } else {
        strings.juzLabel(juzNumber)
    }
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(themeSpec.background)
            .clickable(onClick = onClick)
            .padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 6.dp),
    ) {
        Text(
            text = label.uppercase(),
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
internal fun SurahCalligraphyRow(
    surah: SurahMeta,
    surahGlyphFont: androidx.compose.ui.text.font.FontFamily,
    themeSpec: ReadingThemeSpec,
    onClick: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val glyph = surahCalligraphyGlyph(surah.id)
    val isMakki = surah.revelationPlace == RevelationPlace.MAKKAH
    val placeLabel = if (isMakki) {
        strings.get("home:surahItem.makkah", fallback = "Makkah")
    } else {
        strings.get("home:surahItem.madinah", fallback = "Madinah")
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(role = Role.Button, onClick = onClick)
            .padding(start = 12.dp, end = 16.dp, top = 8.dp, bottom = 8.dp)
            .testTag("mushaf_search_surah_${surah.id}"),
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
                    // An image of the name beside it: it keeps to its box when the text grows.
                    fontSize = with(LocalDensity.current) { 20.dp.toSp() },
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
