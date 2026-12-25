package com.bayaan.nativeapp.ui.search

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.arabicTextWeight
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Exact `origin/develop` `VerseHitRow.tsx` (`VISUAL_SPEC_M5_M6_M7.json:488-506`):
 * - Verse reference (`14sp SemiBold`, `reader:verseLabel`), optional match count badge
 *   (`11sp Medium`, `text@0.06f`, `8dp` radius), and localized page number.
 * - RTL Uthmanic/Digital Khatt Arabic snippet (`22sp`, `0.sp` letter spacing) with Rust-supplied
 *   matched word highlight tint (`text@0.22f` dark / `text@0.25f` light, NO font weight change!).
 */
/** The Quran font's own line, about 2.4 times its size, which RN leaves as it is. */
internal val SNIPPET_LINE_HEIGHT = 52.8.sp

@Composable
internal fun VerseHitRow(
    hit: SearchVerseHit,
    hydrated: SearchHydratedVerseData?,
    surah: SurahMeta?,
    quranFont: FontFamily,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
    showDivider: Boolean = false,
    textWeight: MushafTextWeight = MushafTextWeight.NORMAL,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val reference = formatLocalizedVerseLabel(hit.verseKey, surah, strings)
    val matchCount = hit.matches.size
    val highlightBg = colors.text(if (colors.isDark) 0.22f else 0.25f)
    val ellipsis = strings.get("reader:quranSearch.ellipsis", fallback = "…")
    val snippet = hydrated?.snippet
    val plainText = snippet?.text ?: hit.rawSnippet.orEmpty()
    val a11yLabel = strings.format(
        key = "reader:quranSearch.hitLabel",
        params = mapOf("verse" to reference, "text" to plainText),
        fallback = "$reference: $plainText",
    )

    Column(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 44.dp)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = a11yLabel }
            .testTag("search_verse_hit_${hit.verseKey.asKeyString()}"),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = horizontalPadding, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = reference,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (matchCount > 1) {
                    Text(
                        text = strings.plural(
                            key = "reader:quranSearch.matchCount",
                            count = matchCount.toLong(),
                            fallback = "$matchCount matches",
                        ),
                        style = Bayaan.type.style(11f, FontWeight.Medium),
                        color = colors.text,
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .background(colors.text(0.06f))
                            .padding(horizontal = 8.dp, vertical = 2.dp),
                    )
                }
            }

            if (snippet != null && snippet.text.isNotEmpty()) {
                val displayText = remember(snippet, ellipsis) {
                    buildString {
                        if (snippet.cutStart) {
                            append(ellipsis)
                            append(' ')
                        }
                        append(snippet.text)
                        if (snippet.cutEnd) {
                            append(' ')
                            append(ellipsis)
                        }
                    }
                }
                val prefixOffset = if (snippet.cutStart) ellipsis.length + 1 else 0
                var textLayoutResult by remember(displayText) { mutableStateOf<TextLayoutResult?>(null) }

                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Text(
                        text = displayText,
                        style = TextStyle(
                            fontFamily = quranFont,
                            fontSize = 22.sp,
                            lineHeight = SNIPPET_LINE_HEIGHT,
                            lineHeightStyle = LineHeightStyle(
                                alignment = LineHeightStyle.Alignment.Proportional,
                                trim = LineHeightStyle.Trim.None,
                            ),
                            letterSpacing = 0.sp,
                            textDirection = TextDirection.Rtl,
                            textAlign = TextAlign.Start,
                        ),
                        color = colors.text,
                        onTextLayout = { textLayoutResult = it },
                        modifier = Modifier
                            .fillMaxWidth()
                            .drawBehind {
                                val layout = textLayoutResult ?: return@drawBehind
                                if (snippet.highlights.isEmpty()) return@drawBehind
                                val textLen = displayText.length
                                val fontSizePx = 22.sp.toPx()
                                val hPadPx = 1.5.dp.toPx()
                                val cornerPx = 4.dp.toPx()

                                for (range in snippet.highlights) {
                                    val start = (prefixOffset + range.start).coerceIn(0, textLen)
                                    val end = (prefixOffset + range.endExclusive).coerceIn(start, textLen)
                                    if (end <= start) continue

                                    // Merge glyph bounds per line with full diacritic-safe vertical bounds (A5B-R2-V03)
                                    val lineBounds = HashMap<Int, FloatArray>()
                                    for (idx in start until end) {
                                        val line = layout.getLineForOffset(idx)
                                        val box = layout.getBoundingBox(idx)
                                        if (box.width <= 0f && box.height <= 0f) continue
                                        val acc = lineBounds.getOrPut(line) {
                                            floatArrayOf(Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)
                                        }
                                        if (box.left < acc[0]) acc[0] = box.left
                                        if (box.right > acc[1]) acc[1] = box.right
                                    }

                                    for ((line, lr) in lineBounds) {
                                        if (!lr[0].isFinite() || !lr[1].isFinite() || lr[1] <= lr[0]) continue
                                        val lineTop = layout.getLineTop(line)
                                        val lineBottom = layout.getLineBottom(line)
                                        val baseline = layout.getLineBaseline(line)
                                        val top = (baseline - fontSizePx * 1.18f).coerceAtLeast(lineTop)
                                        val bottom = (baseline + fontSizePx * 0.60f).coerceAtMost(lineBottom)
                                        val left = (lr[0] - hPadPx).coerceAtLeast(0f)
                                        val right = (lr[1] + hPadPx).coerceAtMost(size.width)
                                        if (right > left && bottom > top) {
                                            drawRoundRect(
                                                color = highlightBg,
                                                topLeft = Offset(left, top),
                                                size = Size(right - left, bottom - top),
                                                cornerRadius = CornerRadius(cornerPx, cornerPx),
                                            )
                                        }
                                    }
                                }
                            }
                            .arabicTextWeight(textWeight, 22f) { textLayoutResult },
                    )
                }
            } else if (!hit.rawSnippet.isNullOrBlank()) {
                var rawLayout by remember(hit.rawSnippet) { mutableStateOf<TextLayoutResult?>(null) }
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Text(
                        text = hit.rawSnippet,
                        style = TextStyle(
                            fontFamily = quranFont,
                            fontSize = 22.sp,
                            lineHeight = SNIPPET_LINE_HEIGHT,
                            lineHeightStyle = LineHeightStyle(
                                alignment = LineHeightStyle.Alignment.Proportional,
                                trim = LineHeightStyle.Trim.None,
                            ),
                            letterSpacing = 0.sp,
                            textDirection = TextDirection.Rtl,
                            textAlign = TextAlign.Start,
                        ),
                        color = colors.text,
                        onTextLayout = { rawLayout = it },
                        modifier = Modifier
                            .fillMaxWidth()
                            .arabicTextWeight(textWeight, 22f) { rawLayout },
                    )
                }
            } else {
                Spacer(Modifier.height(42.dp))
            }
        }

        if (showDivider) {
            HorizontalDivider(
                thickness = 0.5.dp,
                color = colors.border.copy(alpha = 0.12f),
                modifier = Modifier.padding(horizontal = horizontalPadding),
            )
        }
    }
}

/**
 * Exact `origin/develop` `QuranResultRowView.tsx:98-125` 30-per-page pagination CTA.
 */
@Composable
internal fun QuranShowMoreRow(
    remainingCount: Int,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 16.dp,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val nextBatch = remainingCount.coerceAtMost(QURAN_SEARCH_PAGE_SIZE)
    val label = strings.plural(
        key = "reader:quranSearch.showMore",
        count = nextBatch.toLong(),
        fallback = "Show $nextBatch more",
    )

    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalPadding, vertical = 8.dp)
            .defaultMinSize(minHeight = 44.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(colors.text(0.04f))
            .clickable(role = Role.Button, onClick = onClick)
            .testTag("search_quran_show_more"),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = Bayaan.type.style(14f, FontWeight.SemiBold),
            color = colors.text,
        )
    }
}
