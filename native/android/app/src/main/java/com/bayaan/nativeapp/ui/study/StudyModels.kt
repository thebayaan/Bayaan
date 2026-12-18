package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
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
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiAyahTheme
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiHighlightColor
import com.bayaan.core.ffi.FfiIrabBookPassages
import com.bayaan.core.ffi.FfiMemberReadingOverride
import com.bayaan.core.ffi.FfiQuranLemma
import com.bayaan.core.ffi.FfiQuranRoot
import com.bayaan.core.ffi.FfiReadingGroup
import com.bayaan.core.ffi.FfiReadingGroupKind
import com.bayaan.core.ffi.FfiRootSearchHits
import com.bayaan.core.ffi.FfiSharedPhraseGroup
import com.bayaan.core.ffi.FfiTafseerInlineSpan
import com.bayaan.core.ffi.FfiTafseerSectionNode
import com.bayaan.core.ffi.FfiTafseerSpanKind
import com.bayaan.core.ffi.FfiTajweedSpan
import com.bayaan.core.ffi.FfiVerseHighlightColorSpec
import com.bayaan.core.ffi.FfiVerseTafseer
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.core.ffi.FfiWordReadingSlot
import com.bayaan.core.ffi.FfiWordStudyBooksTab
import com.bayaan.core.ffi.FfiWordStudyWordsTab
import com.bayaan.core.ffi.analyzeTextTajweedSpans as ffiAnalyzeTextTajweedSpans
import com.bayaan.core.ffi.shareFormatCitation as ffiShareFormatCitation
import com.bayaan.core.ffi.wordAudioUrl as ffiWordAudioUrl
import com.bayaan.core.models.GharibEntry as FfiGharibEntry
import com.bayaan.core.models.IrabEntry as FfiIrabEntry
import com.bayaan.core.models.IrabEntryKind as FfiIrabEntryKind
import com.bayaan.core.models.IrabPassage as FfiIrabPassage
import com.bayaan.core.models.IrabWord as FfiIrabWord
import com.bayaan.core.models.MorphFact as FfiMorphFact
import com.bayaan.core.models.RasmBasis as FfiRasmBasis
import com.bayaan.core.models.RasmKind as FfiRasmKind
import com.bayaan.core.models.RasmNote as FfiRasmNote
import com.bayaan.core.models.SearchHit as FfiSearchHit
import com.bayaan.core.models.SearchMatchSpan as FfiSearchMatchSpan
import com.bayaan.core.models.SimilarVerseMatch as FfiSimilarVerseMatch
import com.bayaan.core.models.TextDirection as FfiTextDirection
import com.bayaan.core.models.WbwWord as FfiWbwWord
import com.bayaan.core.models.WordRange as FfiWordRange
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabEntry
import com.bayaan.nativeapp.core.model.IrabEntryKind
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MorphFact
import com.bayaan.nativeapp.core.model.MushafLineType
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RasmBasis
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SearchMatchSpan
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordRange
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.ui.theme.BayaanColors
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext

// ── Morphology Constants (exact `origin/develop` services/irab/irabFormat.ts) ───

const val MORPH_ROOT_LABEL: String = "الجذر"
const val MORPH_LEMMA_LABEL: String = "الأصل المعجمي"

/** Internal tabs inside the Word Study sub-screen (`origin/develop` `WordStudyContent.tsx`). */
enum class WordStudyInternalTab {
    WORDS,
    BOOKS,
}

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
        val app = context.applicationContext as? BayaanApplication
        val provider = app?.localeFontProvider
            ?: LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
        provider.mushafFontFamilyFor(script)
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

// ── 5 Canonical Pastel Highlight Swatches (`types/verse-annotations.ts`) ────────

@Immutable
data class HighlightSwatchOption(
    val id: String,
    val displayName: String,
    val hex: String,
    val swatchColor: Color,
    val ffiColor: FfiHighlightColor,
)

object StudyHighlightPalette {
    val defaults: List<HighlightSwatchOption> = listOf(
        HighlightSwatchOption(
            id = "yellow",
            displayName = "Yellow",
            hex = "#FFF3B0",
            swatchColor = Color(0xFFFFF3B0),
            ffiColor = FfiHighlightColor.YELLOW,
        ),
        HighlightSwatchOption(
            id = "green",
            displayName = "Green",
            hex = "#B8F0C0",
            swatchColor = Color(0xFFB8F0C0),
            ffiColor = FfiHighlightColor.GREEN,
        ),
        HighlightSwatchOption(
            id = "blue",
            displayName = "Blue",
            hex = "#B0D4FF",
            swatchColor = Color(0xFFB0D4FF),
            ffiColor = FfiHighlightColor.BLUE,
        ),
        HighlightSwatchOption(
            id = "orange",
            displayName = "Orange",
            hex = "#FFD4B0",
            swatchColor = Color(0xFFFFD4B0),
            ffiColor = FfiHighlightColor.ORANGE,
        ),
        HighlightSwatchOption(
            id = "purple",
            displayName = "Purple",
            hex = "#D4B0FF",
            swatchColor = Color(0xFFD4B0FF),
            ffiColor = FfiHighlightColor.PURPLE,
        ),
    )

    fun fromFfi(specs: List<FfiVerseHighlightColorSpec>): List<HighlightSwatchOption> {
        val mapped = specs
            .filterNot { it.isBookmarkTint }
            .mapNotNull { spec ->
                val ffiColor = when (spec.id.lowercase()) {
                    "yellow" -> FfiHighlightColor.YELLOW
                    "green" -> FfiHighlightColor.GREEN
                    "blue" -> FfiHighlightColor.BLUE
                    "orange" -> FfiHighlightColor.ORANGE
                    "purple" -> FfiHighlightColor.PURPLE
                    else -> return@mapNotNull null
                }
                val parsed = parseOpaqueHex(spec.rgbHex) ?: defaults.first { it.ffiColor == ffiColor }.swatchColor
                HighlightSwatchOption(
                    id = spec.id.lowercase(),
                    displayName = spec.id.replaceFirstChar { it.uppercaseChar() },
                    hex = spec.rgbHex,
                    swatchColor = parsed,
                    ffiColor = ffiColor,
                )
            }
        return mapped.ifEmpty { defaults }
    }

    fun resolveSwatchColor(hexOrKey: String?, swatches: List<HighlightSwatchOption> = defaults): Color? {
        if (hexOrKey.isNullOrBlank()) return null
        val matched = swatches.firstOrNull {
            it.hex.equals(hexOrKey, ignoreCase = true) || it.id.equals(hexOrKey, ignoreCase = true)
        }
        return matched?.swatchColor ?: parseOpaqueHex(hexOrKey)
    }

