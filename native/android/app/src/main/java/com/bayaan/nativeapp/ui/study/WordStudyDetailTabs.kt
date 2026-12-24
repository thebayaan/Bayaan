package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.rememberArabicUiFontFamily
import kotlinx.coroutines.CancellationException

private const val LONG_GHARIB_GLOSS_LIMIT = 400
private const val INITIAL_PHRASE_MATCHES_VISIBLE = 10
private const val INITIAL_SIMILAR_VERSES_VISIBLE = 20
private const val ROOT_SEARCH_PAGE_SIZE = 30

// ═════════════════════════════════════════════════════════════════════════════
// 1. GHARIB AL-QURAN (غريب القرآن) — Rare & Classical Word Definitions
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun GharibStudyTab(
    bundle: WordStudyBundle?,
    sources: List<WordStudySource>,
    palette: StudyPalette,
    fontScale: Float,
    isLoading: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val entries = bundle?.gharibEntries.orEmpty()
    val sourcesById = remember(sources, bundle) {
        (sources + bundle?.sources.orEmpty()).associateBy { it.id }
    }
    val arabicFontFamily = rememberStudyArabicFontFamily(hafsStudyScript())
    val wordText = rememberVerseWordText(bundle?.verseKey)

    if (isLoading && entries.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (entries.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:wordStudy.gharib.title", "Arabic meaning"),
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
            text = "${strings.get("sheets:wordStudy.gharib.title", "Arabic meaning")} (${strings.formatNumber(entries.size)})",
            fontSize = 13.sp,
            fontWeight = FontWeight.Bold,
            letterSpacing = 0.sp,
            color = palette.accent,
            modifier = Modifier.semantics { heading() },
        )

        entries.forEach { entry ->
            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    entry.wordFrom?.let { from ->
                        WordRangeBadge(from = from, to = entry.wordTo ?: from, palette = palette)
                    }
                    GharibEntryBody(
                        entry = entry,
                        source = sourcesById[entry.sourceId],
                        // An entry placed on no word has only the book's own heading to name it.
                        quote = if (entry.wordFrom == null) null else gharibQuote(entry, includeSingleWord = true, wordText),
                        heading = entry.headword.takeIf { entry.wordFrom == null },
                        palette = palette,
                        arabicFontFamily = arabicFontFamily,
                        fontScale = fontScale,
                    )
                }
            }
        }
        GharibSourcesLine(entries, sourcesById, palette)
    }
}

/** Inline Gharib section embedded inside `WordCard` for the focused word. */
@Composable
internal fun InlineWordGharibSection(
    entries: List<GharibEntry>,
    sources: List<WordStudySource>,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    fontScale: Float,
    wordText: (Int) -> String? = { null },
    onOpenAllGharib: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val sourcesById = remember(sources) { sources.associateBy { it.id } }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        WordSectionTitle(
            title = strings.get("sheets:wordStudy.gharib.title", "Arabic meaning"),
            palette = palette,
            onOpenAll = onOpenAllGharib,
        )
        entries.forEachIndexed { index, entry ->
            if (index > 0) HorizontalDivider(color = palette.rowDivider)
            GharibEntryBody(
                entry = entry,
                source = sourcesById[entry.sourceId],
                quote = gharibQuote(entry, includeSingleWord = false, wordText),
                heading = null,
                palette = palette,
                arabicFontFamily = arabicFontFamily,
                fontScale = fontScale,
            )
        }
        GharibSourcesLine(entries, sourcesById, palette)
    }
}

/**
 * The mushaf's own words an entry explains. The book's spelling of them is never shown as Quran text;
 * null when a word is unknown, or for one word unless [includeSingleWord].
 */
internal fun gharibQuote(
    entry: GharibEntry,
    includeSingleWord: Boolean,
    wordText: (Int) -> String?,
): String? {
    val from = entry.wordFrom ?: return null
    val to = (entry.wordTo ?: from).coerceAtLeast(from)
    if (to == from && !includeSingleWord) return null
    return quoteWords(from..to, wordText)
}

/** [text] cut near [max] characters at a space, with an ellipsis (`word-study/text.ts` `cutText`). */
internal fun cutText(text: String, max: Int): String {
    if (text.length <= max) return text
    val space = text.lastIndexOf(' ', max)
    return "${text.take(if (space > max * 0.75f) space else max).trimEnd()}…"
}

@Composable
private fun GharibEntryBody(
    entry: GharibEntry,
    source: WordStudySource?,
    quote: String?,
    heading: String?,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    fontScale: Float,
) {
    val arabicUiFont = rememberArabicUiFontFamily()
    val scale = fontScale.coerceIn(0.85f, 1.4f)
    val isLong = entry.gloss.length > LONG_GHARIB_GLOSS_LIMIT
    var isOpen by remember(entry) { mutableStateOf(false) }

    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(
                    text = buildAnnotatedString {
                        if (quote != null) {
                            withStyle(SpanStyle(fontWeight = FontWeight.Bold, fontFamily = arabicFontFamily)) {
                                append("«$quote» ")
                            }
                        } else if (!heading.isNullOrBlank()) {
                            withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append("$heading: ") }
                        }
                        append(if (isLong && !isOpen) cutText(entry.gloss, LONG_GHARIB_GLOSS_LIMIT) else entry.gloss)
                    },
                    fontFamily = arabicUiFont,
                    fontSize = (14.5f * scale).sp,
                    lineHeight = (24f * scale).sp,
                    letterSpacing = 0.sp,
                    color = palette.text,
                    modifier = Modifier.fillMaxWidth(),
                )
                if (entry.note.isNotBlank()) {
                    Text(
                        text = entry.note,
                        fontFamily = arabicUiFont,
                        fontSize = 13.5.sp,
                        lineHeight = 22.sp,
                        letterSpacing = 0.sp,
                        color = palette.textSecondary,
                    )
                }
                if (source != null) {
                    Text(
                        text = "${source.nameAr} — ${source.authorAr}",
                        fontFamily = arabicUiFont,
                        fontSize = 11.5.sp,
                        letterSpacing = 0.sp,
                        color = palette.textTertiary,
                    )
                }
            }
        }
        if (isLong) ShowMoreButton(isOpen = isOpen, palette = palette, onToggle = { isOpen = !isOpen })
    }
}

