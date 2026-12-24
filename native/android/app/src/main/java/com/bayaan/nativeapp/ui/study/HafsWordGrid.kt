package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.arabicTextWeight

/**
 * Shared Hafs word-by-word RTL interactive grid matching `origin/develop`
 * (`components/sheets/verse-actions/WordStudyContent.tsx` & `WBWContent.tsx`).
 *
 * - Always flows right-to-left (`LayoutDirection.Rtl`) regardless of UI locale.
 * - [words] carry the mushaf's own text ([rememberMushafWords]), which the DigitalKhatt font is made for.
 * - Colors Arabic glyphs strictly via Rust Tajweed spans (`analyzeTextTajweedSpans` /
 *   `getWordTajweedSpans`, strictly Hafs-only — zero Kotlin regex rules).
 * - Never triggers word audio for non-word stop / verse-end markers.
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
    val wordFontSp = 22f * fontScale.coerceIn(0.75f, 1.8f)
    val effectiveTajweed = tajweedEnabled && rewayah == RewayahId.HAFS

    // Arabic Quranic words always flow right-to-left regardless of UI app locale.
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        FlowRow(
            modifier = modifier.fillMaxWidth(),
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
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        GridArabicText(
                            text = formattedWord,
                            fontFamily = arabicFontFamily,
                            fontSizeSp = wordFontSp,
                            color = palette.text,
                            fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                            textWeight = textWeight,
                        )

                        if (showTransliteration && !isMarker && !word.transliteration.isNullOrBlank()) {
                            Text(
                                text = word.transliteration,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Medium,
                                color = palette.textSecondary,
                            )
                        }

                        if (showTranslation && !isMarker && word.translation.isNotBlank()) {
                            val glossDir = if (language.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr
                            CompositionLocalProvider(LocalLayoutDirection provides glossDir) {
                                Text(
                                    text = word.translation.trim(),
                                    fontSize = 12.sp,
                                    color = palette.textSecondary.copy(alpha = 0.85f),
                                    letterSpacing = if (language.allowsLetterSpacing) 0.15.sp else 0.sp,
                                    textAlign = TextAlign.Center,
                                )
                            }
                        }
                    }
                }
            }
            if (!endMarker.isNullOrBlank()) {
                Box(modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp)) {
                    GridArabicText(
                        text = AnnotatedString(endMarker),
                        fontFamily = arabicFontFamily,
                        fontSizeSp = wordFontSp,
                        color = palette.text,
                        fontWeight = FontWeight.Normal,
                        textWeight = textWeight,
                    )
                }
            }
        }
    }
}

@Composable
private fun GridArabicText(
    text: AnnotatedString,
    fontFamily: FontFamily,
    fontSizeSp: Float,
    color: Color,
    fontWeight: FontWeight,
    textWeight: MushafTextWeight,
) {
    var layout by remember { mutableStateOf<TextLayoutResult?>(null) }
    Text(
        text = text,
        style = digitalKhattTightTextStyle(
            fontFamily = fontFamily,
            fontSizeSp = fontSizeSp,
            color = color,
            fontWeight = fontWeight,
        ),
        onTextLayout = { layout = it },
        modifier = Modifier
            .trimDigitalKhattVerticalPadding(fontSizeSp = fontSizeSp, ascentEm = 0.86f, descentEm = 0.34f)
            .arabicTextWeight(textWeight, fontSizeSp) { layout },
    )
}
