package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.absolutePadding
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.Font as ComposeFont
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.IrabEntry
import com.bayaan.nativeapp.core.model.IrabEntryKind
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.rememberScheherazadeFontFamily
import com.bayaan.nativeapp.ui.theme.RealDensity
import java.io.File
import kotlin.math.roundToInt

private const val LRM = '\u200E'
private val LATIN_CHAR_REGEX = Regex("[A-Za-z]")

@Composable
internal fun WholeVerseIrabList(
    wordStudy: WordStudyBundle?,
    words: List<WbwWord>,
    mushafWords: MushafWords,
    orderedPositions: List<Int>,
    chooseWord: (Int) -> Unit,
    aids: WordReadingAids,
    irabRefs: IrabRefContext,
    strings: BayaanStrings,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    irabFontFamily: FontFamily,
    arabicScale: Float,
    fontScale: Float,
) {
    val irabByPos = remember(wordStudy) {
        wordStudy?.irabWords?.associateBy { it.position }.orEmpty()
    }
    if (words.isEmpty() && irabByPos.isEmpty()) {
        Text(
            text = strings.get("sheets:wordView.noWords", "Word data isn't available for this verse."),
            fontSize = 14.sp,
            color = palette.textTertiary,
        )
    } else {
        orderedPositions.forEach { pos ->
            val wbw = mushafWords.words.firstOrNull { it.position == pos }
            val irab = irabByPos[pos]
            StudyCard(
                palette = palette,
                modifier = Modifier.clickable { chooseWord(pos) },
            ) {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            RealDensity {
                                val size = (studyArabicFontSize(arabicScale) * 0.85f).roundToInt()
                                Text(
                                    text = wbw?.textUthmani ?: wbw?.textIndoPak ?: wordNumberLabel(pos, strings),
                                    fontFamily = arabicFontFamily,
                                    fontSize = size.sp,
                                    lineHeight = (size * 2).sp,
                                    letterSpacing = 0.sp,
                                    color = palette.text,
                                )
                            }
                            Column(
                                horizontalAlignment = Alignment.End,
                                modifier = Modifier
                                    .weight(1f)
                                    .padding(start = 12.dp),
                            ) {
                                val meaning = wbw?.translation?.trim().orEmpty()
                                if (aids.showTranslation && meaning.isNotEmpty()) {
                                    Text(
                                        text = meaning,
                                        fontSize = 13.sp,
                                        color = palette.textSecondary,
                                    )
                                }
                                Text(
                                    text = wordNumberLabel(pos, strings),
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.textTertiary,
                                )
                            }
                        }
                        if (irab != null) {
                            IrabEntryList(irab, irabRefs, palette, irabFontFamily, fontScale)
                        }
                    }
                }
            }
        }
    }
}