@Composable
private fun GharibSourcesLine(
    entries: List<GharibEntry>,
    sourcesById: Map<Long, WordStudySource>,
    palette: StudyPalette,
) {
    val strings = LocalBayaanStrings.current
    entries.mapNotNull { sourcesById[it.sourceId]?.via(strings) }
        .filter { it.isNotBlank() }
        .distinct()
        .forEach { via ->
            Text(
                text = strings.format(
                    "sheets:wordStudy.gharib.sources",
                    mapOf("source" to isolated(via)),
                    fallback = "Text from ${isolated(via)}.",
                ),
                fontSize = 11.5.sp,
                lineHeight = 17.sp,
                color = palette.textTertiary,
            )
        }
}

private fun WordStudySource.via(strings: BayaanStrings): String =
    if (strings.isRtl) viaAr.ifBlank { viaEn } else viaEn.ifBlank { viaAr }

/** Wraps a value in Unicode isolates, so text of the other direction does not move what is around it. */
private fun isolated(value: String): String = "\u2068$value\u2069"

/** Show more / Show less, saying to a screen reader whether the text is open. */
@Composable
internal fun ShowMoreButton(isOpen: Boolean, palette: StudyPalette, onToggle: () -> Unit) {
    val strings = LocalBayaanStrings.current
    Box(
        contentAlignment = Alignment.CenterStart,
        modifier = Modifier
            .heightIn(min = 44.dp)
            .clickable(role = Role.Button, onClick = onToggle)
            .expandable(isOpen, onToggle),
    ) {
        Text(
            text = if (isOpen) {
                strings.get("common:actions.showLess", "Show less")
            } else {
                strings.get("common:actions.showMore", "Show more")
            },
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = 0.sp,
            color = palette.accent,
        )
    }
}

/** Expanded or collapsed, which TalkBack says in its own language. */
internal fun Modifier.expandable(isOpen: Boolean, onToggle: () -> Unit): Modifier = semantics {
    if (isOpen) {
        collapse { onToggle(); true }
    } else {
        expand { onToggle(); true }
    }
}

/** Title of a word card's section, a heading, with a button to the verse's whole list. */
@Composable
internal fun WordSectionTitle(
    title: String,
    palette: StudyPalette,
    overline: Boolean = false,
    onOpenAll: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = if (overline) title.uppercase() else title,
            fontSize = if (overline) 12.sp else 14.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = if (overline && strings.allowsLetterSpacing) 0.8.sp else 0.sp,
            color = if (overline) palette.textSecondary.copy(alpha = 0.80f) else palette.accent,
            modifier = Modifier
                .weight(1f)
                .semantics { heading() },
        )
        if (onOpenAll != null) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(44.dp)
                    .clickable(role = Role.Button, onClick = onOpenAll),
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowForward,
                    contentDescription = "$title: ${strings.get("common:actions.seeAll", "See All")}",
                    tint = palette.accent,
                    modifier = Modifier.size(16.dp),
                )
            }
        }
    }
}

@Composable
private fun WordRangeBadge(from: Int, to: Int, palette: StudyPalette) {
    val strings = LocalBayaanStrings.current
    Surface(shape = RoundedCornerShape(6.dp), color = palette.pillBackground) {
        Text(
            text = wordRangeLabel(from, to, strings),
            fontSize = 11.sp,
            color = palette.textSecondary,
            modifier = Modifier.padding(horizontal = 7.dp, vertical = 3.dp),
        )
    }
}

/** The DigitalKhatt edition Hafs words are drawn in, from the reader's mushaf. */
@Composable
private fun hafsStudyScript(): MushafScript = studyArabicScript(rememberStudyTextSettings().script, RewayahId.HAFS)

