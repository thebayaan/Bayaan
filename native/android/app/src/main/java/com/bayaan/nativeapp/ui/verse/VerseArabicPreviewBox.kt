package com.bayaan.nativeapp.ui.verse

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.mushaf.QuranText
import com.bayaan.nativeapp.ui.study.RustTajweedFormatter
import com.bayaan.nativeapp.ui.study.StudyPalette
import com.bayaan.nativeapp.ui.study.TajweedColorSpan
import com.bayaan.nativeapp.ui.study.rememberStudyArabicFontFamily
import com.bayaan.nativeapp.ui.study.withAllahNames
import com.bayaan.nativeapp.ui.theme.RealDensity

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
    isBoxed: Boolean = true,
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
    val verse: @Composable () -> Unit = {
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            // RN draws this verse without `moderateScale`, on the font's own line height with its gap.
            RealDensity {
                QuranText(
                    text = formatted,
                    fontFamily = arabicFontFamily,
                    fontSizeSp = PREVIEW_FONT_SIZE_SP,
                    textWeight = textWeight,
                    lineHeight = PREVIEW_LINE_HEIGHT,
                    style = LocalTextStyle.current.copy(
                        platformStyle = PlatformTextStyle(includeFontPadding = false),
                        lineHeightStyle = LineHeightStyle(
                            alignment = LineHeightStyle.Alignment.Proportional,
                            trim = LineHeightStyle.Trim.Both,
                        ),
                    ),
                    letterSpacing = 0.sp,
                    color = palette.text,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
    }
    if (!isBoxed) {
        verse()
        return
    }
    Surface(
        shape = RoundedCornerShape(12.dp),
        color = palette.previewBackground,
        border = BorderStroke(1.dp, palette.previewBorder),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Box(modifier = Modifier.padding(15.dp)) { verse() }
    }
}

private const val PREVIEW_FONT_SIZE_SP = 22f
private val PREVIEW_LINE_HEIGHT = 2.4.em
