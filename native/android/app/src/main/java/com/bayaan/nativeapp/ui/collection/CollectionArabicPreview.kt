package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiAllahNameSpan
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.QuranText
import com.bayaan.nativeapp.ui.mushaf.rememberMushafFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import com.bayaan.nativeapp.ui.theme.RealDensity

/**
 * Digital Khatt font of a saved verse (`mushafSettingsStore.ts:getDkFontFamily`): the one of the
 * reader's Mushaf, except that IndoPak draws Hafs only and the glyph fonts draw whole pages only.
 */
internal fun collectionPreviewScript(script: MushafScript, rewayah: RewayahId): MushafScript = when {
    script == MushafScript.MADANI_1405 -> MushafScript.MADANI_1405
    script == MushafScript.INDO_PAK && rewayah == RewayahId.HAFS -> MushafScript.INDO_PAK
    else -> MushafScript.MADANI_1421
}

internal fun tintAllahNames(text: String, spans: List<FfiAllahNameSpan>, color: Color): AnnotatedString =
    buildAnnotatedString {
        append(text)
        spans.forEach { span ->
            // Character offsets equal UTF-16 offsets: all of the Quran text is in the BMP.
            val start = span.startChar.toInt().coerceIn(0, text.length)
            val end = span.endChar.toInt().coerceIn(start, text.length)
            if (end > start) addStyle(SpanStyle(color = color), start, end)
        }
    }

@Composable
private fun collectionPreviewPreferences(): UserPreferences? =
    LocalBayaanRepository.current?.observePreferences()?.collectAsStateWithLifecycle()?.value

@Composable
internal fun rememberCollectionPreviewFont(rewayahId: FfiRewayahId): FontFamily {
    val script = collectionPreviewPreferences()?.mushafScript ?: MushafScript.MADANI_1421
    val rewayah = rewayahId.toAppRewayah()
    return rememberMushafFontFamily(script = collectionPreviewScript(script, rewayah), rewayah = rewayah)
}

private const val PREVIEW_FONT_SIZE = 22f

/** The line height the font itself asks for: `SkiaVerseText` sets none. */
internal val PREVIEW_LINE_HEIGHT = (PREVIEW_FONT_SIZE * 2.415f).sp

/** Arabic text of a saved verse (`SkiaVersePreview.tsx`: 22 without `moderateScale`, right to left). */
@Composable
internal fun CollectionArabicPreview(
    text: String,
    font: FontFamily,
    modifier: Modifier = Modifier,
    maxLines: Int = Int.MAX_VALUE,
) {
    val colors = Bayaan.colors
    val repository = LocalBayaanRepository.current
    val highlight = collectionPreviewPreferences()?.allahNameHighlightColorKey
        ?.let { BayaanSemantic.AllahHighlight.fromId(it).color(colors.isDark) }
    val annotated = remember(text, highlight, repository) {
        if (highlight == null || repository == null) {
            AnnotatedString(text)
        } else {
            val spans = runCatching { repository.findTextAllahNameSpans(text) }.getOrDefault(emptyList())
            tintAllahNames(text, spans, highlight)
        }
    }
    RealDensity {
        QuranText(
            text = annotated,
            color = colors.text,
            fontSizeSp = PREVIEW_FONT_SIZE,
            fontFamily = font,
            lineHeight = PREVIEW_LINE_HEIGHT,
            letterSpacing = 0.sp,
            textAlign = TextAlign.Right,
            maxLines = maxLines,
            overflow = if (maxLines == Int.MAX_VALUE) TextOverflow.Clip else TextOverflow.Ellipsis,
            style = MaterialTheme.typography.bodyLarge.copy(
                textDirection = TextDirection.Rtl,
                platformStyle = PlatformTextStyle(includeFontPadding = false),
                lineHeightStyle = LineHeightStyle(
                    alignment = LineHeightStyle.Alignment.Center,
                    trim = LineHeightStyle.Trim.None,
                ),
            ),
            modifier = modifier.fillMaxWidth(),
        )
    }
}
