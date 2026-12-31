package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.AlignmentLine
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.LastBaseline
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.FontCopies
import com.bayaan.nativeapp.ui.mushaf.MarksFont
import com.bayaan.nativeapp.ui.theme.BayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.verticalDp
import java.io.File

// ── Study Visual Tokens (100% derived from canonical A1 BayaanColors / ReadingThemeSpec) ──

/**
 * Exact `origin/develop` VerseActions & Study surface tokens hydrated from A1's canonical
 * Rust-backed [BayaanColors] / [ReadingThemeSpec] (zero duplicated theme tables).
 */
@Immutable
data class StudyPalette(
    val isDark: Boolean,
    val readingThemeId: String,
    val background: Color,
    val backgroundSecondary: Color,
    val text: Color,
    val textSecondary: Color,
    val textTertiary: Color,
    val accent: Color,
    val onAccent: Color,
    val cardBackground: Color,
    val cardBorder: Color,
    val rowDivider: Color,
    val rowPressed: Color,
    val previewBackground: Color,
    val previewBorder: Color,
    val pillBackground: Color,
    val activeWordFill: Color,
    val dragHandle: Color,
    val bookmarkTint: Color,
    val rewayahDiffTint: Color,
    val silahTint: Color,
    val destructive: Color,
    val destructiveBackground: Color,
)

fun studyPaletteFor(
    colors: BayaanColors,
    readingTheme: ReadingThemeSpec? = null,
): StudyPalette {
    val activeColors = if (readingTheme != null && readingTheme.id != colors.readingTheme.id) {
        BayaanColors.of(readingTheme = readingTheme, accent = colors.accentChoice)
    } else {
        colors
    }
    val text = activeColors.text
    return StudyPalette(
        isDark = activeColors.isDark,
        readingThemeId = activeColors.readingTheme.id,
        background = activeColors.background,
        backgroundSecondary = activeColors.backgroundSecondary,
        text = text,
        textSecondary = activeColors.textSecondary,
        textTertiary = activeColors.textTertiary,
        // Exact develop-ref Android monochrome theme ink (zero green PrimaryAccent pollution in Word Study)
        accent = text,
        onAccent = activeColors.background,
        cardBackground = text.copy(alpha = 0.04f),
        cardBorder = text.copy(alpha = 0.06f),
        rowDivider = text.copy(alpha = 0.06f),
        rowPressed = text.copy(alpha = 0.06f),
        previewBackground = text.copy(alpha = 0.03f),
        previewBorder = text.copy(alpha = 0.05f),
        pillBackground = text.copy(alpha = 0.08f),
        activeWordFill = text.copy(alpha = 0.12f),
        dragHandle = text.copy(alpha = 0.30f),
        bookmarkTint = activeColors.readingTheme.bookmarkTint,
        rewayahDiffTint = Color(0xFFFF6B35),
        silahTint = Color(0xFF8A4FFF),
        destructive = Color(0xFFFF4444),
        destructiveBackground = Color(0x14FF4444),
    )
}

/** Standard `origin/develop` VerseActions / Study grouped card (`12dp` radius, `text @ 4%`, `1dp text @ 6%`). */
@Composable
internal fun StudyCard(
    palette: StudyPalette,
    modifier: Modifier = Modifier,
    cornerRadiusDp: Int = 12,
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(
        shape = RoundedCornerShape(cornerRadiusDp.dp),
        color = palette.cardBackground,
        border = BorderStroke(1.dp, palette.cardBorder),
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(modifier = Modifier.fillMaxWidth(), content = content)
    }
}

/** The rule above each translation and above the tafsir. */
@Composable
internal fun StudySectionDivider(palette: StudyPalette) {
    HorizontalDivider(
        thickness = 1.dp,
        color = palette.rowDivider,
        modifier = Modifier.padding(vertical = verticalDp(12f)),
    )
}

/** The name over a translation or tafsir, in capitals where the script has them. */
@Composable
internal fun StudySectionLabel(name: String, palette: StudyPalette, modifier: Modifier = Modifier) {
    val isLatin = LocalBayaanStrings.current.allowsLetterSpacing && !startsRightToLeft(name)
    Text(
        text = if (isLatin) name.uppercase() else name,
        fontSize = 10.5.sp,
        fontWeight = FontWeight.SemiBold,
        letterSpacing = if (isLatin) 1.1.sp else 0.sp,
        color = palette.textTertiary,
        modifier = modifier,
    )
}