    fun resolveHex(hexOrKey: String, swatches: List<HighlightSwatchOption> = defaults): String {
        val matched = swatches.firstOrNull {
            it.hex.equals(hexOrKey, ignoreCase = true) || it.id.equals(hexOrKey, ignoreCase = true)
        }
        return matched?.hex ?: hexOrKey
    }

    private fun parseOpaqueHex(hex: String): Color? {
        val cleaned = hex.trim().removePrefix("#")
        val value = cleaned.toLongOrNull(16) ?: return null
        return when (cleaned.length) {
            6 -> Color(0xFF000000L or value)
            8 -> Color(value)
            else -> null
        }
    }
}

// ── Thin Compose UI Models Projecting Rust Study FFI 1:1 ────────────────────────

@Immutable
data class TajweedColorSpan(
    val ruleId: Int,
    val colorArgb: Int,
    val startChar: Int,
    val endChar: Int,
)

@Immutable
data class RichVerseTranslation(
    val verseKey: VerseKey,
    val editionId: String,
    val editionName: String,
    val language: String,
    val text: String,
    val direction: TextDirection,
    val footnotes: Map<String, String> = emptyMap(),
)

enum class TafseerInlineKind {
    TEXT,
    NARRATOR,
    HADITH,
    QURAN_QUOTE,
    REFERENCE,
}

@Immutable
data class TafseerInlineSpan(
    val kind: TafseerInlineKind,
    val text: String,
)

sealed interface TafseerSectionNode {
    @Immutable
    data class Heading(val level: Int, val text: String) : TafseerSectionNode

    @Immutable
    data class Paragraph(val spans: List<TafseerInlineSpan>) : TafseerSectionNode
}

@Immutable
data class RichVerseTafseer(
    val editionId: String,
    val editionName: String,
    val authorName: String,
    val language: String,
    val direction: TextDirection,
    val surahNumber: Int,
    val fromAyah: Int,
    val toAyah: Int,
    val groupVerseKey: String,
    val rawHtml: String,
    val plainText: String,
    val sections: List<TafseerSectionNode> = emptyList(),
) {
    val isGroupedRange: Boolean get() = toAyah > fromAyah
    val groupedRangeLabel: String get() = "$surahNumber:$fromAyah–$toAyah"
}

enum class ReadingGroupKind {
    AS_HAFS,
    DIFFERS,
    OMITTED,
}

@Immutable
data class ReadingGroup(
    val kind: ReadingGroupKind,
    val text: String,
    val members: List<RewayahId>,
)

@Immutable
data class MemberReadingOverride(
    val rewayah: RewayahId,
    val ownText: String?,
    val silahIndices: List<Int>,
    val verseEndOverride: Int?,
    val wordCountOverride: Int?,
)

@Immutable
data class WordReadingSlot(
    val verseKey: VerseKey,
    val position: Int,
    val wordId: Long,
    val texts: List<String>,
    val groups: List<ReadingGroup>,
    val memberOverrides: List<MemberReadingOverride>,
    val unnumberedBasmalaMembers: List<RewayahId>,
) {
    val hasDifferences: Boolean
        get() = groups.any { it.kind != ReadingGroupKind.AS_HAFS } ||
            memberOverrides.any { it.ownText != null || it.silahIndices.isNotEmpty() }
}

@Immutable
data class WordStudyWordsTabData(
    val verseKey: VerseKey,
    val wbwWords: List<WbwWord>,
    val irabWords: List<IrabWord>,
    val gharibEntries: List<GharibEntry>,
    val rasmNotes: List<RasmNote>,
    val rewayahReadings: List<WordReadingSlot>,
    val transliteration: String,
)

@Immutable
data class IrabBookPassagesGroup(
    val bookId: Long,
    val bookNameAr: String,
    val authorAr: String,
    val passages: List<IrabPassage>,
)

@Immutable
data class WordStudyBooksTabData(
    val verseKeys: List<VerseKey>,
    val books: List<IrabBookPassagesGroup>,
)

@Immutable
data class SharedPhraseGroup(
    val phraseId: Long,
    val sourceVerseKey: VerseKey,
    val sourceFrom: Int,
    val sourceTo: Int,
    val surahsCount: Int,
    val ayahsCount: Int,
    val totalOccurrences: Int,
    val matches: List<SimilarVerseMatch>,
)

@Immutable
data class AyahThemePassage(
    val themeTitle: String,
    val surahId: Int,
    val ayahFrom: Int,
    val ayahTo: Int,
    val keywords: List<String>,
    val totalAyahs: Int,
) {
    val passageRangeLabel: String get() = "$surahId:$ayahFrom – $surahId:$ayahTo"
    val verseCount: Int get() = totalAyahs.coerceAtLeast((ayahTo - ayahFrom + 1).coerceAtLeast(1))
    val startVerseKey: VerseKey get() = VerseKey(surahId, ayahFrom.coerceAtLeast(1))
}

@Immutable
data class QuranRootSummary(
    val id: Long,
    val root: String,
    val words: Int,
    val ayahs: Int,
)

@Immutable
data class QuranRootLemmaSummary(
    val id: Long,
    val rootId: Long,
    val lemma: String?,
    val words: Int,
    val ayahs: Int,
)

@Immutable
data class RootSearchResult(
    val root: QuranRootSummary,
    val lemmas: List<QuranRootLemmaSummary>,
    val hits: List<SearchHit>,
)

@Immutable
data class RootSearchTarget(
    val rootText: String,
    val rootId: Long? = null,
    val initialLemma: String? = null,
    val returnVerseKey: VerseKey,
    val returnWordPosition: Int?,
)

@Immutable
data class MorphSummary(
    val root: String?,
    val lemma: String?,
    val rest: List<MorphFact>,
) {
    val isEmpty: Boolean get() = root.isNullOrBlank() && lemma.isNullOrBlank() && rest.isEmpty()

    companion object {
        fun from(facts: List<MorphFact>): MorphSummary {
            var root: String? = null
            var lemma: String? = null
            val rest = mutableListOf<MorphFact>()
            for (fact in facts) {
                when (fact.label.trim()) {
                    MORPH_ROOT_LABEL -> if (root == null) root = fact.value.trim()
                    MORPH_LEMMA_LABEL -> if (lemma == null) lemma = fact.value.trim()
                    else -> rest += fact
                }
            }
            return MorphSummary(root = root, lemma = lemma, rest = rest)
        }
    }
}

// ── Rust Tajweed Span Formatter (ZERO Kotlin regex/heuristic Tajweed!) ──────────

object RustTajweedFormatter {

