package com.bayaan.nativeapp.ui.verse

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.arabicTextWeight
import com.bayaan.nativeapp.ui.study.RustTajweedFormatter
import com.bayaan.nativeapp.ui.study.StudyPalette
import com.bayaan.nativeapp.ui.study.TajweedColorSpan
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.withAllahNames

// ── Arabic Verse Preview (`SkiaVersePreview.tsx`) ──────────────────────────────

@Composable
internal fun VerseArabicPreviewBox(
    arabicText: String,
    tajweedSpans: List<TajweedColorSpan>,
    tajweedEnabled: Boolean,
    rewayah: RewayahId,
    palette: StudyPalette,
    script: MushafScript,
    textWeight: MushafTextWeight,
    allahNameColor: Color?,
    findAllahNames: (String) -> List<IntRange>,
) {
    val arabicFontFamily = rememberStudyArabicFontFamily(script)
    val formatted = remember(arabicText, tajweedSpans, tajweedEnabled, rewayah, palette.text, allahNameColor) {
        val verse = RustTajweedFormatter.applySpans(
            text = arabicText,
            spans = tajweedSpans,
            defaultColor = palette.text,
            tajweedEnabled = tajweedEnabled,
            rewayah = rewayah,
        )
        withAllahNames(verse, allahNameColor, findAllahNames)
    }
    var layout by remember(formatted) { mutableStateOf<TextLayoutResult?>(null) }
    Surface(
        shape = RoundedCornerShape(12.dp),
        color = palette.previewBackground,
        border = BorderStroke(1.dp, palette.previewBorder),
        modifier = Modifier.fillMaxWidth(),
    ) {
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            Text(
                text = formatted,
                fontFamily = arabicFontFamily,
                fontSize = PREVIEW_FONT_SIZE_SP.sp,
                lineHeight = 36.sp,
                letterSpacing = 0.sp,
                color = palette.text,
                onTextLayout = { layout = it },
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(14.dp)
                    .arabicTextWeight(textWeight, PREVIEW_FONT_SIZE_SP) { layout },
            )
        }
    }
}

private const val PREVIEW_FONT_SIZE_SP = 21f
