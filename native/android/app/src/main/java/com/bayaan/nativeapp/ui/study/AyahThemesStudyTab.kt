package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.verticalDp

// ═════════════════════════════════════════════════════════════════════════════
// 6. AYAH THEMES (موضوعات الآيات) — Strictly from Rust `themesForVerse`
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun AyahThemesStudyTab(
    themes: List<AyahThemePassage>,
    palette: StudyPalette,
    isLoading: Boolean = false,
    onJumpToVerse: (VerseKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current

    if (isLoading && themes.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (themes.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:verseActions.theme", "Theme"),
            message = strings.get("sheets:themeContent.empty", "No thematic data for this verse."),
            palette = palette,
            modifier = modifier,
        )
        return
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(top = verticalDp(16f)),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        themes.forEach { passage ->
            val surah = RustQuranMetadata.surahById(passage.surahId)
            val surahName = if (strings.isRtl) {
                surah?.nameArabic ?: "سورة ${passage.surahId}"
            } else {
                surah?.name ?: "Surah ${passage.surahId}"
            }

            Column(verticalArrangement = Arrangement.spacedBy(verticalDp(16f))) {
                Text(
                    text = passage.themeTitle,
                    fontSize = 17.sp,
                    lineHeight = 24.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.text,
                )

                // Exact `ThemeContent.tsx` 3-row info card (Surah, Passage, Verses)
                StudyCard(palette = palette, cornerRadiusDp = 14) {
                    ThemeInfoRow(
                        label = strings.get("common:terms.surah", "Surah"),
                        value = surahName,
                        palette = palette,
                    )
                    HorizontalDivider(
                        color = palette.rowDivider,
                        modifier = Modifier.padding(horizontal = 14.dp),
                    )
                    ThemeInfoRow(
                        label = strings.get("sheets:themeContent.passage", "Passage"),
                        value = strings.localizeDigits(passage.passageRangeLabel),
                        palette = palette,
                        onClick = { onJumpToVerse(passage.startVerseKey) },
                    )
                    HorizontalDivider(
                        color = palette.rowDivider,
                        modifier = Modifier.padding(horizontal = 14.dp),
                    )
                    ThemeInfoRow(
                        label = strings.get("sheets:themeContent.verses", "Verses"),
                        value = strings.formatNumber(passage.verseCount),
                        palette = palette,
                    )
                }
            }
        }
    }
}

@Composable
private fun ThemeInfoRow(
    label: String,
    value: String,
    palette: StudyPalette,
    onClick: (() -> Unit)? = null,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.clickable(role = Role.Button, onClick = onClick) else Modifier)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = label,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.Medium,
            color = palette.textTertiary,
            // RN's text line is taller than Compose's.
            modifier = Modifier.heightIn(min = 20.dp).wrapContentHeight(),
        )
        Text(
            text = value,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.text.copy(alpha = 0.85f),
        )
    }
}