    /**
     * Colors [text] strictly using Rust-computed [TajweedColorSpan] ranges (`analyzeTextTajweedSpans`
     * / `getVerseTajweedSpans` / `getWordTajweedSpans`).
     *
     * Strictly returns uncolored text when [!tajweedEnabled] or [rewayah] != [RewayahId.HAFS].
     */
    fun applySpans(
        text: String,
        spans: List<TajweedColorSpan>,
        defaultColor: Color,
        tajweedEnabled: Boolean,
        rewayah: RewayahId = RewayahId.HAFS,
    ): AnnotatedString {
        if (!tajweedEnabled || rewayah != RewayahId.HAFS || spans.isEmpty() || text.isEmpty()) {
            return AnnotatedString(text)
        }
        val cpCount = text.codePointCount(0, text.length)
        val cpToUtf16 = IntArray(cpCount + 1)
        var utf16 = 0
        var cp = 0
        while (utf16 < text.length) {
            cpToUtf16[cp++] = utf16
            utf16 += Character.charCount(text.codePointAt(utf16))
        }
        cpToUtf16[cp] = text.length

        return buildAnnotatedString {
            append(text)
            addStyle(SpanStyle(color = defaultColor), 0, text.length)
            for (span in spans) {
                val startCp = span.startChar.coerceIn(0, cpCount)
                val endCp = span.endChar.coerceIn(startCp, cpCount)
                if (endCp <= startCp) continue
                val startUtf16 = cpToUtf16[startCp]
                val endUtf16 = cpToUtf16[endCp]
                if (endUtf16 > startUtf16) {
                    addStyle(
                        style = SpanStyle(color = Color(span.colorArgb)),
                        start = startUtf16,
                        end = endUtf16,
                    )
                }
            }
        }
    }

    /**
     * Stateless Rust Tajweed analysis via `com.bayaan.core.ffi.analyzeTextTajweedSpans`.
     * Returns empty spans if disabled, non-Hafs, or if native JNI library is unavailable in
     * an isolated screenshot harness (never falls back to heuristic Kotlin regexes).
     */
    fun analyzeText(
        text: String,
        isDarkMode: Boolean,
        tajweedEnabled: Boolean,
        rewayah: RewayahId = RewayahId.HAFS,
    ): List<TajweedColorSpan> {
        if (!tajweedEnabled || rewayah != RewayahId.HAFS || text.isBlank()) return emptyList()
        return runCatching {
            ffiAnalyzeTextTajweedSpans(text, isDarkMode).map { it.toStudySpan() }
        }.getOrDefault(emptyList())
    }

    fun formatText(
        text: String,
        defaultColor: Color,
        isDarkMode: Boolean,
        tajweedEnabled: Boolean,
        rewayah: RewayahId = RewayahId.HAFS,
        precomputedSpans: List<TajweedColorSpan>? = null,
    ): AnnotatedString {
        if (!tajweedEnabled || rewayah != RewayahId.HAFS || text.isEmpty()) {
            return AnnotatedString(text)
        }
        val spans = precomputedSpans ?: analyzeText(text, isDarkMode, tajweedEnabled, rewayah)
        return applySpans(text, spans, defaultColor, tajweedEnabled, rewayah)
    }
}

// ── 1-Based Word-Only Hafs WBW Audio Resolver (Strictly via Rust `wordAudioUrl`) ─

object WbwAudioResolver {
    private const val END_OF_AYAH_MARKER = '\u06DD'

    /**
     * True when [text] is an ayah-end marker (`۝`), blank token, or standalone pause/stop mark
     * containing no Arabic letters — MUST NEVER play WBW word audio.
     */
    fun isVerseEndOrNonWordMarker(text: String?, isAyahEnd: Boolean = false): Boolean {
        if (isAyahEnd) return true
        val trimmed = text?.trim().orEmpty()
        if (trimmed.isEmpty()) return true
        if (trimmed.indexOf(END_OF_AYAH_MARKER) >= 0) return true
        val hasArabicLetter = trimmed.any { ch ->
            ch in '\u0621'..'\u063A' || ch in '\u0641'..'\u064A' || ch == '\u0671'
        }
        return !hasArabicLetter
    }

    /**
     * Resolves the canonical 1-based word-only Hafs WBW pronunciation URL directly through Rust
     * `wordAudioUrl(surah, ayah, wordPosition)`.
     *
     * Strictly returns `null` when:
     * - [rewayah] is NOT [RewayahId.HAFS] (WBW audio recordings are Hafs-only),
     * - [wordPosition] <= 0 or [verseKey] is out of bounds, or
     * - [isAyahEnd] is true or [wordText] is a verse-end / non-word stop marker.
     */
    fun resolveHafsWordAudioUrl(
        verseKey: VerseKey,
        wordPosition: Int,
        rewayah: RewayahId,
        wordText: String? = null,
        isAyahEnd: Boolean = false,
        urlResolver: ((surah: Int, ayah: Int, wordPosition: Int) -> String)? = null,
    ): String? {
        if (rewayah != RewayahId.HAFS) return null
        if (wordPosition <= 0 || verseKey.surah <= 0 || verseKey.ayah <= 0) return null
        if (isAyahEnd) return null
        if (wordText != null && isVerseEndOrNonWordMarker(wordText, isAyahEnd = false)) return null
        return runCatching {
            if (urlResolver != null) {
                urlResolver(verseKey.surah, verseKey.ayah, wordPosition)
            } else {
                ffiWordAudioUrl(
                    surah = verseKey.surah.toUShort(),
                    ayah = verseKey.ayah.toUShort(),
                    wordPosition = wordPosition.toUShort(),
                )
            }
        }.getOrNull()
    }
}

// ── Multi-Verse Translation Aggregator & Clipboard Formatter ────────────────────

object VerseTranslationAggregator {
    suspend fun aggregate(
        verseKeys: List<VerseKey>,
        editionIds: List<String>,
        fetch: suspend (VerseKey, List<String>) -> List<RichVerseTranslation>,
    ): List<RichVerseTranslation> {
        val uniqueKeys = verseKeys.distinct()
        val firstKey = uniqueKeys.firstOrNull() ?: return emptyList()
        if (uniqueKeys.size == 1) {
            return fetch(firstKey, editionIds)
        }
        val perVerse: List<List<RichVerseTranslation>> = coroutineScope {
            uniqueKeys.map { vk -> async { fetch(vk, editionIds) } }.awaitAll()
        }
        val orderedEditions = linkedSetOf<String>()
        orderedEditions.addAll(editionIds)
        perVerse.forEach { list -> list.forEach { orderedEditions.add(it.editionId) } }

        return orderedEditions.mapNotNull { editionId ->
            var template: RichVerseTranslation? = null
            val textParts = mutableListOf<String>()
            val mergedFootnotes = linkedMapOf<String, String>()
            perVerse.forEachIndexed { idx, list ->
                val item = list.firstOrNull { it.editionId == editionId } ?: return@forEachIndexed
                if (template == null) template = item
                val trimmed = item.text.trim()
                if (trimmed.isNotEmpty()) textParts += trimmed
                item.footnotes.forEach { (k, v) ->
                    val targetKey = if (k in mergedFootnotes) "${uniqueKeys[idx].asKeyString()}:$k" else k
                    mergedFootnotes[targetKey] = v
                }
            }
            template?.copy(
                verseKey = firstKey,
                text = textParts.joinToString(" "),
                footnotes = mergedFootnotes,
            )
        }
    }
}