/** The mushaf's text of a word of [verseKey], by word-by-word position. */
@Composable
private fun rememberVerseWordText(verseKey: VerseKey?): (Int) -> String? {
    val texts = rememberHafsWordTexts(remember(verseKey) { setOfNotNull(verseKey) })[verseKey].orEmpty()
    return { position -> texts[position] }
}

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
                fontWeight = FontWeight.Bold,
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
            Text(
                text = text,
                fontFamily = fontFamily,
                fontSize = fontSizeSp.sp,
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

// ═════════════════════════════════════════════════════════════════════════════
// 3. QIRA'AT / 8 REWAYAT READINGS (`mushafVerseReadings`)
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun ReadingsStudyTab(
    verseKey: VerseKey,
    readings: List<WordReadingSlot>,
    currentRewayah: RewayahId,
    palette: StudyPalette,
    fontScale: Float,
    isLoading: Boolean = false,
    rewayahShortLabel: (RewayahId) -> String = { it.displayName },
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val script = rememberStudyTextSettings().script
    val currentWords = rememberRewayahWords(verseKey, currentRewayah)
    val state = rememberVerseReadings(verseKey, readings)
    val slots = (state as? VerseReadingsState.Ready)?.slots.orEmpty()
    val shown = remember(slots) { slots.map { readingOf(it, slots) } }

    if (state == VerseReadingsState.Loading || (isLoading && shown.isEmpty())) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (shown.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:wordReadings.title", "Readings"),
            message = if (state is VerseReadingsState.Failed) {
                strings.get("sheets:wordReadings.loadFailed", "Couldn't load the readings.")
            } else {
                strings.get("sheets:wordReadings.alike", "Read the same way in all 8 rewayat")
            },
            palette = palette,
            modifier = modifier,
        )
        return
    }

    val differingCount = shown.count { it.differs }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            text = if (differingCount > 0) {
                "${strings.get("sheets:wordReadings.differs", "Read differently across the rewayat")} (${strings.formatNumber(differingCount)})"
            } else {
                strings.get("sheets:wordReadings.alike", "Read the same way in all 8 rewayat")
            },
            fontSize = 12.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.textSecondary,
            modifier = Modifier.semantics { heading() },
        )

        shown.forEach { reading ->
            val position = wbwPositionOf(verseKey, reading.slot?.position ?: return@forEach)
            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = wordReference(verseKey, position, currentRewayah, strings),
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.textTertiary,
                    )
                    WordReadingBody(
                        reading = reading,
                        currentRewayah = currentRewayah,
                        currentOwnText = ownWordText(currentWords, reading.slotPositions),
                        script = script,
                        palette = palette,
                        fontScale = fontScale,
                    )
                }
            }
        }

        ReadingsFooter(palette)
    }
}

/** "2:255 · word 3", or "Hafs 2:255 · word 3" beside another rewayah: word positions are of the Hafs verse. */
internal fun wordReference(
    verseKey: VerseKey,
    position: Int,
    rewayah: RewayahId,
    strings: BayaanStrings,
): String {
    val verse = hafsVerseRef(strings.localizeDigits(verseKey.asKeyString()), rewayah, strings)
    val number = strings.formatNumber(position)
    return strings.format(
        "sheets:wordView.wordRef",
        mapOf("verse" to verse, "n" to number),
        fallback = "$verse · word $number",
    )
}

// ═════════════════════════════════════════════════════════════════════════════
// 4. SIMILAR VERSES ('similar' — DISTINCT from Shared Phrases / Mutashabihat!)
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun SimilarVersesStudyTab(
    sourceVerseKey: VerseKey,
    matches: List<SimilarVerseMatch>,
    verseArabicPreviews: Map<VerseKey, String>,
    rewayah: RewayahId,
    palette: StudyPalette,
    isLoading: Boolean = false,
    rewayahShortLabel: String = rewayah.displayName,
    textFailed: Boolean = false,
    script: MushafScript = MushafScript.MADANI_1421,
    allahNameColor: Color? = null,
    findAllahNames: (String) -> List<IntRange> = { emptyList() },
    onRetry: () -> Unit = {},
    onJumpToVerse: (VerseKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberStudyArabicFontFamily(script)
    val filteredMatches = remember(matches, sourceVerseKey) {
        matches.filter { it.matchedVerseKey != sourceVerseKey }
    }
    var showAll by remember(sourceVerseKey) { mutableStateOf(false) }

    if (isLoading && filteredMatches.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (filteredMatches.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:verseActions.similarVerses", "Similar Verses"),
            message = strings.get("sheets:similar.empty", "No similar verses found for this ayah."),
            palette = palette,
            modifier = modifier,
        )
        return
    }

    val visibleMatches = if (showAll) filteredMatches else filteredMatches.take(INITIAL_SIMILAR_VERSES_VISIBLE)

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (textFailed) RewayahTextFailedNotice(rewayahShortLabel, palette, onRetry)

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(
                imageVector = BayaanMushafIcons.MirrorWaves,
                contentDescription = null,
                tint = palette.accent,
                modifier = Modifier.size(16.dp),
            )
            Text(
                text = "${strings.get("sheets:similar.similarWording", "SIMILAR WORDING")} (${strings.formatNumber(filteredMatches.size)})",
                fontSize = 10.5.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = if (strings.allowsLetterSpacing) 1.2.sp else 0.sp,
                color = palette.textTertiary,
            )
        }

        visibleMatches.forEach { match ->
            val targetSurah = RustQuranMetadata.surahById(match.matchedVerseKey.surah)
            val surahDisplay = if (strings.isRtl) {
                targetSurah?.nameArabic ?: "سورة ${match.matchedVerseKey.surah}"
            } else {
                targetSurah?.name ?: "Surah ${match.matchedVerseKey.surah}"
            }
            val targetArabic = verseArabicPreviews[match.matchedVerseKey].orEmpty()
            val shownArabic = remember(targetArabic, allahNameColor, findAllahNames) {
                withAllahNames(AnnotatedString(targetArabic), allahNameColor, findAllahNames)
            }

            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(role = Role.Button) { onJumpToVerse(match.matchedVerseKey) }
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = "$surahDisplay · ${hafsVerseRef(strings.localizeDigits(match.matchedVerseKey.asKeyString()), rewayah, strings)}",
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.text,
                    )
                    if (targetArabic.isNotBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            Text(
                                text = shownArabic,
                                fontFamily = arabicFontFamily,
                                fontSize = 17.sp,
                                lineHeight = 30.sp,
                                letterSpacing = 0.sp,
                                color = palette.textSecondary,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }
                }
            }
        }

        if (filteredMatches.size > INITIAL_SIMILAR_VERSES_VISIBLE) {
            Surface(
                shape = RoundedCornerShape(10.dp),
                color = palette.pillBackground,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button) { showAll = !showAll },
            ) {
                Box(
                    modifier = Modifier.padding(vertical = 10.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = moreOrLessLabel(
                            expanded = showAll,
                            remaining = filteredMatches.size - INITIAL_SIMILAR_VERSES_VISIBLE,
                            strings = strings,
                        ),
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.text,
                    )
                }
            }
        }
    }
}

