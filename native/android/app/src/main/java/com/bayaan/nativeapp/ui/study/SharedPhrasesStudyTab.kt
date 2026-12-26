package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.mushaf.QuranText

private const val INITIAL_PHRASE_MATCHES_VISIBLE = 10
private const val PHRASE_FONT_SIZE_SP = 18f

/** The font's own line, as RN draws it. */
private val PHRASE_LINE_HEIGHT = 2.2.em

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

    Column(modifier = modifier.fillMaxWidth()) {
        if (textFailed) {
            RewayahTextFailedNotice(rewayahShortLabel, palette, onRetry)
            Spacer(modifier = Modifier.height(12.dp))
        }

        Text(
            text = strings.get("sheets:similar.sharedPhrases", "SHARED PHRASES"),
            fontSize = 10.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = if (strings.allowsLetterSpacing) 1.1.sp else 0.sp,
            color = palette.textTertiary,
            modifier = Modifier
                .padding(start = 2.dp, bottom = 6.dp)
                .heightIn(min = 15.dp),
        )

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

            StudyCard(palette = palette, modifier = Modifier.padding(bottom = 10.dp)) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                ) {
                    if (phraseText.isNotBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            QuranText(
                                text = shownPhrase,
                                fontFamily = arabicFontFamily,
                                fontSizeSp = PHRASE_FONT_SIZE_SP,
                                lineHeight = PHRASE_LINE_HEIGHT,
                                letterSpacing = 0.sp,
                                color = palette.text,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(bottom = 8.dp),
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
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.textTertiary,
                        modifier = Modifier
                            .padding(bottom = 6.dp)
                            .heightIn(min = 16.dp),
                    )

                    visibleMatches.forEach { match ->
                        val expandKey = "${group.phraseId}:${match.matchedVerseKey.asKeyString()}"
                        val isOpen = expandKey in expandedVerses
                        val targetSurah = RustQuranMetadata.surahById(match.matchedVerseKey.surah)
                        val surahName = if (strings.isRtl) {
                            targetSurah?.nameArabic ?: "سورة ${match.matchedVerseKey.surah}"
                        } else {
                            targetSurah?.name ?: "Surah ${match.matchedVerseKey.surah}"
                        }
                        val previewArabic = verseArabicPreviews[match.matchedVerseKey].orEmpty()

                        PhraseMatchRow(
                            reference = hafsVerseRef(
                                strings.localizeDigits(match.matchedVerseKey.asKeyString()),
                                rewayah,
                                strings,
                            ),
                            surahName = surahName,
                            isOpen = isOpen,
                            palette = palette,
                            onClick = {
                                expandedVerses = if (isOpen) {
                                    expandedVerses - expandKey
                                } else {
                                    val isUncoloured = rewayah == RewayahId.HAFS &&
                                        match.matchedVerseKey !in previewTajweed
                                    if (previewArabic.isBlank() || isUncoloured) {
                                        onRequestPreview(match.matchedVerseKey)
                                    }
                                    expandedVerses + expandKey
                                }
                            },
                        )

                        if (isOpen) {
                            Column(modifier = Modifier.padding(horizontal = 4.dp)) {
                                HorizontalDivider(color = palette.previewBorder)
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(start = 8.dp, end = 8.dp, bottom = 10.dp),
                                ) {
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
                                                fontSizeSp = PHRASE_FONT_SIZE_SP,
                                                lineHeight = PHRASE_LINE_HEIGHT,
                                                letterSpacing = 0.sp,
                                                color = palette.text,
                                                modifier = Modifier
                                                    .fillMaxWidth()
                                                    .padding(vertical = 8.dp),
                                            )
                                        }
                                    }
                                    GoToVerseLink(
                                        palette = palette,
                                        onClick = { onJumpToVerse(match.matchedVerseKey) },
                                        modifier = Modifier.align(Alignment.End),
                                    )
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
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = palette.textTertiary,
                            textAlign = TextAlign.Center,
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable(role = Role.Button) {
                                    expandedPhrases = if (showAllMatches) {
                                        expandedPhrases - group.phraseId
                                    } else {
                                        expandedPhrases + group.phraseId
                                    }
                                }
                                .padding(top = 4.dp)
                                .heightIn(min = 18.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun PhraseMatchRow(
    reference: String,
    surahName: String,
    isOpen: Boolean,
    palette: StudyPalette,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 4.dp, vertical = 8.dp)
            .heightIn(min = 20.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = if (isOpen) BayaanMushafIcons.ChevronUp else BayaanMushafIcons.ChevronDown,
            contentDescription = null,
            tint = palette.textSecondary,
            modifier = Modifier.size(14.dp),
        )
        Text(
            text = reference,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.text,
            modifier = Modifier
                .padding(start = 6.dp)
                .widthIn(min = 50.dp),
        )
        Text(
            text = surahName,
            fontSize = 12.sp,
            color = palette.textSecondary.copy(alpha = 0.7f),
            modifier = Modifier.padding(start = 8.dp),
        )
    }
}

@Composable
private fun GoToVerseLink(palette: StudyPalette, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = modifier
            .clip(RoundedCornerShape(6.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = strings.get("sheets:similar.goToVerse", "Go to verse"),
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.text,
        )
        Icon(
            imageVector = Icons.AutoMirrored.Filled.ArrowForward,
            contentDescription = null,
            tint = palette.text,
            modifier = Modifier.size(14.dp),
        )
    }
}