enum class CopyFormatPreset(val label: String) {
    ARABIC_ONLY("Arabic Only"),
    TRANSLATION_ONLY("Translation Only"),
    BOTH_WITH_CITATION("Arabic + Translation + Citation"),
}

object VerseClipboardFormatter {

    fun format(
        verseKey: VerseKey,
        arabicText: String,
        translationText: String?,
        transliterationText: String? = null,
        includeArabic: Boolean = true,
        includeTransliteration: Boolean = false,
        includeTranslation: Boolean = true,
        includeCitation: Boolean = true,
        rewayah: RewayahId = RewayahId.HAFS,
        ayahEnd: Int = verseKey.ayah,
        rewayahLabel: String? = null,
    ): String {
        val parts = mutableListOf<String>()
        if (includeArabic && arabicText.isNotBlank()) {
            parts += arabicText.trim()
        }
        if (includeTransliteration && !transliterationText.isNullOrBlank()) {
            parts += stripHtmlTags(transliterationText).trim()
        }
        if (includeTranslation && !translationText.isNullOrBlank()) {
            parts += stripHtmlTags(translationText).trim()
        }
        if (includeCitation) {
            val surahName = RustQuranMetadata.surahById(verseKey.surah)?.name ?: "Surah ${verseKey.surah}"
            val effectiveEnd = maxOf(verseKey.ayah, ayahEnd)
            val baseCitation = runCatching {
                ffiShareFormatCitation(
                    surahName = surahName,
                    surahNumber = verseKey.surah.toUInt(),
                    ayahStart = verseKey.ayah.toUInt(),
                    ayahEnd = effectiveEnd.toUInt(),
                )
            }.getOrElse {
                val range = if (effectiveEnd == verseKey.ayah) {
                    "${verseKey.surah}:${verseKey.ayah}"
                } else {
                    "${verseKey.surah}:${verseKey.ayah}-$effectiveEnd"
                }
                "$surahName ($range)"
            }
            val citation = if (rewayah == RewayahId.HAFS) {
                "— Quran $baseCitation"
            } else {
                "— Quran $baseCitation · ${rewayahLabel ?: rewayah.displayName}"
            }
            parts += citation
        }
        return parts.joinToString("\n\n")
    }

    fun formatPreset(
        preset: CopyFormatPreset,
        verseKey: VerseKey,
        arabicText: String,
        translationText: String?,
        rewayah: RewayahId = RewayahId.HAFS,
        ayahEnd: Int = verseKey.ayah,
        rewayahLabel: String? = null,
    ): String = when (preset) {
        CopyFormatPreset.ARABIC_ONLY -> format(
            verseKey = verseKey,
            arabicText = arabicText,
            translationText = null,
            includeArabic = true,
            includeTranslation = false,
            includeCitation = true,
            rewayah = rewayah,
            ayahEnd = ayahEnd,
            rewayahLabel = rewayahLabel,
        )
        CopyFormatPreset.TRANSLATION_ONLY -> format(
            verseKey = verseKey,
            arabicText = "",
            translationText = translationText,
            includeArabic = false,
            includeTranslation = true,
            includeCitation = true,
            rewayah = rewayah,
            ayahEnd = ayahEnd,
            rewayahLabel = rewayahLabel,
        )
        CopyFormatPreset.BOTH_WITH_CITATION -> format(
            verseKey = verseKey,
            arabicText = arabicText,
            translationText = translationText,
            includeArabic = true,
            includeTranslation = true,
            includeCitation = true,
            rewayah = rewayah,
            ayahEnd = ayahEnd,
            rewayahLabel = rewayahLabel,
        )
    }

    fun stripHtmlTags(input: String): String =
        input
            .replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), "\n")
            .replace(Regex("</p\\s*>", RegexOption.IGNORE_CASE), "\n\n")
            .replace(Regex("<[^>]*>"), "")
            .replace("&nbsp;", " ")
            .replace("&amp;", "&")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace(Regex("\n{3,}"), "\n\n")
            .trim()
}

sealed interface TafseerTextBlock {
    @Immutable
    data class Heading(val text: String) : TafseerTextBlock

    @Immutable
    data class Paragraph(val text: String) : TafseerTextBlock

    @Immutable
    data class QuranQuote(val text: String) : TafseerTextBlock
}

/**
 * Fallback structured formatter used ONLY when Rust `FfiVerseTafseer.sections` AST is empty
 * (e.g. a legacy repository-only call); normal Rust calls render `RichVerseTafseer.sections` directly.
 */
object TafseerTextFormatter {
    private val HEADING_REGEX = Regex(
        "<h[1-6][^>]*>(.*?)</h[1-6]>",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )
    private val QUOTE_REGEX = Regex(
        "<(?:blockquote|q)[^>]*>(.*?)</(?:blockquote|q)>",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )

    fun parseBlocks(rawText: String): List<TafseerTextBlock> {
        if (rawText.isBlank()) return emptyList()
        val normalized = rawText
            .replace(HEADING_REGEX) { "\n##HEADING##${VerseClipboardFormatter.stripHtmlTags(it.groupValues[1])}\n" }
            .replace(QUOTE_REGEX) { "\n##QUOTE##${VerseClipboardFormatter.stripHtmlTags(it.groupValues[1])}\n" }
        val cleaned = VerseClipboardFormatter.stripHtmlTags(normalized)
        return cleaned.split(Regex("\n{2,}|\n"))
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .map { line ->
                when {
                    line.startsWith("##HEADING##") -> TafseerTextBlock.Heading(line.removePrefix("##HEADING##").trim())
                    line.startsWith("##QUOTE##") -> TafseerTextBlock.QuranQuote(line.removePrefix("##QUOTE##").trim())
                    else -> TafseerTextBlock.Paragraph(line)
                }
            }
    }
}

// ── Pure Rust Study Gateway (Zero Hardcoded Catalogs / Zero Duplicated Logic) ───

/**
 * Coroutine-friendly, cancellable ([FfiCancellationToken]) study gateway mapping 1:1 to Rust
 * `BayaanEngine` study APIs (`getVerseTranslations`, `getVerseTafaseer`, `getWordStudyWordsTab`,
 * `getWordStudyBooksTab`, `irabForVerse`, `gharibForVerse`, `rasmForVerse`, `mushafVerseReadings`,
 * `studySimilarVerses`, `studySharedPhrases`, `themesForVerse`, `searchRoot`/`searchRootById`,
 * `wordAudioUrl`, `analyzeTextTajweedSpans`).
 */