private fun moreOrLessLabel(expanded: Boolean, remaining: Int, strings: BayaanStrings): String =
    if (expanded) {
        strings.get("common:actions.showLess", "Show less")
    } else {
        strings.plural(
            "sheets:similar.more",
            count = remaining.toLong(),
            params = mapOf("count" to strings.formatNumber(remaining)),
            fallback = "+$remaining more",
        )
    }

/** [text] with the divine names [findNames] finds (code point ranges) in [color]; unchanged when off. */
internal fun withAllahNames(
    text: AnnotatedString,
    color: Color?,
    findNames: (String) -> List<IntRange>,
): AnnotatedString {
    if (color == null || text.isEmpty()) return text
    val names = findNames(text.text)
    if (names.isEmpty()) return text
    val length = text.text.codePointCount(0, text.length)
    return buildAnnotatedString {
        append(text)
        for (name in names) {
            val start = name.first.coerceIn(0, length)
            val end = (name.last + 1).coerceIn(start, length)
            addStyle(
                SpanStyle(color = color),
                text.text.offsetByCodePoints(0, start),
                text.text.offsetByCodePoints(0, end),
            )
        }
    }
}

/** Says that a rewayah's text could not be read; another rewayah's text is never shown instead. */
@Composable
private fun RewayahTextFailedNotice(
    rewayahShortLabel: String,
    palette: StudyPalette,
    onRetry: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    StudyCard(palette = palette) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = strings.format(
                    "sheets:verseActions.loadFailed",
                    mapOf("rewayah" to rewayahShortLabel),
                    fallback = "Couldn't load the $rewayahShortLabel text.",
                ),
                fontSize = 13.sp,
                color = palette.textSecondary,
            )
            Text(
                text = strings.get("common:actions.tryAgain", "Try again"),
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
                modifier = Modifier
                    .clickable(role = Role.Button, onClick = onRetry)
                    .padding(horizontal = 12.dp, vertical = 8.dp),
            )
        }
    }
}

