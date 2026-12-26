package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.QuranText

// ═════════════════════════════════════════════════════════════════════════════
// 2. RASM AL-UTHMANI (الرسم العثماني) — Orthography with UTF-16 [markFrom, markTo)
// ═════════════════════════════════════════════════════════════════════════════

/** The shown notes of one word, or of the words one note covers. */
@Immutable
internal data class RasmUnit(
    val wordFrom: Int,
    val wordTo: Int,
    val imlaei: String,
    val notes: List<RasmNote>,
)

/** The confirmed notes (`basis.isShown`) of each word together, in the order of the data. */
internal fun rasmUnits(notes: List<RasmNote>): List<RasmUnit> = notes
    .filter { it.basis.isShown }
    .groupBy { it.wordFrom to it.wordTo.coerceAtLeast(it.wordFrom) }
    .map { (words, unitNotes) ->
        val first = unitNotes.first()
        RasmUnit(words.first, words.second, first.imlaei.ifBlank { first.standard }, unitNotes)
    }

@Composable
fun RasmStudyTab(
    bundle: WordStudyBundle?,
    sources: List<WordStudySource>,
    palette: StudyPalette,
    fontScale: Float,
    isLoading: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val units = remember(bundle) { rasmUnits(bundle?.rasmNotes.orEmpty()) }
    val standardFontFamily = rememberIrabScheherazadeFontFamily()
    val arabicFontFamily = rememberStudyArabicFontFamily(hafsStudyScript())
    val wordText = rememberVerseWordText(bundle?.verseKey)

    if (isLoading && units.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (units.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:wordStudy.rasm.title", "Rasm"),
            message = strings.get("common:status.noResults", "No results found"),
            palette = palette,
            modifier = modifier,
        )
        return
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = "${strings.get("sheets:wordStudy.rasm.title", "Rasm")} (${strings.formatNumber(units.size)})",
            fontSize = 13.sp,
            fontWeight = FontWeight.Bold,
            letterSpacing = 0.sp,
            color = palette.accent,
            modifier = Modifier.semantics { heading() },
        )

        units.forEach { unit ->
            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    WordRangeBadge(from = unit.wordFrom, to = unit.wordTo, palette = palette)
                    RasmUnitBody(unit, wordText, palette, arabicFontFamily, standardFontFamily, fontScale)
                }
            }
        }
        RasmSourceLine(sources, palette)
    }
}

/** Inline Rasm section embedded inside `WordCard` for the focused word. */
@Composable
internal fun InlineWordRasmSection(
    notes: List<RasmNote>,
    sources: List<WordStudySource>,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    fontScale: Float,
    wordText: (Int) -> String? = { null },
    onOpenAllRasm: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val units = remember(notes) { rasmUnits(notes) }
    val standardFontFamily = rememberIrabScheherazadeFontFamily()
    if (units.isEmpty()) return

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        WordSectionTitle(
            title = strings.get("sheets:wordStudy.rasm.title", "Rasm"),
            palette = palette,
            onOpenAll = onOpenAllRasm,
        )
        units.forEach { unit -> RasmUnitBody(unit, wordText, palette, arabicFontFamily, standardFontFamily, fontScale) }
        RasmSourceLine(sources, palette)
    }
}

@Composable
private fun RasmSourceLine(sources: List<WordStudySource>, palette: StudyPalette) {
    val strings = LocalBayaanStrings.current
    val via = sources.firstOrNull()?.via(strings).orEmpty()
    if (via.isBlank()) return
    Text(
        text = strings.format(
            "sheets:wordStudy.rasm.sources",
            mapOf("source" to isolated(via)),
            fallback = "Standard spelling from ${isolated(via)}. Shown for the Hafs text.",
        ),
        fontSize = 11.5.sp,
        lineHeight = 17.sp,
        color = palette.textTertiary,
    )
}

/** The standard spelling with the UTF-16 range `[markFrom, markTo)` of every note marked. */
internal fun highlightRasmImlaei(unit: RasmUnit, accentColor: Color): AnnotatedString = buildAnnotatedString {
    append(unit.imlaei)
    for (note in unit.notes) {
        val start = note.markFrom?.coerceIn(0, unit.imlaei.length) ?: continue
        val end = note.markTo?.coerceIn(start, unit.imlaei.length) ?: continue
        if (end == start) continue
        addStyle(
            SpanStyle(
                color = accentColor,
                background = accentColor.copy(alpha = 0.16f),
            ),
            start,
            end,
        )
    }
}