/**
 * Loads the Quranic Arabic [FontFamily] strictly through A1's deduplicated
 * [com.bayaan.nativeapp.i18n.LocaleFontProvider].
 */
@Composable
internal fun rememberStudyArabicFontFamily(
    script: MushafScript = MushafScript.MADANI_1421,
): FontFamily {
    val context = LocalContext.current
    return remember(context, script) {
        val fontsDir = File(context.filesDir, "bayaan_data/fonts")
        val withAllMarks = if (script == MushafScript.INDO_PAK) indoPakTypeface(context, fontsDir) else null
        if (withAllMarks != null) return@remember MarksFont.remember(FontFamily(withAllMarks), script)
        val app = context.applicationContext as? BayaanApplication
        val provider = app?.localeFontProvider ?: FontCopies.provider(context, fontsDir)
        MarksFont.remember(provider.mushafFontFamilyFor(script), script)
    }
}

/**
 * Tight Compose [TextStyle] for `DigitalKhattFont.otf` inside Word Study cards & chips.
 *
 * `DigitalKhattFont.otf` declares `head.yMax = 3.74em`, `hhea.ascender = 1.50em`, and
 * `hhea.descender = -0.70em` (vs actual Arabic glyph ink spanning `~0.68–1.11em` above baseline
 * and `~0.12–0.44em` below baseline). Disabling Android's `includeFontPadding` and trimming
 * line-height padding on both ends pairs with [trimDigitalKhattVerticalPadding] to match Skia's
 * `TextHeightBehavior.DisableAll` symmetrically at both top and bottom.
 */
@Suppress("DEPRECATION")
internal fun digitalKhattTightTextStyle(
    fontFamily: FontFamily,
    fontSizeSp: Float,
    color: Color,
    fontWeight: FontWeight = FontWeight.Normal,
): TextStyle = TextStyle(
    fontFamily = fontFamily,
    fontSize = fontSizeSp.sp,
    fontWeight = fontWeight,
    color = color,
    letterSpacing = 0.sp,
    platformStyle = PlatformTextStyle(includeFontPadding = false),
    lineHeightStyle = LineHeightStyle(
        alignment = LineHeightStyle.Alignment.Center,
        trim = LineHeightStyle.Trim.Both,
    ),
)

/**
 * Symmetrically trims `DigitalKhattFont.otf`'s excess blank ascent (`hhea.ascent = 1.50em`) AND
 * excess blank descent (`hhea.descent = -0.70em`) anchored to Compose's measured [FirstBaseline] /
 * [LastBaseline], preserving internal line spacing on multi-line text and matching Skia
 * `TextHeightBehavior.DisableAll`.
 */
internal fun Modifier.trimDigitalKhattVerticalPadding(
    fontSizeSp: Float,
    ascentEm: Float = 0.84f,
    descentEm: Float = 0.35f,
): Modifier = this.layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    val firstBaseline = placeable[FirstBaseline]
    val lastBaseline = placeable[LastBaseline]
    if (firstBaseline == AlignmentLine.Unspecified || lastBaseline == AlignmentLine.Unspecified) {
        val trimTopPx = (fontSizeSp * 0.56f).sp.roundToPx()
            .coerceAtMost((placeable.height * 0.40f).toInt())
        val trimBottomPx = (fontSizeSp * 0.34f).sp.roundToPx()
            .coerceAtMost((placeable.height * 0.25f).toInt())
        val newHeight = (placeable.height - trimTopPx - trimBottomPx).coerceAtLeast(1)
        layout(placeable.width, newHeight) {
            placeable.placeRelative(0, -trimTopPx)
        }
    } else {
        val desiredAscentPx = (fontSizeSp * ascentEm).sp.roundToPx()
        val desiredDescentPx = (fontSizeSp * descentEm).sp.roundToPx()
        val trimTopPx = (firstBaseline - desiredAscentPx).coerceAtLeast(0)
        val currentBottomBelowBaseline = placeable.height - lastBaseline
        val trimBottomPx = (currentBottomBelowBaseline - desiredDescentPx).coerceAtLeast(0)
        val newHeight = (placeable.height - trimTopPx - trimBottomPx).coerceAtLeast(1)
        layout(placeable.width, newHeight) {
            placeable.placeRelative(0, -trimTopPx)
        }
    }
}
