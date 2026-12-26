package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.QuranText
import com.bayaan.nativeapp.ui.settings.arabicScaleToLevel
import com.bayaan.nativeapp.ui.settings.mushafActualFontSizeSp
import com.bayaan.nativeapp.ui.theme.verticalDp

/**
 * Shared Hafs word-by-word RTL interactive grid matching `origin/develop`
 * (`components/sheets/verse-actions/WordStudyContent.tsx` & `WBWContent.tsx`).
 *
 * - Always flows right-to-left (`LayoutDirection.Rtl`) regardless of UI locale.
 * - [words] carry the mushaf's own text ([rememberMushafWords]), which the DigitalKhatt font is made for.
 * - Colors Arabic glyphs strictly via Rust Tajweed spans (`analyzeTextTajweedSpans` /
 *   `getWordTajweedSpans`, strictly Hafs-only — zero Kotlin regex rules).
 * - Never triggers word audio for non-word stop / verse-end markers.
 * - Sizes and gaps are those of `WBWVerseView.tsx`: a line under each word, 16dp between words.
 */
@OptIn(ExperimentalFoundationApi::class, ExperimentalLayoutApi::class)
@Composable
fun HafsWordGrid(
    words: List<WbwWord>,
    selectedWordPosition: Int?,
    palette: StudyPalette,
    language: LanguageCode,
    onWordPress: (WbwWord) -> Unit,
    modifier: Modifier = Modifier,
    rewayah: RewayahId = RewayahId.HAFS,
    showTranslation: Boolean = false,
    showTransliteration: Boolean = false,
    tajweedEnabled: Boolean = true,
    fontScale: Float = 1.0f,
    annotatedPositions: Set<Int> = emptySet(),
    tajweedSpansProvider: ((WbwWord) -> List<TajweedColorSpan>)? = null,
    allahNameColor: Color? = null,
    /** The DigitalKhatt edition the words are drawn in ([studyArabicScript] for Hafs). */
    script: MushafScript = MushafScript.MADANI_1421,
    textWeight: MushafTextWeight = MushafTextWeight.NORMAL,
    /** The verse's own marker, drawn after the last word. */
    endMarker: String? = null,
    onWordLongPress: ((WbwWord) -> Unit)? = null,
) {
    val arabicFontFamily = rememberStudyArabicFontFamily(script)
    val wordFontSp = studyArabicFontSize(fontScale)
    val effectiveTajweed = tajweedEnabled && rewayah == RewayahId.HAFS

    // Arabic Quranic words always flow right-to-left regardless of UI app locale.
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        FlowRow(
            modifier = modifier.fillMaxWidth(),
            // With each word's 4dp of highlight on both sides, 16dp apart.
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            words.forEach { word ->
                val isSelected = selectedWordPosition == word.position
                val hasStudyNote = word.position in annotatedPositions
                val arabicText = word.textUthmani ?: word.textIndoPak.orEmpty()
                val isMarker = WbwAudioResolver.isVerseEndOrNonWordMarker(arabicText)

                val providedSpans = tajweedSpansProvider?.invoke(word)

                val formattedWord = remember(
                    arabicText,
                    providedSpans,
                    effectiveTajweed,
                    palette.text,
                    palette.isDark,
                    word.verseKey,
                    word.position,
                    allahNameColor,
                ) {
                    val spans = if (effectiveTajweed && !isMarker) {
                        providedSpans
                            ?: RustTajweedFormatter.analyzeText(
                                text = arabicText,
                                isDarkMode = palette.isDark,
                                tajweedEnabled = true,
                                rewayah = RewayahId.HAFS,
                            )
                    } else {
                        emptyList()
                    }
                    val formatted = RustTajweedFormatter.applySpans(
                        text = arabicText,
                        spans = spans,
                        defaultColor = palette.text,
                        tajweedEnabled = effectiveTajweed,
                        rewayah = rewayah,
                    )
                    withAllahNameColor(formatted, allahNameColor)
                }

                Box(
                    modifier = Modifier
                        .background(
                            color = if (isSelected) {
                                palette.text.copy(alpha = 0.08f)
                            } else {
                                Color.Transparent
                            },
                            shape = RoundedCornerShape(6.dp),
                        )
                        .semantics {
                            selected = isSelected
                            contentDescription = buildString {
                                append(arabicText)
                                if (showTranslation && word.translation.isNotBlank()) {
                                    append(", ")
                                    append(word.translation)
                                }
                            }
                        }
                        .combinedClickable(
                            enabled = !isMarker,
                            role = Role.Button,
                            onLongClick = onWordLongPress?.let { open -> { open(word) } },
                            onClick = { onWordPress(word) },
                        )
                        .padding(4.dp),
                ) {
                    Column(
                        modifier = Modifier
                            .widthIn(min = 36.dp)
                            .width(IntrinsicSize.Max),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        GridArabicText(
                            text = formattedWord,
                            fontFamily = arabicFontFamily,
                            fontSizeSp = wordFontSp,
                            color = palette.text,
                            textWeight = textWeight,
                        )

                        if (!isMarker) {
                            HorizontalDivider(
                                thickness = Dp.Hairline,
                                color = palette.text.copy(alpha = 0.06f),
                                modifier = Modifier
                                    .padding(vertical = verticalDp(4f))
                                    .fillMaxWidth(0.8f),
                            )
                        }

                        if (showTransliteration && !isMarker && !word.transliteration.isNullOrBlank()) {
                            Text(
                                text = word.transliteration,
                                fontSize = 10.5.sp,
                                lineHeight = 14.sp,
                                fontStyle = FontStyle.Italic,
                                letterSpacing = 0.sp,
                                color = palette.textSecondary.copy(alpha = 0.5f),
                                textAlign = TextAlign.Center,
                            )
                        }

                        if (showTranslation && !isMarker && word.translation.isNotBlank()) {
                            val glossDir = if (language.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr
                            CompositionLocalProvider(LocalLayoutDirection provides glossDir) {
                                Text(
                                    text = word.translation.trim(),
                                    fontSize = 11.sp,
                                    lineHeight = 14.sp,
                                    letterSpacing = 0.sp,
                                    color = palette.text.copy(alpha = 0.7f),
                                    textAlign = TextAlign.Center,
                                )
                            }
                        }
                    }
                }
            }
            if (!endMarker.isNullOrBlank()) {
                Box(modifier = Modifier.padding(4.dp)) {
                    GridArabicText(
                        text = AnnotatedString(endMarker),
                        fontFamily = arabicFontFamily,
                        fontSizeSp = wordFontSp,
                        color = palette.text,
                        textWeight = textWeight,
                    )
                }
            }
        }
    }
}

/** The reader's Arabic size as RN counts it: level 5 of 10, a scale of 1, is 26 (`getActualFontSize`). */
internal fun studyArabicFontSize(scale: Float): Float = mushafActualFontSizeSp(arabicScaleToLevel(scale))

/** A word on the font's whole line, as tall as Skia draws it in `WBWVerseView.tsx`. */
@Composable
private fun GridArabicText(
    text: AnnotatedString,
    fontFamily: FontFamily,
    fontSizeSp: Float,
    color: Color,
    textWeight: MushafTextWeight,
) {
    QuranText(
        text = text,
        color = color,
        fontSizeSp = fontSizeSp,
        textWeight = textWeight,
        style = digitalKhattTightTextStyle(
            fontFamily = fontFamily,
            fontSizeSp = fontSizeSp,
            color = color,
        ),
    )
}