interface VerseStudyGateway {
    suspend fun getVerseArabicText(
        verseKey: VerseKey,
        script: MushafScript,
        rewayah: RewayahId,
        cancel: FfiCancellationToken? = null,
    ): String

    suspend fun getVerseTransliteration(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): String

    suspend fun getAvailableTranslations(cancel: FfiCancellationToken? = null): List<TranslationEdition>

    suspend fun getAvailableTafaseer(cancel: FfiCancellationToken? = null): List<TafseerEdition>

    suspend fun getParallelTranslations(
        verseKey: VerseKey,
        editionIds: List<String>,
        cancel: FfiCancellationToken? = null,
    ): List<RichVerseTranslation>

    suspend fun getVerseTafseer(
        verseKey: VerseKey,
        editionId: String,
        cancel: FfiCancellationToken? = null,
    ): RichVerseTafseer?

    suspend fun getWbwWords(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken? = null,
    ): List<WbwWord>

    suspend fun getWordStudyWordsTab(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken? = null,
    ): WordStudyWordsTabData

    suspend fun getWordStudyBooksTab(
        verseKeys: List<VerseKey>,
        cancel: FfiCancellationToken? = null,
    ): WordStudyBooksTabData

    suspend fun getIrabForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<IrabWord>

    suspend fun getGharibForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<GharibEntry>

    suspend fun getGharibSources(cancel: FfiCancellationToken? = null): List<WordStudySource>

    suspend fun getRasmForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<RasmNote>

    suspend fun getRasmSources(cancel: FfiCancellationToken? = null): List<WordStudySource>

    suspend fun getVerseReadings(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<WordReadingSlot>

    suspend fun hasSimilarVerses(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): Boolean

    suspend fun getSimilarVerseMatches(
        verseKey: VerseKey,
        minScore: Int = 0,
        cancel: FfiCancellationToken? = null,
    ): List<SimilarVerseMatch>

    suspend fun hasSharedPhrases(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): Boolean

    suspend fun getSharedPhrases(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<SharedPhraseGroup>

    suspend fun getThemesForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken? = null,
    ): List<AyahThemePassage>

    suspend fun searchRoot(
        rootText: String,
        cancel: FfiCancellationToken? = null,
    ): RootSearchResult?

    suspend fun searchRootById(
        rootId: Long,
        lemmaId: Long? = null,
        cancel: FfiCancellationToken? = null,
    ): RootSearchResult?

    suspend fun searchRootLemmas(
        rootId: Long,
        cancel: FfiCancellationToken? = null,
    ): List<QuranRootLemmaSummary>

    suspend fun searchAllRoots(cancel: FfiCancellationToken? = null): List<QuranRootSummary>

    suspend fun getHighlightPalette(cancel: FfiCancellationToken? = null): List<HighlightSwatchOption>

    fun getVerseTajweedSpans(
        verseKey: VerseKey,
        text: String,
        isDarkMode: Boolean,
        rewayah: RewayahId,
    ): List<TajweedColorSpan>

    fun getWordTajweedSpans(
        verseKey: VerseKey,
        wordPosition: Int,
        text: String,
        isDarkMode: Boolean,
        rewayah: RewayahId,
    ): List<TajweedColorSpan>

    fun resolveWordAudioUrl(
        verseKey: VerseKey,
        wordPosition: Int,
        rewayah: RewayahId,
        wordText: String? = null,
        isAyahEnd: Boolean = false,
    ): String?

    fun rewayahShortLabel(rewayah: RewayahId, isArabicUi: Boolean): String
}

/**
 * Production [VerseStudyGateway] delegating 100% through [BayaanRepository] (backed strictly by
 * the live Rust UniFFI `BayaanEngine`), executing off-main on [ioDispatcher] with cooperative
 * [FfiCancellationToken] checks.
 */
class RustVerseStudyGateway(
    private val repository: BayaanRepository,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) : VerseStudyGateway {

    private fun checkNotCancelled(cancel: FfiCancellationToken?) {
        if (cancel != null && runCatching { cancel.isCancelled() }.getOrDefault(false)) {
            throw CancellationException("Study query cancelled via FfiCancellationToken")
        }
    }

    private inline fun <T> safeSuspend(block: () -> T): T? = try {
        block()
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Throwable) {
        null
    }

    override suspend fun getVerseArabicText(
        verseKey: VerseKey,
        script: MushafScript,
        rewayah: RewayahId,
        cancel: FfiCancellationToken?,
    ): String = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val direct = safeSuspend { repository.getVerseArabicText(rewayah, verseKey) }.orEmpty()
        if (direct.isNotBlank()) return@withContext direct
        checkNotCancelled(cancel)
        val page = repository.getPageForVerse(verseKey, script)
        checkNotCancelled(cancel)
        val layout = repository.getMushafPage(page, script, rewayah)
        val pageWords = layout.lines
            .filter { it.lineType == MushafLineType.AYAH }
            .flatMap { it.words }
            .filter { it.verseKey == verseKey && !it.isAyahEnd }
            .map { it.text }
        if (pageWords.isNotEmpty()) {
            return@withContext pageWords.joinToString(" ")
        }
        checkNotCancelled(cancel)
        repository.wbwForVerse(verseKey, LanguageCode.EN)
            .mapNotNull { it.textUthmani ?: it.textIndoPak }
            .joinToString(" ")
    }

