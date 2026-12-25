package com.bayaan.nativeapp.ui.adhkar

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiAdhkarArabicSegment
import com.bayaan.core.ffi.FfiAdhkarSegmentKind
import com.bayaan.core.ffi.FfiAdhkarTranslationSegment
import com.bayaan.core.ffi.FfiAdhkarTranslationSegmentKind
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Provides the off-main [AdhkarQuranPassagesCache] populated by [AdhkarStore] so [AdhkarArabicText]
 * never performs SQLite `mushaf` reads on the Main thread during `LazyColumn` scroll composition.
 */
internal val LocalAdhkarQuranPassagesCache = staticCompositionLocalOf<AdhkarQuranPassagesCache?> { null }

// ── 8. Segmented Arabic & Quran Passage Text (`AdhkarArabicText.tsx`) ─────────

internal sealed interface AdhkarArabicBlock {
    data class TextBlock(val segments: List<FfiAdhkarArabicSegment>) : AdhkarArabicBlock
    data class QuranBlock(val segment: FfiAdhkarArabicSegment, val quranText: String) : AdhkarArabicBlock
}

/**
 * Partitions Rust `adhkarParseArabicSegments` output into flowing prose blocks and standalone
 * Quran passage blocks (matching `develop-ref/components/adhkar/AdhkarArabicText.tsx:42-59`).
 */
internal fun buildAdhkarArabicBlocks(
    segments: List<FfiAdhkarArabicSegment>,
    resolvedTexts: List<String>,
): List<AdhkarArabicBlock> {
    val blocks = mutableListOf<AdhkarArabicBlock>()
    for (segment in segments) {
        val qIdx = segment.quranIndex?.toInt()
        val quranText = if (qIdx != null && qIdx in resolvedTexts.indices) {
            resolvedTexts[qIdx].takeIf { it.isNotBlank() }
        } else {
            null
        }
        if (quranText != null) {
            blocks += AdhkarArabicBlock.QuranBlock(segment = segment, quranText = quranText)
            continue
        }
        val last = blocks.lastOrNull()
        if (last is AdhkarArabicBlock.TextBlock) {
            blocks[blocks.lastIndex] = AdhkarArabicBlock.TextBlock(last.segments + segment)
        } else {
            blocks += AdhkarArabicBlock.TextBlock(listOf(segment))
        }
    }
    return blocks
}

/** Joins consecutive Arabic prose segments with a single space (`AdhkarArabicText.tsx:104`). */
internal fun joinArabicTextBlockSegments(segments: List<FfiAdhkarArabicSegment>): String =
    buildString {
        segments.forEachIndexed { index, segment ->
            if (index > 0) append(' ')
            append(segment.text)
        }
    }

/**
 * Renders Adhkar Arabic prose via Rust `adhkarResolvedQuranPassages` + `adhkarParseArabicSegments`:
 * - Standard prose uses bundled `ScheherazadeNew-Regular.ttf` with `' '` between adjacent segments
 * - Quranic passages (`quranIndex != null`) render as separate blocks in bundled Hafs
 *   `DigitalKhattQuranicV1.otf` with `(fontSizeSp * 0.40f).dp` vertical spacing (`AdhkarArabicText.tsx:118`)
 * - Narration segments render at `0.80x` in `textSecondary`
 * - Addition segments render at `0.75` alpha
 * - Physically right-aligned in both LTR and RTL locales (`DhikrReader.tsx:291-294`).
 */