// ═════════════════════════════════════════════════════════════════════════════
// 5. SHARED PHRASES ('phrases' / Mutashabihat — NEVER merged with 'similar'!)
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun SharedPhrasesStudyTab(
    sourceVerseKey: VerseKey,
    phraseTexts: Map<Long, String>,
    phraseGroups: List<SharedPhraseGroup>,
    verseArabicPreviews: Map<VerseKey, String>,
    previewTajweed: Map<VerseKey, TajweedSpanSet>,
    rewayah: RewayahId,
    tajweedEnabled: Boolean,
    palette: StudyPalette,
    isLoading: Boolean = false,
    rewayahShortLabel: String = rewayah.displayName,
    textFailed: Boolean = false,
    script: MushafScript = MushafScript.MADANI_1421,
    allahNameColor: Color? = null,
    findAllahNames: (String) -> List<IntRange> = { emptyList() },
    onRetry: () -> Unit = {},
    onRequestPreview: (VerseKey) -> Unit = {},
    onJumpToVerse: (VerseKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberStudyArabicFontFamily(script)
    val nonEmptyGroups = remember(phraseGroups, sourceVerseKey) {
        phraseGroups.filter { g -> g.matches.any { it.matchedVerseKey != sourceVerseKey } }
    }
    var expandedPhrases by remember(sourceVerseKey) { mutableStateOf<Set<Long>>(emptySet()) }
    var expandedVerses by remember(sourceVerseKey) { mutableStateOf<Set<String>>(emptySet()) }

    if (isLoading && nonEmptyGroups.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (nonEmptyGroups.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:verseActions.sharedPhrases", "Shared Phrases"),
            message = strings.get("sheets:similar.empty", "No shared phrases found for this ayah."),
            palette = palette,
            modifier = modifier,
        )
        return
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (textFailed) RewayahTextFailedNotice(rewayahShortLabel, palette, onRetry)

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(
                imageVector = BayaanMushafIcons.ChainLinks,
                contentDescription = null,
                tint = palette.accent,
                modifier = Modifier.size(16.dp),
            )
            Text(
                text = strings.get("sheets:similar.sharedPhrases", "SHARED PHRASES"),
                fontSize = 10.5.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = if (strings.allowsLetterSpacing) 1.2.sp else 0.sp,
                color = palette.textTertiary,
            )
        }

        nonEmptyGroups.forEach { group ->
            val otherMatches = remember(group, sourceVerseKey) {
                group.matches.filter { it.matchedVerseKey != sourceVerseKey }
            }
            val phraseText = phraseTexts[group.phraseId].orEmpty()
            val shownPhrase = remember(phraseText, allahNameColor, findAllahNames) {
                withAllahNames(AnnotatedString(phraseText), allahNameColor, findAllahNames)
            }
            val showAllMatches = group.phraseId in expandedPhrases
            val visibleMatches = if (showAllMatches) {
                otherMatches
            } else {
                otherMatches.take(INITIAL_PHRASE_MATCHES_VISIBLE)
            }

            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (phraseText.isNotBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            Text(
                                text = shownPhrase,
                                fontFamily = arabicFontFamily,
                                fontSize = 19.sp,
                                lineHeight = 32.sp,
                                fontWeight = FontWeight.SemiBold,
                                letterSpacing = 0.sp,
                                color = palette.text,
                                modifier = Modifier.fillMaxWidth(),
                            )
                        }
                    }

                    Text(
                        text = strings.plural(
                            "sheets:similar.foundIn",
                            count = group.totalOccurrences.toLong(),
                            params = mapOf("count" to strings.formatNumber(group.totalOccurrences)),
                            fallback = "Found in ${group.totalOccurrences} verses",
                        ),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.accent,
                    )

                    visibleMatches.forEachIndexed { idx, match ->
                        if (idx > 0) HorizontalDivider(color = palette.rowDivider)
                        val expandKey = "${group.phraseId}:${match.matchedVerseKey.asKeyString()}"
                        val isOpen = expandKey in expandedVerses
                        val targetSurah = RustQuranMetadata.surahById(match.matchedVerseKey.surah)
                        val surahName = if (strings.isRtl) {
                            targetSurah?.nameArabic ?: "سورة ${match.matchedVerseKey.surah}"
                        } else {
                            targetSurah?.name ?: "Surah ${match.matchedVerseKey.surah}"
                        }
                        val previewArabic = verseArabicPreviews[match.matchedVerseKey].orEmpty()

                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable(role = Role.Button) {
                                        expandedVerses = if (isOpen) {
                                            expandedVerses - expandKey
                                        } else {
                                            if (previewArabic.isBlank()) onRequestPreview(match.matchedVerseKey)
                                            expandedVerses + expandKey
                                        }
                                    }
                                    .padding(vertical = 4.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    modifier = Modifier.weight(1f),
                                ) {
                                    Icon(
                                        imageVector = if (isOpen) {
                                            Icons.Filled.KeyboardArrowUp
                                        } else {
                                            Icons.Filled.KeyboardArrowDown
                                        },
                                        contentDescription = null,
                                        tint = palette.textSecondary,
                                        modifier = Modifier.size(16.dp),
                                    )
                                    Text(
                                        text = hafsVerseRef(
                                            strings.localizeDigits(match.matchedVerseKey.asKeyString()),
                                            rewayah,
                                            strings,
                                        ),
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = palette.accent,
                                    )
                                    Text(
                                        text = surahName,
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = palette.text,
                                    )
                                }
                            }

                            if (isOpen) {
                                if (previewArabic.isNotBlank()) {
                                    val spans = previewTajweed[match.matchedVerseKey]
                                        ?.forTheme(palette.isDark)
                                        .orEmpty()
                                    val formatted = remember(
                                        previewArabic,
                                        spans,
                                        tajweedEnabled,
                                        rewayah,
                                        palette.text,
                                        allahNameColor,
                                        findAllahNames,
                                    ) {
                                        withAllahNames(
                                            RustTajweedFormatter.applySpans(
                                                text = previewArabic,
                                                spans = spans,
                                                defaultColor = palette.text,
                                                tajweedEnabled = tajweedEnabled,
                                                rewayah = rewayah,
                                            ),
                                            allahNameColor,
                                            findAllahNames,
                                        )
                                    }
                                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                                        Text(
                                            text = formatted,
                                            fontFamily = arabicFontFamily,
                                            fontSize = 18.sp,
                                            lineHeight = 31.sp,
                                            letterSpacing = 0.sp,
                                            color = palette.text,
                                            modifier = Modifier.fillMaxWidth(),
                                        )
                                    }
                                }
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.End,
                                ) {
                                    Surface(
                                        shape = RoundedCornerShape(8.dp),
                                        color = palette.accent.copy(alpha = 0.14f),
                                        modifier = Modifier.clickable(role = Role.Button) {
                                            onJumpToVerse(match.matchedVerseKey)
                                        },
                                    ) {
                                        Row(
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                        ) {
                                            Text(
                                                text = strings.get("sheets:similar.goToVerse", "Go to verse"),
                                                fontSize = 12.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = palette.accent,
                                            )
                                            Icon(
                                                imageVector = Icons.AutoMirrored.Filled.ArrowForward,
                                                contentDescription = null,
                                                tint = palette.accent,
                                                modifier = Modifier.size(13.dp),
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if (otherMatches.size > INITIAL_PHRASE_MATCHES_VISIBLE) {
                        Text(
                            text = moreOrLessLabel(
                                expanded = showAllMatches,
                                remaining = otherMatches.size - INITIAL_PHRASE_MATCHES_VISIBLE,
                                strings = strings,
                            ),
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.accent,
                            modifier = Modifier
                                .clickable(role = Role.Button) {
                                    expandedPhrases = if (showAllMatches) {
                                        expandedPhrases - group.phraseId
                                    } else {
                                        expandedPhrases + group.phraseId
                                    }
                                }
                                .padding(vertical = 4.dp),
                        )
                    }
                }
            }
        }
    }
}