    override suspend fun getVerseTransliteration(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): String = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        safeSuspend { repository.getVerseTransliteration(verseKey) }.orEmpty()
    }

    override suspend fun getAvailableTranslations(
        cancel: FfiCancellationToken?,
    ): List<TranslationEdition> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.getAvailableTranslations()
    }

    override suspend fun getAvailableTafaseer(
        cancel: FfiCancellationToken?,
    ): List<TafseerEdition> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.getAvailableTafaseer()
    }

    override suspend fun getParallelTranslations(
        verseKey: VerseKey,
        editionIds: List<String>,
        cancel: FfiCancellationToken?,
    ): List<RichVerseTranslation> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val ids = editionIds.ifEmpty {
            repository.observePreferences().value.activeTranslationIds
                .ifEmpty { listOf(repository.observePreferences().value.translationEditionId) }
        }
        val fromFfi = safeSuspend {
            repository.verseTranslations(verseKey, ids).map { it.toRichModel() }
        }
        if (!fromFfi.isNullOrEmpty()) return@withContext fromFfi
        checkNotCancelled(cancel)
        ids.map { id ->
            checkNotCancelled(cancel)
            val tr = repository.getVerseTranslation(verseKey, id)
            RichVerseTranslation(
                verseKey = tr.verseKey,
                editionId = tr.editionId,
                editionName = tr.editionName,
                language = "",
                text = tr.text,
                direction = tr.direction,
                footnotes = tr.footnotes,
            )
        }.filter { it.text.isNotBlank() }
    }

    override suspend fun getVerseTafseer(
        verseKey: VerseKey,
        editionId: String,
        cancel: FfiCancellationToken?,
    ): RichVerseTafseer? = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val fromFfi = safeSuspend {
            repository.verseTafseers(verseKey, listOf(editionId)).firstOrNull()?.toRichModel()
        }
        if (fromFfi != null) return@withContext fromFfi
        checkNotCancelled(cancel)
        val fallback = repository.getVerseTafseer(verseKey, editionId)
        if (fallback.text.isBlank() && fallback.rawHtml.isBlank()) return@withContext null
        val raw = fallback.rawHtml.ifBlank { fallback.text }
        RichVerseTafseer(
            editionId = fallback.editionId,
            editionName = fallback.editionName,
            authorName = fallback.authorName,
            language = "",
            direction = fallback.direction,
            surahNumber = verseKey.surah,
            fromAyah = fallback.fromAyah,
            toAyah = fallback.toAyah,
            groupVerseKey = fallback.groupVerseKey,
            rawHtml = raw,
            plainText = VerseClipboardFormatter.stripHtmlTags(fallback.text.ifBlank { raw }),
            sections = emptyList(),
        )
    }

    override suspend fun getWbwWords(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken?,
    ): List<WbwWord> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        // Never expose raw DB audio_url (includes stop marks); resolve strictly via Rust wordAudioUrl.
        repository.wbwForVerse(verseKey, language).map { it.copy(audioUrl = null) }
    }

    override suspend fun getWordStudyWordsTab(
        verseKey: VerseKey,
        language: LanguageCode,
        cancel: FfiCancellationToken?,
    ): WordStudyWordsTabData = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val tab = safeSuspend {
            repository.getWordStudyWordsTab(verseKey, language)?.toStudyModel()
        }
        if (tab != null) return@withContext tab
        checkNotCancelled(cancel)
        val wbw = repository.wbwForVerse(verseKey, language).map { it.copy(audioUrl = null) }
        checkNotCancelled(cancel)
        val bundle = repository.getWordStudy(verseKey)
        checkNotCancelled(cancel)
        val readings = safeSuspend {
            repository.mushafVerseReadings(verseKey).map { it.toStudyModel() }
        }.orEmpty()
        checkNotCancelled(cancel)
        val translit = safeSuspend { repository.getVerseTransliteration(verseKey) }.orEmpty()
        WordStudyWordsTabData(
            verseKey = verseKey,
            wbwWords = wbw,
            irabWords = bundle.irabWords,
            gharibEntries = bundle.gharibEntries,
            rasmNotes = bundle.rasmNotes,
            rewayahReadings = readings,
            transliteration = translit,
        )
    }

    override suspend fun getWordStudyBooksTab(
        verseKeys: List<VerseKey>,
        cancel: FfiCancellationToken?,
    ): WordStudyBooksTabData = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val keys = verseKeys.distinct()
        if (keys.isEmpty()) return@withContext WordStudyBooksTabData(emptyList(), emptyList())
        val tab = safeSuspend {
            repository.getWordStudyBooksTab(keys)?.toStudyModel()
        }
        if (tab != null) return@withContext tab
        checkNotCancelled(cancel)
        val bookGroups = safeSuspend {
            repository.irabBookPassagesForVerses(keys).map { it.toStudyModel() }
        }
        if (!bookGroups.isNullOrEmpty()) {
            return@withContext WordStudyBooksTabData(verseKeys = keys, books = bookGroups)
        }
        checkNotCancelled(cancel)
        val passages = keys.flatMap { vk ->
            checkNotCancelled(cancel)
            repository.irabPassagesForVerse(vk)
        }
        val grouped = passages.groupBy { it.bookId }.map { (bookId, list) ->
            val first = list.first()
            IrabBookPassagesGroup(
                bookId = bookId,
                bookNameAr = first.bookNameAr,
                authorAr = first.authorAr,
                passages = list.distinctBy { it.id },
            )
        }
        WordStudyBooksTabData(verseKeys = keys, books = grouped)
    }

    override suspend fun getIrabForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<IrabWord> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.irabForVerse(verseKey)
    }

    override suspend fun getGharibForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<GharibEntry> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.gharibForVerse(verseKey)
    }

    override suspend fun getGharibSources(
        cancel: FfiCancellationToken?,
    ): List<WordStudySource> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.gharibSources()
    }

    override suspend fun getRasmForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<RasmNote> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.rasmForVerse(verseKey)
    }

    override suspend fun getRasmSources(
        cancel: FfiCancellationToken?,
    ): List<WordStudySource> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.rasmSources()
    }

    override suspend fun getVerseReadings(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<WordReadingSlot> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.mushafVerseReadings(verseKey).map { it.toStudyModel() }
    }

    override suspend fun hasSimilarVerses(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): Boolean = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.studyHasSimilarVerses(verseKey)
    }

    override suspend fun getSimilarVerseMatches(
        verseKey: VerseKey,
        minScore: Int,
        cancel: FfiCancellationToken?,
    ): List<SimilarVerseMatch> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.similarVerses(verseKey, minScore.coerceAtLeast(0))
            .filter { it.matchedVerseKey != verseKey }
    }

    override suspend fun hasSharedPhrases(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): Boolean = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.studyHasSharedPhrases(verseKey)
    }

    override suspend fun getSharedPhrases(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<SharedPhraseGroup> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.studySharedPhrases(verseKey).map { it.toStudyModel() }
    }

    override suspend fun getThemesForVerse(
        verseKey: VerseKey,
        cancel: FfiCancellationToken?,
    ): List<AyahThemePassage> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.themesForVerse(verseKey).map { it.toStudyModel() }
    }

    override suspend fun searchRoot(
        rootText: String,
        cancel: FfiCancellationToken?,
    ): RootSearchResult? = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.searchRoot(rootText)?.toStudyModel()
    }

    override suspend fun searchRootById(
        rootId: Long,
        lemmaId: Long?,
        cancel: FfiCancellationToken?,
    ): RootSearchResult? = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.searchRootById(rootId.toInt(), lemmaId?.toInt())?.toStudyModel()
    }

    override suspend fun searchRootLemmas(
        rootId: Long,
        cancel: FfiCancellationToken?,
    ): List<QuranRootLemmaSummary> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.searchRootById(rootId.toInt(), null)
            ?.lemmas
            .orEmpty()
            .map { it.toStudyModel() }
    }

    override suspend fun searchAllRoots(
        cancel: FfiCancellationToken?,
    ): List<QuranRootSummary> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        repository.searchAllRoots().map { it.toStudyModel() }
    }

    override suspend fun getHighlightPalette(
        cancel: FfiCancellationToken?,
    ): List<HighlightSwatchOption> = withContext(ioDispatcher) {
        checkNotCancelled(cancel)
        val specs = safeSuspend { repository.getVerseHighlightPalette() }
        if (specs.isNullOrEmpty()) StudyHighlightPalette.defaults else StudyHighlightPalette.fromFfi(specs)
    }

    override fun getVerseTajweedSpans(
        verseKey: VerseKey,
        text: String,
        isDarkMode: Boolean,
        rewayah: RewayahId,
    ): List<TajweedColorSpan> {
        if (rewayah != RewayahId.HAFS || text.isBlank()) return emptyList()
        val fromRepo = runCatching {
            repository.analyzeTextTajweedSpans(text, isDarkMode).map { it.toStudySpan() }
        }.getOrNull()
        if (!fromRepo.isNullOrEmpty()) return fromRepo
        return RustTajweedFormatter.analyzeText(
            text = text,
            isDarkMode = isDarkMode,
            tajweedEnabled = true,
            rewayah = rewayah,
        )
    }

    override fun getWordTajweedSpans(
        verseKey: VerseKey,
        wordPosition: Int,
        text: String,
        isDarkMode: Boolean,
        rewayah: RewayahId,
    ): List<TajweedColorSpan> {
        if (rewayah != RewayahId.HAFS || wordPosition <= 0 || text.isBlank()) return emptyList()
        val fromRepo = runCatching {
            repository.analyzeTextTajweedSpans(text, isDarkMode).map { it.toStudySpan() }
        }.getOrNull()
        if (!fromRepo.isNullOrEmpty()) return fromRepo
        return RustTajweedFormatter.analyzeText(
            text = text,
            isDarkMode = isDarkMode,
            tajweedEnabled = true,
            rewayah = rewayah,
        )
    }

    override fun resolveWordAudioUrl(
        verseKey: VerseKey,
        wordPosition: Int,
        rewayah: RewayahId,
        wordText: String?,
        isAyahEnd: Boolean,
    ): String? = WbwAudioResolver.resolveHafsWordAudioUrl(
        verseKey = verseKey,
        wordPosition = wordPosition,
        rewayah = rewayah,
        wordText = wordText,
        isAyahEnd = isAyahEnd,
        urlResolver = { surah, ayah, pos -> repository.wordAudioUrl(surah, ayah, pos) },
    )

    override fun rewayahShortLabel(rewayah: RewayahId, isArabicUi: Boolean): String =
        if (isArabicUi) {
            rewayah.arabicName.substringBefore(" عن ").trim()
        } else {
            rewayah.shortLabel
        }
}