@Composable
fun AdhkarArabicText(
    dhikrId: String,
    arabic: String,
    fontSizeSp: Float,
    backend: AdhkarBackend,
    assetsRootDir: File?,
    modifier: Modifier = Modifier,
    textAlign: TextAlign = TextAlign.Right,
    lineHeightMultiplier: Float = 1.8f,
    maxLines: Int = Int.MAX_VALUE,
    overflow: TextOverflow = TextOverflow.Clip,
) {
    val context = LocalContext.current
    val colors = Bayaan.colors
    val scheherazade = remember(context, assetsRootDir) {
        AdhkarAssets.scheherazadeFontFamily(context, assetsRootDir)
    }
    val digitalKhatt = remember(context, assetsRootDir) {
        AdhkarAssets.digitalKhattFontFamily(context, assetsRootDir)
    }

    val passagesCache = LocalAdhkarQuranPassagesCache.current
    val hasCachedPassages = remember(dhikrId, passagesCache) {
        passagesCache?.contains(dhikrId) == true
    }
    val initialPassages = remember(dhikrId, passagesCache, hasCachedPassages) {
        if (hasCachedPassages) passagesCache?.get(dhikrId) else null
    }
    val passages by produceState(
        initialValue = initialPassages,
        key1 = dhikrId,
        key2 = backend,
        key3 = hasCachedPassages,
    ) {
        if (hasCachedPassages) {
            value = initialPassages
        } else {
            val fetched = withContext(Dispatchers.IO) {
                runCatching { backend.resolvedQuranPassages(dhikrId) }.getOrNull()
            }
            passagesCache?.put(dhikrId, fetched)
            value = fetched
        }
    }

    val blocks = remember(dhikrId, arabic, backend, passages) {
        val ranges = passages?.ranges.orEmpty()
        val resolvedTexts = passages?.resolvedTexts.orEmpty()
        val segments = runCatching { backend.parseArabicSegments(arabic, ranges) }.getOrNull().orEmpty()
        if (segments.isEmpty()) {
            emptyList()
        } else {
            buildAdhkarArabicBlocks(segments, resolvedTexts)
        }
    }

    fun buildTextAnnotated(segments: List<FfiAdhkarArabicSegment>): AnnotatedString = buildAnnotatedString {
        segments.forEachIndexed { index, segment ->
            val style = when (segment.kind) {
                FfiAdhkarSegmentKind.NARRATION -> SpanStyle(
                    fontFamily = scheherazade,
                    fontSize = (fontSizeSp * 0.80f).sp,
                    color = colors.textSecondary,
                )
                FfiAdhkarSegmentKind.ADDITION -> SpanStyle(
                    fontFamily = scheherazade,
                    fontSize = fontSizeSp.sp,
                    color = colors.text.copy(alpha = 0.75f),
                )
                FfiAdhkarSegmentKind.DHIKR -> SpanStyle(
                    fontFamily = scheherazade,
                    fontSize = fontSizeSp.sp,
                    color = colors.text,
                )
            }
            withStyle(style) {
                if (index > 0) append(' ')
                append(segment.text)
            }
        }
    }

    val baseProseStyle = TextStyle(
        fontFamily = scheherazade,
        fontSize = fontSizeSp.sp,
        lineHeight = (fontSizeSp * lineHeightMultiplier).sp,
        color = colors.text,
        textAlign = textAlign,
        textDirection = TextDirection.Rtl,
    )

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        if (blocks.isEmpty()) {
            Text(
                text = arabic,
                style = baseProseStyle,
                maxLines = maxLines,
                overflow = overflow,
                modifier = modifier.fillMaxWidth(),
            )
        } else if (blocks.all { it is AdhkarArabicBlock.TextBlock }) {
            val allSegments = remember(blocks) {
                blocks.flatMap { (it as AdhkarArabicBlock.TextBlock).segments }
            }
            val annotated = remember(allSegments, fontSizeSp, colors.text, colors.textSecondary, scheherazade) {
                buildTextAnnotated(allSegments)
            }
            Text(
                text = annotated,
                style = baseProseStyle,
                maxLines = maxLines,
                overflow = overflow,
                modifier = modifier.fillMaxWidth(),
            )
        } else {
            Column(
                modifier = modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy((fontSizeSp * 0.40f).dp),
            ) {
                for (block in blocks) {
                    when (block) {
                        is AdhkarArabicBlock.TextBlock -> {
                            val annotated = remember(
                                block.segments,
                                fontSizeSp,
                                colors.text,
                                colors.textSecondary,
                                scheherazade,
                            ) {
                                buildTextAnnotated(block.segments)
                            }
                            Text(
                                text = annotated,
                                style = baseProseStyle,
                                maxLines = maxLines,
                                overflow = overflow,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                        is AdhkarArabicBlock.QuranBlock -> {
                            val quranSize = if (block.segment.kind == FfiAdhkarSegmentKind.NARRATION) {
                                fontSizeSp * 0.80f
                            } else {
                                fontSizeSp
                            }
                            val quranColor = when (block.segment.kind) {
                                FfiAdhkarSegmentKind.NARRATION -> colors.textSecondary
                                FfiAdhkarSegmentKind.ADDITION -> colors.text.copy(alpha = 0.75f)
                                FfiAdhkarSegmentKind.DHIKR -> colors.text
                            }
                            Text(
                                text = block.quranText,
                                style = TextStyle(
                                    fontFamily = digitalKhatt,
                                    fontSize = quranSize.sp,
                                    lineHeight = (quranSize * lineHeightMultiplier).sp,
                                    color = quranColor,
                                    textAlign = textAlign,
                                    textDirection = TextDirection.Rtl,
                                ),
                                maxLines = maxLines,
                                overflow = overflow,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }
                }
            }
        }
    }
}

// ── 9. Segmented Translation & Transliteration Text (`AdhkarLatinText.tsx`) ───

enum class AdhkarLatinVariant { TRANSLATION, TRANSLITERATION }

/** Exact separator rule matching `develop-ref/components/adhkar/AdhkarLatinText.tsx:64-66`. */
internal fun adhkarTranslationSeparator(
    kind: FfiAdhkarTranslationSegmentKind,
    segmentText: String,
): String {
    val isPureDigits = segmentText.isNotEmpty() && segmentText.all { it in '0'..'9' }
    return if (kind == FfiAdhkarTranslationSegmentKind.REFERENCE && !isPureDigits) "\n" else " "
}

/** Joins Rust `adhkarSegmentTranslation` output with exact `' '` / `'\n'` separators. */
internal fun joinAdhkarTranslationSegments(segments: List<FfiAdhkarTranslationSegment>): String =
    buildString {
        segments.forEachIndexed { index, seg ->
            if (index > 0) append(adhkarTranslationSeparator(seg.kind, seg.text))
            append(seg.text)
        }
    }

/** Joins Rust `adhkarParseArabicSegments` transliteration output with `' '` separators. */
internal fun joinAdhkarTransliterationSegments(segments: List<FfiAdhkarArabicSegment>): String =
    buildString {
        segments.forEachIndexed { index, seg ->
            if (index > 0) append(' ')
            append(seg.text)
        }
    }

@Composable
fun AdhkarLatinText(
    text: String,
    variant: AdhkarLatinVariant,
    fontSizeSp: Float,
    color: Color,
    backend: AdhkarBackend,
    modifier: Modifier = Modifier,
    textAlign: TextAlign = TextAlign.Start,
    lineHeightSp: Float = fontSizeSp * 1.55f,
    fontStyle: FontStyle = if (variant == AdhkarLatinVariant.TRANSLITERATION) {
        FontStyle.Italic
    } else {
        FontStyle.Normal
    },
) {
    val baseFontFamily = Bayaan.type.family
    val mutedColor = remember(color) { color.copy(alpha = (color.alpha * 0.70f).coerceIn(0f, 1f)) }
    val additionColor = remember(color) { color.copy(alpha = (color.alpha * 0.75f).coerceIn(0f, 1f)) }

    val annotated = remember(text, variant, fontSizeSp, color, mutedColor, additionColor, baseFontFamily) {
        buildAnnotatedString {
            when (variant) {
                AdhkarLatinVariant.TRANSLATION -> {
                    val segments = runCatching { backend.segmentTranslation(text) }.getOrNull()
                    if (segments.isNullOrEmpty()) {
                        append(text)
                    } else {
                        segments.forEachIndexed { index, seg ->
                            val prefix = if (index > 0) adhkarTranslationSeparator(seg.kind, seg.text) else ""
                            when (seg.kind) {
                                FfiAdhkarTranslationSegmentKind.NARRATION -> {
                                    withStyle(
                                        SpanStyle(
                                            fontSize = (fontSizeSp * 0.85f).sp,
                                            color = mutedColor,
                                        ),
                                    ) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                                FfiAdhkarTranslationSegmentKind.REFERENCE -> {
                                    withStyle(
                                        SpanStyle(
                                            fontSize = (fontSizeSp * 0.75f).sp,
                                            color = mutedColor,
                                        ),
                                    ) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                                FfiAdhkarTranslationSegmentKind.DHIKR -> {
                                    withStyle(SpanStyle(color = color)) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                            }
                        }
                    }
                }
                AdhkarLatinVariant.TRANSLITERATION -> {
                    val segments = runCatching { backend.parseArabicSegments(text, emptyList()) }.getOrNull()
                    if (segments.isNullOrEmpty()) {
                        append(text)
                    } else {
                        segments.forEachIndexed { index, seg ->
                            val prefix = if (index > 0) " " else ""
                            when (seg.kind) {
                                FfiAdhkarSegmentKind.NARRATION -> {
                                    withStyle(
                                        SpanStyle(
                                            fontSize = (fontSizeSp * 0.85f).sp,
                                            color = mutedColor,
                                        ),
                                    ) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                                FfiAdhkarSegmentKind.ADDITION -> {
                                    withStyle(SpanStyle(color = additionColor)) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                                FfiAdhkarSegmentKind.DHIKR -> {
                                    withStyle(SpanStyle(color = color)) {
                                        append(prefix)
                                        append(seg.text)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Text(
        text = annotated,
        style = Bayaan.type.style(
            size = fontSizeSp,
            weight = FontWeight.Normal,
            lineHeight = lineHeightSp,
        ).copy(fontStyle = fontStyle)
            .withContentDirection(textAlign, LocalLayoutDirection.current),
        color = color,
        modifier = modifier.fillMaxWidth(),
    )
}

/**
 * The text takes its base direction from its own first letter, not from the layout, so an English
 * sentence keeps its punctuation in place in the Arabic UI (`DhikrReader.tsx`). [textAlign] Start
 * stays on the side where the layout starts.
 */
internal fun TextStyle.withContentDirection(textAlign: TextAlign, layoutDirection: LayoutDirection): TextStyle =
    copy(
        textDirection = TextDirection.Content,
        textAlign = when {
            textAlign != TextAlign.Start -> textAlign
            layoutDirection == LayoutDirection.Rtl -> TextAlign.Right
            else -> TextAlign.Left
        },
    )
