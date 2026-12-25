package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.mushaf.QuranText

private const val INITIAL_SIMILAR_VERSES_VISIBLE = 20

// ═════════════════════════════════════════════════════════════════════════════
// 4. SIMILAR VERSES ('similar' — DISTINCT from Shared Phrases / Mutashabihat!)
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun SimilarVersesStudyTab(
    sourceVerseKey: VerseKey,
    matches: List<SimilarVerseMatch>,
    verseArabicPreviews: Map<VerseKey, String>,
    rewayah: RewayahId,
    palette: StudyPalette,
    isLoading: Boolean = false,
    rewayahShortLabel: String = rewayah.displayName,
    textFailed: Boolean = false,
    script: MushafScript = MushafScript.MADANI_1421,
    allahNameColor: Color? = null,
    findAllahNames: (String) -> List<IntRange> = { emptyList() },
    onRetry: () -> Unit = {},
    onJumpToVerse: (VerseKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberStudyArabicFontFamily(script)
    val filteredMatches = remember(matches, sourceVerseKey) {
        matches.filter { it.matchedVerseKey != sourceVerseKey }
    }
    var showAll by remember(sourceVerseKey) { mutableStateOf(false) }

    if (isLoading && filteredMatches.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (filteredMatches.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:verseActions.similarVerses", "Similar Verses"),
            message = strings.get("sheets:similar.empty", "No similar verses found for this ayah."),
            palette = palette,
            modifier = modifier,
        )
        return
    }

    val visibleMatches = if (showAll) filteredMatches else filteredMatches.take(INITIAL_SIMILAR_VERSES_VISIBLE)

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (textFailed) RewayahTextFailedNotice(rewayahShortLabel, palette, onRetry)

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(
                imageVector = BayaanMushafIcons.MirrorWaves,
                contentDescription = null,
                tint = palette.accent,
                modifier = Modifier.size(16.dp),
            )
            Text(
                text = "${strings.get("sheets:similar.similarWording", "SIMILAR WORDING")} (${strings.formatNumber(filteredMatches.size)})",
                fontSize = 10.5.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = if (strings.allowsLetterSpacing) 1.2.sp else 0.sp,
                color = palette.textTertiary,
            )
        }

        visibleMatches.forEach { match ->
            val targetSurah = RustQuranMetadata.surahById(match.matchedVerseKey.surah)
            val surahDisplay = if (strings.isRtl) {
                targetSurah?.nameArabic ?: "سورة ${match.matchedVerseKey.surah}"
            } else {
                targetSurah?.name ?: "Surah ${match.matchedVerseKey.surah}"
            }
            val targetArabic = verseArabicPreviews[match.matchedVerseKey].orEmpty()
            val shownArabic = remember(targetArabic, allahNameColor, findAllahNames) {
                withAllahNames(AnnotatedString(targetArabic), allahNameColor, findAllahNames)
            }

            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(role = Role.Button) { onJumpToVerse(match.matchedVerseKey) }
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = "$surahDisplay · ${hafsVerseRef(strings.localizeDigits(match.matchedVerseKey.asKeyString()), rewayah, strings)}",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.text,
                    )
                    if (targetArabic.isNotBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            QuranText(
                                text = shownArabic,
                                fontFamily = arabicFontFamily,
                                fontSizeSp = 17f,
                                lineHeight = 30.sp,
                                letterSpacing = 0.sp,
                                color = palette.textSecondary,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }
                }
            }
        }

        if (filteredMatches.size > INITIAL_SIMILAR_VERSES_VISIBLE) {
            Surface(
                shape = RoundedCornerShape(10.dp),
                color = palette.pillBackground,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button) { showAll = !showAll },
            ) {
                Box(
                    modifier = Modifier.padding(vertical = 10.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = moreOrLessLabel(
                            expanded = showAll,
                            remaining = filteredMatches.size - INITIAL_SIMILAR_VERSES_VISIBLE,
                            strings = strings,
                        ),
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.text,
                    )
                }
            }
        }
    }
}