// ═════════════════════════════════════════════════════════════════════════════
// 6. AYAH THEMES (موضوعات الآيات) — Strictly from Rust `themesForVerse`
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun AyahThemesStudyTab(
    themes: List<AyahThemePassage>,
    palette: StudyPalette,
    isLoading: Boolean = false,
    onJumpToVerse: (VerseKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current

    if (isLoading && themes.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (themes.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:verseActions.theme", "Theme"),
            message = strings.get("sheets:themeContent.empty", "No thematic data for this verse."),
            palette = palette,
            modifier = modifier,
        )
        return
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        themes.forEach { passage ->
            val surah = RustQuranMetadata.surahById(passage.surahId)
            val surahName = if (strings.isRtl) {
                surah?.nameArabic ?: "سورة ${passage.surahId}"
            } else {
                surah?.name ?: "Surah ${passage.surahId}"
            }

            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = passage.themeTitle,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.text,
                )

                // Exact `ThemeContent.tsx` 3-row info card (Surah, Passage, Verses)
                StudyCard(palette = palette, cornerRadiusDp = 14) {
                    ThemeInfoRow(
                        label = strings.get("common:terms.surah", "Surah"),
                        value = surahName,
                        palette = palette,
                    )
                    HorizontalDivider(
                        color = palette.rowDivider,
                        modifier = Modifier.padding(horizontal = 14.dp),
                    )
                    ThemeInfoRow(
                        label = strings.get("sheets:themeContent.passage", "Passage"),
                        value = strings.localizeDigits(passage.passageRangeLabel),
                        palette = palette,
                        onClick = { onJumpToVerse(passage.startVerseKey) },
                    )
                    HorizontalDivider(
                        color = palette.rowDivider,
                        modifier = Modifier.padding(horizontal = 14.dp),
                    )
                    ThemeInfoRow(
                        label = strings.get("sheets:themeContent.verses", "Verses"),
                        value = strings.formatNumber(passage.verseCount),
                        palette = palette,
                    )
                }
            }
        }
    }
}

@Composable
private fun ThemeInfoRow(
    label: String,
    value: String,
    palette: StudyPalette,
    onClick: (() -> Unit)? = null,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.clickable(role = Role.Button, onClick = onClick) else Modifier)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = label,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.Medium,
            color = palette.textTertiary,
        )
        Text(
            text = value,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.text.copy(alpha = 0.85f),
        )
    }
}

// ═════════════════════════════════════════════════════════════════════════════
// 7. ROOT EXPLORER (`searchRoot` / `searchRootById` / `searchRootLemmas`)
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun RootExplorerStudyTab(
    target: RootSearchTarget?,
    result: RootSearchResult?,
    selectedLemmaId: Long?,
    arabicPreviews: Map<VerseKey, String>,
    rewayah: RewayahId,
    tajweedEnabled: Boolean,
    palette: StudyPalette,
    isLoading: Boolean,
    onSelectLemma: (Long?) -> Unit,
    onRequestMorePreviews: (List<VerseKey>) -> Unit,
    onJumpToVerse: (VerseKey) -> Unit,
    /** Opens an ayah on its matched words (Hafs positions); without it only the ayah is named. */
    onOpenHit: ((VerseKey, Set<Int>) -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberStudyArabicFontFamily(hafsStudyScript())
    var visibleCount by remember(result?.root?.id, selectedLemmaId) {
        mutableIntStateOf(ROOT_SEARCH_PAGE_SIZE)
    }

    if (isLoading && result == null) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (result == null) {
        val label = target?.rootText.orEmpty()
        EmptyStudyState(
            title = strings.get("sheets:verseActions.rootSearch", "Root search"),
            message = if (label.isNotBlank()) {
                strings.format(
                    "reader:quranSearch.noRoot",
                    mapOf("root" to isolated(label)),
                    fallback = "No root “$label” in the Quran",
                )
            } else {
                strings.get("common:status.noResults", "No results found")
            },
            palette = palette,
            modifier = modifier,
        )
        return
    }

    val visibleHits = remember(result.hits, visibleCount) {
        result.hits.take(visibleCount)
    }

    val units = rememberSurahUnits(rewayah, remember(visibleHits) { visibleHits.map { it.verseKey.surah }.distinct() })

    LaunchedEffect(visibleHits) {
        val missing = visibleHits.map { it.verseKey }.filter { it !in arabicPreviews }
        if (missing.isNotEmpty()) {
            onRequestMorePreviews(missing)
        }
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Root summary card (root letters + total word & ayah counts)
        StudyCard(palette = palette) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = MORPH_ROOT_LABEL,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        letterSpacing = 0.sp,
                        color = palette.textTertiary,
                    )
                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                        Text(
                            text = result.root.root,
                            fontFamily = arabicFontFamily,
                            fontSize = 24.sp,
                            fontWeight = FontWeight.Bold,
                            letterSpacing = 0.sp,
                            color = palette.accent,
                        )
                    }
                }
                Text(
                    text = rootSummary(result.root, strings),
                    fontSize = 12.sp,
                    color = palette.textSecondary,
                )
                if (rewayah != RewayahId.HAFS) {
                    Text(
                        text = strings.get("reader:quranSearch.hafsNote", "Searched in the Hafs text"),
                        fontSize = 11.5.sp,
                        color = palette.textTertiary,
                    )
                }
            }
        }

        // Lemma filter chips (tapping calls Rust `searchRootById(rootId, lemmaId)`)
        if (result.lemmas.isNotEmpty()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .selectableGroup()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                val allForms = strings.get("reader:quranSearch.allForms", "All forms")
                LemmaChip(
                    name = allForms,
                    words = result.root.words,
                    isSelected = selectedLemmaId == null,
                    palette = palette,
                    onClick = { onSelectLemma(null) },
                )
                result.lemmas.forEach { lemma ->
                    LemmaChip(
                        name = lemma.lemma?.takeIf { it.isNotBlank() }
                            ?: strings.get("reader:quranSearch.otherForms", "Other forms"),
                        words = lemma.words,
                        isSelected = selectedLemmaId == lemma.id,
                        palette = palette,
                        onClick = { onSelectLemma(lemma.id) },
                    )
                }
            }
        }

        if (isLoading) {
            StudyLoadingBox(palette)
        } else if (visibleHits.isEmpty()) {
            EmptyStudyState(
                title = result.root.root,
                message = strings.get("common:status.noResults", "No results found"),
                palette = palette,
            )
        } else {
            visibleHits.forEach { hit ->
                RootOccurrenceCard(
                    hit = hit,
                    arabicText = arabicPreviews[hit.verseKey] ?: hit.snippet.orEmpty(),
                    tajweedEnabled = tajweedEnabled,
                    palette = palette,
                    arabicFontFamily = arabicFontFamily,
                    label = rootHitLabel(hit, units[hit.verseKey.surah], rewayah, strings),
                    onJump = {
                        if (onOpenHit != null) {
                            onOpenHit(hit.verseKey, hit.matchedPositions())
                        } else {
                            onJumpToVerse(hit.verseKey)
                        }
                    },
                )
            }

            if (result.hits.size > visibleCount) {
                val remaining = result.hits.size - visibleCount
                Surface(
                    shape = RoundedCornerShape(10.dp),
                    color = palette.pillBackground,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(role = Role.Button) { visibleCount += ROOT_SEARCH_PAGE_SIZE },
                ) {
                    Box(
                        modifier = Modifier.padding(vertical = 10.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = strings.plural(
                                "sheets:similar.more",
                                count = remaining.toLong(),
                                params = mapOf("count" to strings.formatNumber(remaining)),
                                fallback = "+$remaining more",
                            ),
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.text,
                        )
                    }
                }
            }
        }
    }
}