/** A word's i'rab entries, then the mark that both analyses agree. */
@Composable
internal fun IrabEntryList(
    word: IrabWord,
    refs: IrabRefContext,
    palette: StudyPalette,
    irabFontFamily: FontFamily,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    word.entries.forEach { entry ->
        IrabEntryLine(
            entry = entry,
            refs = refs,
            palette = palette,
            irabFontFamily = irabFontFamily,
            fontScale = fontScale,
        )
    }
    if (word.agreed) {
        Row(
            modifier = Modifier.padding(top = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            Icon(
                imageVector = Icons.Filled.CheckCircle,
                contentDescription = null,
                tint = palette.accent,
                modifier = Modifier.size(14.dp),
            )
            Text(
                text = strings.get("sheets:irab.agreed", "Confirmed by two independent analyses"),
                fontSize = 11.5.sp,
                letterSpacing = 0.sp,
                color = palette.accent,
            )
        }
    }
}

internal fun irabText(text: String, refs: IrabRefContext): AnnotatedString =
    buildAnnotatedString { appendIrabText(text, refs) }

@Composable
private fun IrabEntryLine(
    entry: IrabEntry,
    refs: IrabRefContext,
    palette: StudyPalette,
    irabFontFamily: FontFamily,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    val label = when (entry.kind) {
        IrabEntryKind.IMPLIED -> strings.get(
            "sheets:irab.implied",
            fallback = if (strings.isRtl) "مقدَّر" else "Implied",
        )
        else -> entry.label.takeIf { it.isNotBlank() }
    }
    val bodyColor = when (entry.kind) {
        IrabEntryKind.IMPLIED -> palette.text.copy(alpha = 0.75f)
        IrabEntryKind.PHRASE -> palette.text.copy(alpha = 0.82f)
        else -> palette.text
    }
    val scaled = fontScale.coerceIn(0.85f, 1.5f)
    val annotated = buildAnnotatedString {
        if (!label.isNullOrBlank()) {
            val sep = if (LATIN_CHAR_REGEX.containsMatchIn(label)) ":$LRM " else ": "
            withStyle(
                SpanStyle(
                    fontWeight = FontWeight.SemiBold,
                    color = palette.accent,
                ),
            ) {
                append(label)
                append(sep)
            }
        }
        appendIrabText(entry.text, refs)
    }

    val phraseRuleColor = palette.accent.copy(alpha = 0.45f)
    val containerModifier = when (entry.kind) {
        IrabEntryKind.PHRASE -> Modifier
            .fillMaxWidth()
            .padding(vertical = 2.dp)
            .drawBehind {
                val ruleWidth = 2.dp.toPx()
                drawRect(
                    color = phraseRuleColor,
                    topLeft = Offset(size.width - ruleWidth, 0f),
                    size = Size(ruleWidth, size.height),
                )
            }
            .absolutePadding(right = 8.dp, top = 3.dp, bottom = 3.dp)
        IrabEntryKind.ALT -> Modifier
            .fillMaxWidth()
            .padding(vertical = 3.dp)
            .background(
                color = palette.accent.copy(alpha = 0.07f),
                shape = RoundedCornerShape(8.dp),
            )
            .padding(horizontal = 8.dp, vertical = 3.dp)
        else -> Modifier
            .fillMaxWidth()
            .padding(vertical = 3.dp)
    }

    Box(modifier = containerModifier) {
        Text(
            text = annotated,
            modifier = Modifier.fillMaxWidth(),
            style = TextStyle(
                fontFamily = irabFontFamily,
                fontSize = (17f * scaled).sp,
                lineHeight = (30f * scaled).sp,
                fontWeight = FontWeight.Normal,
                fontStyle = FontStyle.Normal,
                letterSpacing = 0.sp,
                color = bodyColor,
                textAlign = TextAlign.Right,
                textDirection = TextDirection.Rtl,
            ),
        )
    }
}

/**
 * Loads upright `ScheherazadeNew-Regular` with matching SemiBold/Bold weights for I'rab analysis
 * (`origin/develop` `IrabContent.tsx:35-36,388-408`), falling back to [rememberScheherazadeFontFamily].
 */
@Composable
internal fun rememberIrabScheherazadeFontFamily(): FontFamily {
    val context = LocalContext.current
    val fallback = rememberScheherazadeFontFamily()
    return remember(context, fallback) {
        val appContext = context.applicationContext ?: context
        val fontsDir = File(appContext.filesDir, "bayaan_data/fonts")
        fun loadWeight(candidates: List<String>, weight: FontWeight): ComposeFont? {
            for (filename in candidates) {
                val extracted = File(fontsDir, filename)
                if (extracted.isFile && extracted.length() > 0L) {
                    runCatching { ComposeFont(file = extracted, weight = weight) }.getOrNull()?.let { return it }
                }
                val direct = File(appContext.filesDir, "fonts/$filename")
                if (direct.isFile && direct.length() > 0L) {
                    runCatching { ComposeFont(file = direct, weight = weight) }.getOrNull()?.let { return it }
                }
                runCatching {
                    appContext.assets.open("fonts/$filename").close()
                    ComposeFont(path = "fonts/$filename", assetManager = appContext.assets, weight = weight)
                }.getOrNull()?.let { return it }
            }
            return null
        }
        val loaded = listOfNotNull(
            loadWeight(listOf("ScheherazadeNew-Regular.ttf"), FontWeight.Normal),
            loadWeight(
                listOf("ScheherazadeNew-SemiBold.ttf", "ScheherazadeNew-Bold.ttf"),
                FontWeight.SemiBold,
            ),
            loadWeight(
                listOf("ScheherazadeNew-Bold.ttf", "ScheherazadeNew-SemiBold.ttf"),
                FontWeight.Bold,
            ),
        )
        if (loaded.isNotEmpty()) FontFamily(loaded) else fallback
    }
}