// ── Private UniFFI -> Study UI Projection Mappers ───────────────────────────────

private fun FfiTajweedSpan.toStudySpan(): TajweedColorSpan = TajweedColorSpan(
    ruleId = ruleId.toInt(),
    colorArgb = colorArgb.toInt(),
    startChar = startChar.toInt(),
    endChar = endChar.toInt(),
)

private fun FfiTextDirection.toStudyAppModel(): TextDirection = when (this) {
    FfiTextDirection.LTR -> TextDirection.LTR
    FfiTextDirection.RTL -> TextDirection.RTL
}

private fun FfiVerseTranslation.toRichModel(): RichVerseTranslation = RichVerseTranslation(
    verseKey = verseKey.toAppModel(),
    editionId = editionId,
    editionName = editionName,
    language = language,
    text = text,
    direction = direction.toStudyAppModel(),
    footnotes = footnotes,
)

private fun FfiTafseerSpanKind.toStudyKind(): TafseerInlineKind = when (this) {
    FfiTafseerSpanKind.TEXT -> TafseerInlineKind.TEXT
    FfiTafseerSpanKind.NARRATOR -> TafseerInlineKind.NARRATOR
    FfiTafseerSpanKind.HADITH -> TafseerInlineKind.HADITH
    FfiTafseerSpanKind.QURAN_QUOTE -> TafseerInlineKind.QURAN_QUOTE
    FfiTafseerSpanKind.REFERENCE -> TafseerInlineKind.REFERENCE
}

private fun FfiTafseerInlineSpan.toStudySpan(): TafseerInlineSpan = TafseerInlineSpan(
    kind = kind.toStudyKind(),
    text = text,
)

private fun FfiTafseerSectionNode.toStudyNode(): TafseerSectionNode = when (this) {
    is FfiTafseerSectionNode.Heading -> TafseerSectionNode.Heading(
        level = level.toInt(),
        text = text,
    )
    is FfiTafseerSectionNode.Paragraph -> TafseerSectionNode.Paragraph(
        spans = spans.map { it.toStudySpan() },
    )
}

private fun FfiVerseTafseer.toRichModel(): RichVerseTafseer = RichVerseTafseer(
    editionId = editionId,
    editionName = editionName,
    authorName = authorName.orEmpty(),
    language = language,
    direction = direction.toStudyAppModel(),
    surahNumber = surahNumber.toInt(),
    fromAyah = fromAyah.toInt(),
    toAyah = toAyah.toInt(),
    groupVerseKey = groupVerseKey,
    rawHtml = rawHtml,
    plainText = plainText,
    sections = sections.map { it.toStudyNode() },
)

private fun FfiWbwWord.toStudyAppModel(): WbwWord = WbwWord(
    id = id.toLong(),
    verseKey = verseKey.toAppModel(),
    position = position.toInt(),
    textUthmani = textUthmani,
    textIndoPak = textIndopak,
    translation = translation,
    transliteration = transliteration,
    audioUrl = null, // Never trust raw DB audio_url (includes stop marks); resolve via Rust wordAudioUrl.
)

private fun FfiIrabEntry.toStudyAppModel(): IrabEntry = IrabEntry(
    kind = when (kind) {
        FfiIrabEntryKind.PREFIX -> IrabEntryKind.PREFIX
        FfiIrabEntryKind.STEM -> IrabEntryKind.STEM
        FfiIrabEntryKind.SUFFIX -> IrabEntryKind.SUFFIX
        FfiIrabEntryKind.IMPLIED -> IrabEntryKind.IMPLIED
        FfiIrabEntryKind.PHRASE -> IrabEntryKind.PHRASE
        FfiIrabEntryKind.ALT -> IrabEntryKind.ALT
    },
    label = label,
    text = text,
    spanFrom = spanFrom,
    spanTo = spanTo,
)

private fun FfiMorphFact.toStudyAppModel(): MorphFact = MorphFact(label = label, value = value)

private fun FfiIrabWord.toStudyAppModel(): IrabWord = IrabWord(
    verseKey = verseKey.toAppModel(),
    position = position.toInt(),
    entries = entries.map { it.toStudyAppModel() },
    agreed = agreed,
    morph = morph.map { it.toStudyAppModel() },
)

private fun FfiIrabPassage.toStudyAppModel(): IrabPassage = IrabPassage(
    id = id.toLong(),
    bookId = bookId.toLong(),
    bookNameAr = bookNameAr,
    authorAr = authorAr,
    part = part,
    page = page,
    text = text,
)