private fun rootSummary(root: QuranRootSummary, strings: BayaanStrings): String {
    val words = wordCountLabel(root.words, strings)
    val ayahs = strings.plural(
        "reader:quranSearch.inAyahCount",
        count = root.ayahs.toLong(),
        params = mapOf("count" to strings.formatNumber(root.ayahs)),
        fallback = "${root.ayahs} ayahs",
    )
    return strings.format(
        "reader:quranSearch.rootSummary",
        mapOf("words" to words, "ayahs" to ayahs),
        fallback = "$words in $ayahs",
    )
}

private fun wordCountLabel(words: Int, strings: BayaanStrings): String = strings.plural(
    "reader:quranSearch.wordCount",
    count = words.toLong(),
    params = mapOf("count" to strings.formatNumber(words)),
    fallback = "$words words",
)

/** A form of the root and how many of the root's words have it. */
@Composable
private fun LemmaChip(
    name: String,
    words: Int,
    isSelected: Boolean,
    palette: StudyPalette,
    onClick: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    // A lemma can carry the corpus's homonym number.
    val shownName = strings.localizeDigits(name)
    val wordCount = wordCountLabel(words, strings)
    val spoken = strings.format(
        "reader:quranSearch.lemmaChip",
        mapOf("lemma" to shownName, "words" to wordCount),
        fallback = "$shownName, $wordCount",
    )
    Surface(
        shape = RoundedCornerShape(999.dp),
        color = if (isSelected) palette.text else palette.cardBackground,
        border = BorderStroke(1.dp, if (isSelected) palette.text else palette.cardBorder),
        modifier = Modifier
            .selectable(selected = isSelected, role = Role.Tab, onClick = onClick)
            .semantics { contentDescription = spoken },
    ) {
        Text(
            text = "$shownName ${strings.formatNumber(words)}",
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = 0.sp,
            color = if (isSelected) palette.background else palette.text,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
        )
    }
}

internal fun SearchHit.matchedPositions(): Set<Int> =
    matches.flatMapTo(sortedSetOf<Int>()) { it.position until it.position + it.length }

private const val SNIPPET_MAX_WORDS = 20
private const val SNIPPET_LEAD_WORDS = 5

/**
 * Indices of the words a result shows: the whole ayah up to 20 words, else 20 of them starting
 * 5 before the first match (`utils/search/verseSnippet.ts`).
 */
internal fun verseSnippetRange(wordCount: Int, matchedPositions: Set<Int>): IntRange {
    if (wordCount <= SNIPPET_MAX_WORDS) return 0 until wordCount
    val firstMatch = matchedPositions.filter { it in 1..wordCount }.minOrNull()?.minus(1) ?: 0
    val from = (firstMatch - SNIPPET_LEAD_WORDS).coerceIn(0, wordCount - SNIPPET_MAX_WORDS)
    return from until from + SNIPPET_MAX_WORDS
}

/**
 * The verse of a rewayah holding word [position] of a Hafs verse. Null for the unnumbered Fatiha
 * basmala, which no verse holds.
 */
internal fun unitHolding(units: List<FfiVerseUnit>, verseKey: VerseKey, position: Int): FfiVerseUnit? {
    val hafsKey = verseKey.asKeyString()
    return units.lastOrNull { unit ->
        val anchor = unit.anchorKey.split(':')
        val startsInVerse = anchor.take(2).joinToString(":") == hafsKey
        hafsKey in unit.hafsKeys && (!startsInVerse || (anchor.getOrNull(2)?.toIntOrNull() ?: 1) <= position)
    }
}

