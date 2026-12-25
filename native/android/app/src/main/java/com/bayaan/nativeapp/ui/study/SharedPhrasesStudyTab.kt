package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.HorizontalDivider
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
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.mushaf.QuranText

private const val INITIAL_PHRASE_MATCHES_VISIBLE = 10

// ═════════════════════════════════════════════════════════════════════════════
// 5. SHARED PHRASES ('phrases' / Mutashabihat — NEVER merged with 'similar'!)
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun SharedPhrasesStudyTab(
    sourceVerseKey: VerseKey,
    phraseTexts: Map<Long, String>,
    phraseGroups: List<SharedPhraseGroup>,
    verseArabicPreviews: Map<VerseKey, String>,
    previewTajweed: Map<VerseKey, TajweedSpanSet>,
    rewayah: RewayahId,
    tajweedEnabled: Boolean,
    palette: StudyPalette,
    isLoading: Boolean = false,
    rewayahShortLabel: String = rewayah.displayName,
    textFailed: Boolean = false,
    script: MushafScript = MushafScript.MADANI_1421,
    allahNameColor: Color? = null,
    findAllahNames: (String) -> List<IntRange> = { emptyList() },
    onRetry: () -> Unit = {},
    onRequestPreview: (VerseKey) -> Unit = {},
    onJumpToVerse: (VerseKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberStudyArabicFontFamily(script)
    val nonEmptyGroups = remember(phraseGroups, sourceVerseKey) {
        phraseGroups.filter { g -> g.matches.any { it.matchedVerseKey != sourceVerseKey } }
    }
    var expandedPhrases by remember(sourceVerseKey) { mutableStateOf<Set<Long>>(emptySet()) }
    var expandedVerses by remember(sourceVerseKey) { mutableStateOf<Set<String>>(emptySet()) }

    if (isLoading && nonEmptyGroups.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (nonEmptyGroups.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:verseActions.sharedPhrases", "Shared Phrases"),
            message = strings.get("sheets:similar.empty", "No shared phrases found for this ayah."),
            palette = palette,
            modifier = modifier,
        )
        return
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (textFailed) RewayahTextFailedNotice(rewayahShortLabel, palette, onRetry)

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(
                imageVector = BayaanMushafIcons.ChainLinks,
                contentDescription = null,
                tint = palette.accent,
                modifier = Modifier.size(16.dp),
            )
            Text(
                text = strings.get("sheets:similar.sharedPhrases", "SHARED PHRASES"),
                fontSize = 10.5.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = if (strings.allowsLetterSpacing) 1.2.sp else 0.sp,
                color = palette.textTertiary,
            )
        }

        nonEmptyGroups.forEach { group ->
            val otherMatches = remember(group, sourceVerseKey) {
                group.matches.filter { it.matchedVerseKey != sourceVerseKey }
            }
            val phraseText = phraseTexts[group.phraseId].orEmpty()
            val shownPhrase = remember(phraseText, allahNameColor, findAllahNames) {
                withAllahNames(AnnotatedString(phraseText), allahNameColor, findAllahNames)
            }
            val showAllMatches = group.phraseId in expandedPhrases
            val visibleMatches = if (showAllMatches) {
                otherMatches
            } else {
                otherMatches.take(INITIAL_PHRASE_MATCHES_VISIBLE)
            }

            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (phraseText.isNotBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            QuranText(
                                text = shownPhrase,
                                fontFamily = arabicFontFamily,
                                fontSizeSp = 19f,
                                lineHeight = 32.sp,
                                fontWeight = FontWeight.SemiBold,
                                letterSpacing = 0.sp,
                                color = palette.text,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }

                    Text(
                        text = strings.plural(
                            "sheets:similar.foundIn",
                            count = group.totalOccurrences.toLong(),
                            params = mapOf("count" to strings.formatNumber(group.totalOccurrences)),
                            fallback = "Found in ${group.totalOccurrences} verses",
                        ),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.accent,
                    )

                    visibleMatches.forEachIndexed { idx, match ->
                        if (idx > 0) HorizontalDivider(color = palette.rowDivider)
                        val expandKey = "${group.phraseId}:${match.matchedVerseKey.asKeyString()}"
                        val isOpen = expandKey in expandedVerses
                        val targetSurah = RustQuranMetadata.surahById(match.matchedVerseKey.surah)
                        val surahName = if (strings.isRtl) {
                            targetSurah?.nameArabic ?: "سورة ${match.matchedVerseKey.surah}"
                        } else {
                            targetSurah?.name ?: "Surah ${match.matchedVerseKey.surah}"
                        }
                        val previewArabic = verseArabicPreviews[match.matchedVerseKey].orEmpty()

                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable(role = Role.Button) {
                                        expandedVerses = if (isOpen) {
                                            expandedVerses - expandKey
                                        } else {
                                            val isUncoloured = rewayah == RewayahId.HAFS && match.matchedVerseKey !in previewTajweed
                                            if (previewArabic.isBlank() || isUncoloured) {
                                                onRequestPreview(match.matchedVerseKey)
                                            }
                                            expandedVerses + expandKey
                                        }
                                    }
                                    .padding(vertical = 4.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    modifier = Modifier.weight(1f),
                                ) {
                                    Icon(
                                        imageVector = if (isOpen) {
                                            Icons.Filled.KeyboardArrowUp
                                        } else {
                                            Icons.Filled.KeyboardArrowDown
                                        },
                                        contentDescription = null,
                                        tint = palette.textSecondary,
                                        modifier = Modifier.size(16.dp),
                                    )
                                    Text(
                                        text = hafsVerseRef(
                                            strings.localizeDigits(match.matchedVerseKey.asKeyString()),
                                            rewayah,
                                            strings,
                                        ),
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = palette.accent,
                                    )
                                    Text(
                                        text = surahName,
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = palette.text,
                                    )
                                }
                            }

                            if (isOpen) {
                                if (previewArabic.isNotBlank()) {
                                    val spans = previewTajweed[match.matchedVerseKey]
                                        ?.forTheme(palette.isDark)
                                        .orEmpty()
                                    val formatted = remember(
                                        previewArabic,
                                        spans,
                                        tajweedEnabled,
                                        rewayah,
                                        palette.text,
                                        allahNameColor,
                                        findAllahNames,
                                    ) {
                                        withAllahNames(
                                            RustTajweedFormatter.applySpans(
                                                text = previewArabic,
                                                spans = spans,
                                                defaultColor = palette.text,
                                                tajweedEnabled = tajweedEnabled,
                                                rewayah = rewayah,
                                            ),
                                            allahNameColor,
                                            findAllahNames,
                                        )
                                    }
                                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                                        QuranText(
                                            text = formatted,
                                            fontFamily = arabicFontFamily,
                                            fontSizeSp = 18f,
                                            lineHeight = 31.sp,
                                            letterSpacing = 0.sp,
                                            color = palette.text,
                                            modifier = Modifier.fillMaxWidth(),
                                        )
                                    }
                                }
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.End,
                                ) {
                                    Surface(
                                        shape = RoundedCornerShape(8.dp),
                                        color = palette.accent.copy(alpha = 0.14f),
                                        modifier = Modifier.clickable(role = Role.Button) {
                                            onJumpToVerse(match.matchedVerseKey)
                                        },
                                    ) {
                                        Row(
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                        ) {
                                            Text(
                                                text = strings.get("sheets:similar.goToVerse", "Go to verse"),
                                                fontSize = 12.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = palette.accent,
                                            )
                                            Icon(
                                                imageVector = Icons.AutoMirrored.Filled.ArrowForward,
                                                contentDescription = null,
                                                tint = palette.accent,
                                                modifier = Modifier.size(13.dp),
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if (otherMatches.size > INITIAL_PHRASE_MATCHES_VISIBLE) {
                        Text(
                            text = moreOrLessLabel(
                                expanded = showAllMatches,
                                remaining = otherMatches.size - INITIAL_PHRASE_MATCHES_VISIBLE,
                                strings = strings,
                            ),
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.accent,
                            modifier = Modifier
                                .clickable(role = Role.Button) {
                                    expandedPhrases = if (showAllMatches) {
                                        expandedPhrases - group.phraseId
                                    } else {
                                        expandedPhrases + group.phraseId
                                    }
                                }
                                .padding(vertical = 4.dp),
                        )
                    }
                }
            }
        }
    }
}