private fun FfiGharibEntry.toStudyAppModel(): GharibEntry = GharibEntry(
    verseKey = verseKey.toAppModel(),
    sourceId = sourceId.toLong(),
    ord = ord.toInt(),
    wordFrom = wordFrom?.toInt(),
    wordTo = wordTo?.toInt(),
    tier = tier.toInt(),
    headword = headword,
    gloss = gloss,
    note = note,
    part = part,
    page = page,
)

private fun FfiRasmNote.toStudyAppModel(): RasmNote = RasmNote(
    verseKey = verseKey.toAppModel(),
    wordFrom = wordFrom.toInt(),
    wordTo = wordTo.toInt(),
    imlaei = imlaei,
    kind = when (kind) {
        FfiRasmKind.HADHF -> RasmKind.HADHF
        FfiRasmKind.ZIYADA -> RasmKind.ZIYADA
        FfiRasmKind.BADAL -> RasmKind.BADAL
        FfiRasmKind.HAMZ -> RasmKind.HAMZ
        FfiRasmKind.WASL -> RasmKind.WASL
        FfiRasmKind.FASL -> RasmKind.FASL
    },
    standard = standard,
    mushaf = mushaf,
    markFrom = markFrom?.toInt(),
    markTo = markTo?.toInt(),
    basis = when (basis) {
        FfiRasmBasis.SIGN -> RasmBasis.SIGN
        FfiRasmBasis.RULE -> RasmBasis.RULE
        FfiRasmBasis.REVIEWED -> RasmBasis.REVIEWED
        FfiRasmBasis.UNCONFIRMED -> RasmBasis.UNCONFIRMED
    },
    reviewed = reviewed,
)

private fun FfiReadingGroup.toStudyModel(): ReadingGroup = ReadingGroup(
    kind = when (kind) {
        FfiReadingGroupKind.AS_HAFS -> ReadingGroupKind.AS_HAFS
        FfiReadingGroupKind.DIFFERS -> ReadingGroupKind.DIFFERS
        FfiReadingGroupKind.OMITTED -> ReadingGroupKind.OMITTED
    },
    text = text,
    members = members.map { it.toAppModel() },
)

private fun FfiMemberReadingOverride.toStudyModel(): MemberReadingOverride = MemberReadingOverride(
    rewayah = rewayah.toAppModel(),
    ownText = ownText,
    silahIndices = silahIndices.map { it.toInt() },
    verseEndOverride = verseEndOverride,
    wordCountOverride = wordCountOverride?.toInt(),
)

private fun FfiWordReadingSlot.toStudyModel(): WordReadingSlot = WordReadingSlot(
    verseKey = verseKey.toAppModel(),
    position = position.toInt(),
    wordId = wordId.toLong(),
    texts = texts,
    groups = groups.map { it.toStudyModel() },
    memberOverrides = memberOverrides.map { it.toStudyModel() },
    unnumberedBasmalaMembers = unnumberedBasmalaMembers.map { it.toAppModel() },
)

private fun FfiWordStudyWordsTab.toStudyModel(): WordStudyWordsTabData = WordStudyWordsTabData(
    verseKey = verseKey.toAppModel(),
    wbwWords = wbwWords.map { it.toStudyAppModel() },
    irabWords = irabWords.map { it.toStudyAppModel() },
    gharibEntries = gharibEntries.map { it.toStudyAppModel() },
    rasmNotes = rasmNotes.map { it.toStudyAppModel() },
    rewayahReadings = rewayahReadings.map { it.toStudyModel() },
    transliteration = transliteration,
)

private fun FfiIrabBookPassages.toStudyModel(): IrabBookPassagesGroup = IrabBookPassagesGroup(
    bookId = bookId.toLong(),
    bookNameAr = bookNameAr,
    authorAr = authorAr,
    passages = passages.map { it.toStudyAppModel() },
)

private fun FfiWordStudyBooksTab.toStudyModel(): WordStudyBooksTabData = WordStudyBooksTabData(
    verseKeys = verseKeys.map { it.toAppModel() },
    books = books.map { it.toStudyModel() },
)

private fun FfiWordRange.toStudyAppModel(): WordRange = WordRange(
    from = from.toInt(),
    to = to.toInt(),
)

private fun FfiSimilarVerseMatch.toStudyAppModel(): SimilarVerseMatch = SimilarVerseMatch(
    matchedVerseKey = matchedVerseKey.toAppModel(),
    matchedWordsCount = matchedWordsCount.toInt(),
    coverage = coverage.toInt(),
    score = score.toInt(),
    wordRanges = wordRanges.map { it.toStudyAppModel() },
)

private fun FfiSharedPhraseGroup.toStudyModel(): SharedPhraseGroup = SharedPhraseGroup(
    phraseId = phraseId.toLong(),
    sourceVerseKey = sourceVerseKey.toAppModel(),
    sourceFrom = sourceFrom.toInt(),
    sourceTo = sourceTo.toInt(),
    surahsCount = surahsCount.toInt(),
    ayahsCount = ayahsCount.toInt(),
    totalOccurrences = totalOccurrences.toInt(),
    matches = matches.map { it.toStudyAppModel() },
)

private fun FfiAyahTheme.toStudyModel(): AyahThemePassage = AyahThemePassage(
    themeTitle = theme,
    surahId = surahNumber.toInt(),
    ayahFrom = ayahFrom.toInt(),
    ayahTo = ayahTo.toInt(),
    keywords = keywords,
    totalAyahs = totalAyahs.toInt(),
)

private fun FfiQuranRoot.toStudyModel(): QuranRootSummary = QuranRootSummary(
    id = id.toLong(),
    root = root,
    words = words.toInt(),
    ayahs = ayahs.toInt(),
)

private fun FfiQuranLemma.toStudyModel(): QuranRootLemmaSummary = QuranRootLemmaSummary(
    id = id.toLong(),
    rootId = rootId.toLong(),
    lemma = lemma,
    words = words.toInt(),
    ayahs = ayahs.toInt(),
)

private fun FfiSearchMatchSpan.toStudyAppModel(): SearchMatchSpan = SearchMatchSpan(
    position = position.toInt(),
    length = length.toInt(),
)

private fun FfiSearchHit.toStudyAppModel(): SearchHit = SearchHit(
    verseKey = verseKey.toAppModel(),
    verseIndex = verseIndex.toInt(),
    score = score.toInt(),
    matches = matches.map { it.toStudyAppModel() },
    snippet = snippet,
)

private fun FfiRootSearchHits.toStudyModel(): RootSearchResult = RootSearchResult(
    root = root.toStudyModel(),
    lemmas = lemmas.map { it.toStudyModel() },
    hits = hits.map { it.toStudyAppModel() },
)