/**
 * Name of a root result: in another rewayah the verse there that holds its first matched word
 * ("Quraysh 106:5 · Warsh"), or the Hafs verse saying so while [units] are not known.
 */
internal fun rootHitLabel(
    hit: SearchHit,
    units: List<FfiVerseUnit>?,
    rewayah: RewayahId,
    strings: BayaanStrings,
): String {
    val surah = RustQuranMetadata.surahById(hit.verseKey.surah)
    val surahName = if (strings.isRtl) {
        surah?.nameArabic ?: "سورة ${hit.verseKey.surah}"
    } else {
        surah?.name ?: "Surah ${hit.verseKey.surah}"
    }
    val hafsLabel = strings.localizeDigits("$surahName ${hit.verseKey.asKeyString()}")
    if (rewayah == RewayahId.HAFS) return hafsLabel
    fun shortLabel(id: RewayahId) = strings.get("content:rewayah.short.${id.canonicalSlug}", id.shortLabel)
    val unit = units?.let { unitHolding(it, hit.verseKey, hit.matchedPositions().firstOrNull() ?: 1) }
        ?: return "$hafsLabel · ${shortLabel(RewayahId.HAFS)}"
    return "${strings.localizeDigits("$surahName ${unit.key}")} · ${shortLabel(rewayah)}"
}

/** The verses of [surahs] in [rewayah]'s own numbering, by surah, as they load; none for Hafs. */
@Composable
private fun rememberSurahUnits(rewayah: RewayahId, surahs: List<Int>): Map<Int, List<FfiVerseUnit>> {
    val repository = LocalBayaanRepository.current
    if (repository == null || rewayah == RewayahId.HAFS) return emptyMap()
    val loaded = remember(repository, rewayah) { mutableStateMapOf<Int, List<FfiVerseUnit>>() }
    LaunchedEffect(loaded, surahs) {
        for (surah in surahs) {
            if (surah in loaded) continue
            try {
                loaded[surah] = repository.rewayahVerseUnitsForSurah(rewayah, surah)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // The result keeps its Hafs name.
            }
        }
    }
    return loaded
}

@Composable
private fun RootOccurrenceCard(
    hit: SearchHit,
    arabicText: String,
    tajweedEnabled: Boolean,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    label: String,
    onJump: () -> Unit,
) {
    val strings = LocalBayaanStrings.current

    val highlightedText = remember(arabicText, hit.matches, palette.text, palette.accent, tajweedEnabled, palette.isDark) {
        if (arabicText.isBlank()) {
            AnnotatedString("")
        } else if (hit.matches.isEmpty()) {
            RustTajweedFormatter.formatText(
                text = arabicText,
                defaultColor = palette.text,
                isDarkMode = palette.isDark,
                tajweedEnabled = tajweedEnabled,
                rewayah = RewayahId.HAFS,
            )
        } else {
            val matched = hit.matchedPositions()
            val words = arabicText.trim().split(Regex("\\s+"))
            val shown = verseSnippetRange(words.size, matched)
            buildAnnotatedString {
                if (shown.first > 0) append("… ")
                for (index in shown) {
                    if (index > shown.first) append(' ')
                    val isMatch = index + 1 in matched
                    withStyle(
                        if (isMatch) {
                            SpanStyle(
                                color = palette.accent,
                                fontWeight = FontWeight.Bold,
                                background = palette.accent.copy(alpha = 0.16f),
                            )
                        } else {
                            SpanStyle(color = palette.text)
                        },
                    ) {
                        append(words[index])
                    }
                }
                if (shown.last < words.lastIndex) append(" …")
            }
        }
    }

    StudyCard(
        palette = palette,
        modifier = Modifier.clickable(role = Role.Button, onClick = onJump),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = label,
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.accent,
                    modifier = Modifier.weight(1f),
                )
                if (hit.matches.size > 1) {
                    Text(
                        text = strings.plural(
                            "reader:quranSearch.matchCount",
                            count = hit.matches.size.toLong(),
                            params = mapOf("count" to strings.formatNumber(hit.matches.size)),
                            fallback = "${hit.matches.size} matches",
                        ),
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.textSecondary,
                        modifier = Modifier.padding(horizontal = 8.dp),
                    )
                }
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowForward,
                    contentDescription = strings.get("sheets:similar.goToVerse", "Go to verse"),
                    tint = palette.accent,
                    modifier = Modifier.size(14.dp),
                )
            }

            if (highlightedText.isNotEmpty()) {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Text(
                        text = highlightedText,
                        fontFamily = arabicFontFamily,
                        fontSize = 18.sp,
                        lineHeight = 32.sp,
                        letterSpacing = 0.sp,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
    }
}

// ── Shared Empty & Loading Helpers ────────────────────────────────────────────

@Composable
private fun StudyLoadingBox(
    palette: StudyPalette,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = 32.dp),
        contentAlignment = Alignment.Center,
    ) {
        CircularProgressIndicator(
            color = palette.accent,
            modifier = Modifier.size(28.dp),
        )
    }
}

@Composable
private fun EmptyStudyState(
    title: String,
    message: String,
    palette: StudyPalette,
    modifier: Modifier = Modifier,
) {
    StudyCard(palette = palette, modifier = modifier) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(
                text = title,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.text,
            )
            Text(
                text = message,
                fontSize = 13.sp,
                color = palette.textTertiary,
            )
        }
    }
}
