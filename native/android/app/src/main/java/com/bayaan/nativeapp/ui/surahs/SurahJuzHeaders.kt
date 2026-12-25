package com.bayaan.nativeapp.ui.surahs

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.withRnHeight
import java.util.Locale

/**
 * Sticky Juz section header rendered from Rust `FfiSurahListRow.JuzHeader` (all 30 Juz sections),
 * matching `SurahsView.tsx:146-170, 419-435` (`A5A-V06`, `A5B-V08`, `B-01`):
 * - Uppercase `12sp SemiBold` (`letterSpacing = 0.8sp`) in LTR (`"JUZ 1"`, `"JUZ 'AMMA"`).
 * - Eastern Arabic-Indic digits in Arabic RTL (`"الجزء ١"`, `"جزء عمّ"`).
 * - NO unauthorized trailing `"Page N"` label.
 */
@Composable
fun JuzStickyHeader(
    header: FfiSurahListRow.JuzHeader,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
    onOpenPage: ((Int) -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val label = formatLocalizedJuzHeader(header.juz.toInt(), strings)

    Box(
        modifier = modifier
            .fillMaxWidth()
            .background(colors.background)
            .let { base ->
                if (onOpenPage != null) {
                    base.clickable { onOpenPage(header.startPage.toInt()) }
                } else {
                    base
                }
            }
            .padding(start = horizontalPadding, end = horizontalPadding, top = 14.dp, bottom = 6.dp),
    ) {
        Text(
            text = label,
            style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp).withRnHeight(),
            color = colors.textSecondary,
            maxLines = 1,
        )
    }
}

/**
 * Inline tablet Juz label placed above multi-column Surah cells when `row.hasJuzStarts == true`
 * (`SurahsView.tsx:202-231, 425-435`, `B-03`, `A5A-V01`). Renders `' '` on sibling columns where
 * `juz == null` so all rows stay horizontally aligned.
 */
@Composable
fun InlineTabletJuzLabel(
    juz: Int?,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val label = if (juz != null) formatLocalizedJuzHeader(juz, strings) else " "

    Text(
        text = label,
        style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp),
        color = if (juz != null) colors.textSecondary else Color.Transparent,
        maxLines = 1,
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 12.dp, end = 12.dp, top = 14.dp, bottom = 2.dp),
    )
}

/**
 * Tablet table column header paired with `SurahListRow(tableColumns = true)`, matching
 * `ReciterProfile.tsx` (`A5B-V09`):
 * - Uppercase `12sp SemiBold` (`letterSpacing = 0.8sp`), leading `64dp` glyph spacer + `4dp` start
 *   offset, Revelation `130dp`, Verses `80dp` start-aligned, NO bottom divider.
 */
@Composable
fun SurahTableHeader(modifier: Modifier = Modifier) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current

    fun headerText(key: String): String {
        val raw = strings.get(key)
        return if (strings.isRtl) raw else raw.uppercase(Locale.getDefault())
    }

    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 12.dp, end = 12.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Spacer(modifier = Modifier.width(64.dp))
        Text(
            text = headerText("home:surahItem.columnSurah"),
            style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp),
            color = colors.textSecondary,
            maxLines = 1,
            modifier = Modifier
                .weight(1f)
                .padding(start = 4.dp),
        )
        Text(
            text = headerText("home:surahItem.columnRevelation"),
            style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp),
            color = colors.textSecondary,
            maxLines = 1,
            modifier = Modifier.width(130.dp),
        )
        Text(
            text = headerText("home:surahItem.columnVerses"),
            style = type.style(12f, FontWeight.SemiBold, letterSpacing = 0.8.sp),
            color = colors.textSecondary,
            maxLines = 1,
            modifier = Modifier.width(80.dp),
        )
        Spacer(modifier = Modifier.width(58.dp))
    }
}