@Composable
private fun RasmUnitBody(
    unit: RasmUnit,
    wordText: (Int) -> String?,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    standardFontFamily: FontFamily,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    val scale = fontScale.coerceIn(0.85f, 1.4f)
    val mushafText = quoteWords(unit.wordFrom..unit.wordTo, wordText)
    val markedImlaei = remember(unit, palette.accent) { highlightRasmImlaei(unit, palette.accent) }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (mushafText != null) {
            RasmSpellingRow(
                label = strings.get("sheets:wordStudy.rasm.uthmani", "Mushaf"),
                text = AnnotatedString(mushafText),
                fontFamily = arabicFontFamily,
                fontSizeSp = 22f * scale,
                palette = palette,
            )
            HorizontalDivider(color = palette.rowDivider)
        }
        RasmSpellingRow(
            label = strings.get("sheets:wordStudy.rasm.imlaei", "Standard"),
            text = markedImlaei,
            fontFamily = standardFontFamily,
            fontSizeSp = 20f * scale,
            palette = palette,
        )
        unit.notes.forEach { note ->
            Text(
                text = "${rasmKindLocalizedLabel(note.kind, strings)}: ${rasmLocalizedExplanation(note, strings)}",
                fontSize = 13.sp,
                lineHeight = 20.sp,
                letterSpacing = 0.sp,
                color = palette.textSecondary,
            )
        }
    }
}

@Composable
private fun RasmSpellingRow(
    label: String,
    text: AnnotatedString,
    fontFamily: FontFamily,
    fontSizeSp: Float,
    palette: StudyPalette,
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = label,
            fontSize = 12.sp,
            letterSpacing = 0.sp,
            color = palette.textTertiary,
        )
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            QuranText(
                text = text,
                fontFamily = fontFamily,
                fontSizeSp = fontSizeSp,
                letterSpacing = 0.sp,
                color = palette.text,
            )
        }
    }
}

internal fun rasmKindLocalizedLabel(kind: RasmKind, strings: BayaanStrings): String = when (kind) {
    RasmKind.HADHF -> strings.get("sheets:wordStudy.rasm.kind.hadhf", "Omitted (ḥadhf)")
    RasmKind.ZIYADA -> strings.get("sheets:wordStudy.rasm.kind.ziyada", "Added (ziyādah)")
    RasmKind.BADAL -> strings.get("sheets:wordStudy.rasm.kind.badal", "Substituted (badal)")
    RasmKind.HAMZ -> strings.get("sheets:wordStudy.rasm.kind.hamz", "Hamza (hamz)")
    RasmKind.WASL -> strings.get("sheets:wordStudy.rasm.kind.wasl", "Joined (waṣl)")
    RasmKind.FASL -> strings.get("sheets:wordStudy.rasm.kind.fasl", "Separated (faṣl)")
}

internal fun rasmLocalizedExplanation(note: RasmNote, strings: BayaanStrings): String = when (note.kind) {
    RasmKind.HADHF -> strings.format(
        "sheets:wordStudy.rasm.note.hadhf",
        mapOf("letter" to isolated("«${note.standard}»")),
        fallback = "«${note.standard}» is not written in the mushaf.",
    )
    RasmKind.ZIYADA -> strings.format(
        "sheets:wordStudy.rasm.note.ziyada",
        mapOf("letter" to isolated("«${note.mushaf}»")),
        fallback = "The mushaf writes an extra «${note.mushaf}».",
    )
    RasmKind.BADAL -> strings.format(
        "sheets:wordStudy.rasm.note.badal",
        mapOf("standard" to isolated("«${note.standard}»"), "mushaf" to isolated("«${note.mushaf}»")),
        fallback = "«${note.standard}» is written as «${note.mushaf}» in the mushaf.",
    )
    RasmKind.HAMZ -> strings.format(
        "sheets:wordStudy.rasm.note.hamz",
        mapOf("standard" to isolated("«${note.standard}»"), "mushaf" to isolated("«${note.mushaf}»")),
        fallback = "The hamza is written «${note.mushaf}» in the mushaf and «${note.standard}» in the standard spelling.",
    )
    RasmKind.WASL -> strings.get(
        "sheets:wordStudy.rasm.note.wasl",
        "Written as one word in the mushaf; the standard spelling separates it.",
    )
    RasmKind.FASL -> strings.get(
        "sheets:wordStudy.rasm.note.fasl",
        "Written apart in the mushaf; the standard spelling joins the words.",
    )
}
