package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.RasmKind
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.rememberArabicUiFontFamily

private const val LONG_GHARIB_GLOSS_LIMIT = 400
private const val INITIAL_PHRASE_MATCHES_VISIBLE = 10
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
    var expandedKeys by remember { mutableStateOf<Set<String>>(emptySet()) }
    val arabicFontFamily = rememberStudyArabicFontFamily()
    val arabicUiFont = rememberArabicUiFontFamily()

    if (isLoading && entries.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (entries.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:wordStudy.gharib.title", "Arabic meaning"),
            message = "No rare or classical lexicon definitions recorded for this verse.",
            palette = palette,
            modifier = modifier,
        )
        return
    }

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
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
            )

            entries.forEach { entry ->
                val key = "${entry.sourceId}:${entry.ord}"
                val source = sourcesById[entry.sourceId]
                val isLong = entry.gloss.length > LONG_GHARIB_GLOSS_LIMIT
                val isOpen = key in expandedKeys
                val displayGloss = if (isLong && !isOpen) {
                    entry.gloss.take(LONG_GHARIB_GLOSS_LIMIT).trimEnd() + "…"
                } else {
                    entry.gloss
                }

                StudyCard(palette = palette) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = "«${entry.headword}»",
                                fontFamily = arabicFontFamily,
                                fontSize = (22f * fontScale.coerceIn(0.85f, 1.4f)).sp,
                                fontWeight = FontWeight.Bold,
                                letterSpacing = 0.sp,
                                color = palette.text,
                            )
                            if (entry.wordFrom != null) {
                                Surface(
                                    shape = RoundedCornerShape(6.dp),
                                    color = palette.pillBackground,
                                ) {
                                    Text(
                                        text = if (entry.wordTo != null && entry.wordTo > entry.wordFrom) {
                                            "${strings.formatNumber(entry.wordFrom)}–${strings.formatNumber(entry.wordTo)}"
                                        } else {
                                            strings.format(
                                                "sheets:irab.wordN",
                                                mapOf("n" to strings.formatNumber(entry.wordFrom)),
                                                fallback = "word ${entry.wordFrom}",
                                            )
                                        },
                                        fontSize = 10.5.sp,
                                        color = palette.textSecondary,
                                        modifier = Modifier.padding(horizontal = 7.dp, vertical = 3.dp),
                                    )
                                }
                            }
                        }

                        Text(
                            text = displayGloss,
                            fontFamily = arabicUiFont,
                            fontSize = (15f * fontScale.coerceIn(0.85f, 1.4f)).sp,
                            lineHeight = (25f * fontScale.coerceIn(0.85f, 1.4f)).sp,
                            letterSpacing = 0.sp,
                            color = palette.text,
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

                        if (isLong) {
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
                                modifier = Modifier
                                    .clickable {
                                        expandedKeys = if (isOpen) expandedKeys - key else expandedKeys + key
                                    }
                                    .padding(vertical = 4.dp),
                            )
                        }

                        if (source != null) {
                            HorizontalDivider(color = palette.rowDivider)
                            Text(
                                text = "${source.nameAr} — ${source.authorAr}",
                                fontSize = 11.5.sp,
                                letterSpacing = 0.sp,
                                color = palette.textTertiary,
                            )
                        }
                    }
                }
            }
        }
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
    onOpenAllGharib: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val sourcesById = remember(sources) { sources.associateBy { it.id } }
    var expandedKeys by remember { mutableStateOf<Set<String>>(emptySet()) }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = strings.get("sheets:wordStudy.gharib.title", "Arabic meaning"),
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
                color = palette.accent,
            )
            if (onOpenAllGharib != null) {
                Text(
                    text = "→",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    color = palette.accent,
                    modifier = Modifier
                        .clickable(role = Role.Button, onClick = onOpenAllGharib)
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                )
            }
        }

        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                entries.forEachIndexed { idx, entry ->
                    if (idx > 0) HorizontalDivider(color = palette.rowDivider)
                    val key = "${entry.sourceId}:${entry.ord}"
                    val isLong = entry.gloss.length > LONG_GHARIB_GLOSS_LIMIT
                    val isOpen = key in expandedKeys
                    val shown = if (isLong && !isOpen) {
                        entry.gloss.take(LONG_GHARIB_GLOSS_LIMIT).trimEnd() + "…"
                    } else {
                        entry.gloss
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            text = buildAnnotatedString {
                                if (entry.headword.isNotBlank()) {
                                    withStyle(
                                        SpanStyle(
                                            fontWeight = FontWeight.Bold,
                                            fontFamily = arabicFontFamily,
                                            color = palette.text,
                                        ),
                                    ) {
                                        append("«${entry.headword}» ")
                                    }
                                }
                                append(shown)
                            },
                            fontSize = (14.5f * fontScale.coerceIn(0.85f, 1.4f)).sp,
                            lineHeight = (24f * fontScale.coerceIn(0.85f, 1.4f)).sp,
                            letterSpacing = 0.sp,
                            color = palette.text,
                        )
                        sourcesById[entry.sourceId]?.let { src ->
                            Text(
                                text = "${src.nameAr} — ${src.authorAr}",
                                fontSize = 11.5.sp,
                                letterSpacing = 0.sp,
                                color = palette.textTertiary,
                            )
                        }
                        if (isLong) {
                            Text(
                                text = if (isOpen) {
                                    strings.get("common:actions.showLess", "Show less")
                                } else {
                                    strings.get("common:actions.showMore", "Show more")
                                },
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = palette.accent,
                                modifier = Modifier.clickable {
                                    expandedKeys = if (isOpen) expandedKeys - key else expandedKeys + key
                                },
                            )
                        }
                    }
                }
            }
        }
    }
}

// ═════════════════════════════════════════════════════════════════════════════
// 2. RASM AL-UTHMANI (الرسم العثماني) — Orthography with UTF-16 [markFrom, markTo)
// ═════════════════════════════════════════════════════════════════════════════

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
    // Strictly show only confirmed notes (`basis.isShown`) matching `origin/develop` `RasmSection.tsx`
    val shownNotes = remember(bundle) {
        bundle?.rasmNotes?.filter { it.basis.isShown }.orEmpty()
    }
    val arabicFontFamily = rememberStudyArabicFontFamily()

    if (isLoading && shownNotes.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (shownNotes.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:wordStudy.rasm.title", "Rasm"),
            message = "No confirmed Uthmani orthographic notes for this verse.",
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
            text = "${strings.get("sheets:wordStudy.rasm.title", "Rasm")} (${strings.formatNumber(shownNotes.size)})",
            fontSize = 13.sp,
            fontWeight = FontWeight.Bold,
            letterSpacing = 0.sp,
            color = palette.accent,
        )

        shownNotes.forEach { note ->
            RasmNoteCard(
                note = note,
                palette = palette,
                arabicFontFamily = arabicFontFamily,
                fontScale = fontScale,
            )
        }

        sources.firstOrNull()?.let { src ->
            val via = if (strings.isRtl) src.viaAr.ifBlank { src.viaEn } else src.viaEn.ifBlank { src.viaAr }
            if (via.isNotBlank()) {
                Text(
                    text = strings.format(
                        "sheets:wordStudy.rasm.sources",
                        mapOf("source" to via),
                        fallback = "Standard spelling from $via. Shown for the Hafs text.",
                    ),
                    fontSize = 11.5.sp,
                    lineHeight = 17.sp,
                    color = palette.textTertiary,
                )
            }
        }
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
    onOpenAllRasm: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val shownNotes = remember(notes) { notes.filter { it.basis.isShown } }
    if (shownNotes.isEmpty()) return

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = strings.get("sheets:wordStudy.rasm.title", "Rasm"),
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
                color = palette.accent,
            )
            if (onOpenAllRasm != null) {
                Text(
                    text = "→",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    color = palette.accent,
                    modifier = Modifier
                        .clickable(role = Role.Button, onClick = onOpenAllRasm)
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                )
            }
        }

        shownNotes.forEach { note ->
            RasmNoteBody(
                note = note,
                palette = palette,
                arabicFontFamily = arabicFontFamily,
                fontScale = fontScale,
                strings = strings,
            )
        }

        sources.firstOrNull()?.let { src ->
            val via = if (strings.isRtl) src.viaAr.ifBlank { src.viaEn } else src.viaEn.ifBlank { src.viaAr }
            if (via.isNotBlank()) {
                Text(
                    text = strings.format(
                        "sheets:wordStudy.rasm.sources",
                        mapOf("source" to via),
                        fallback = "Standard spelling from $via.",
                    ),
                    fontSize = 11.sp,
                    lineHeight = 16.sp,
                    color = palette.textTertiary,
                )
            }
        }
    }
}

/**
 * Highlights the exact UTF-16 offset range `[markFrom, markTo)` inside [RasmNote.imlaei]
 * matching Rust `bayaan-models::RasmNote` and `origin/develop` `RasmSection.tsx`.
 */
internal fun highlightRasmImlaeiUtf16(
    note: RasmNote,
    accentColor: Color,
): AnnotatedString = buildAnnotatedString {
    val text = note.imlaei.ifBlank { note.standard }
    val rawStart = note.markFrom
    val rawEnd = note.markTo
    if (rawStart != null && rawEnd != null && text.isNotEmpty()) {
        val start = rawStart.coerceIn(0, text.length)
        val end = rawEnd.coerceIn(start, text.length)
        if (end > start) {
            append(text.substring(0, start))
            withStyle(
                SpanStyle(
                    color = accentColor,
                    fontWeight = FontWeight.Bold,
                    background = accentColor.copy(alpha = 0.16f),
                ),
            ) {
                append(text.substring(start, end))
            }
            append(text.substring(end))
            return@buildAnnotatedString
        }
    }
    append(text)
}

@Composable
private fun RasmNoteCard(
    note: RasmNote,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    StudyCard(palette = palette) {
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
                Surface(
                    shape = RoundedCornerShape(8.dp),
                    color = palette.accent.copy(alpha = 0.16f),
                ) {
                    Text(
                        text = rasmKindLocalizedLabel(note.kind, strings),
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        letterSpacing = 0.sp,
                        color = palette.accent,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                    )
                }
                Text(
                    text = if (note.wordTo > note.wordFrom) {
                        "${strings.formatNumber(note.wordFrom)}–${strings.formatNumber(note.wordTo)}"
                    } else {
                        strings.format(
                            "sheets:irab.wordN",
                            mapOf("n" to strings.formatNumber(note.wordFrom)),
                            fallback = "word ${note.wordFrom}",
                        )
                    },
                    fontSize = 11.5.sp,
                    color = palette.textTertiary,
                )
            }

            RasmNoteBody(
                note = note,
                palette = palette,
                arabicFontFamily = arabicFontFamily,
                fontScale = fontScale,
                strings = strings,
            )
        }
    }
}

@Composable
private fun RasmNoteBody(
    note: RasmNote,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    fontScale: Float,
    strings: BayaanStrings,
) {
    val markedImlaei = remember(note, palette.accent) {
        highlightRasmImlaeiUtf16(note, palette.accent)
    }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (note.mushaf.isNotBlank()) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = strings.get("sheets:wordStudy.rasm.uthmani", "Mushaf"),
                    fontSize = 12.sp,
                    letterSpacing = 0.sp,
                    color = palette.textTertiary,
                )
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Text(
                        text = note.mushaf,
                        fontFamily = arabicFontFamily,
                        fontSize = (22f * fontScale.coerceIn(0.85f, 1.4f)).sp,
                        letterSpacing = 0.sp,
                        color = palette.text,
                    )
                }
            }
            HorizontalDivider(color = palette.rowDivider)
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = strings.get("sheets:wordStudy.rasm.imlaei", "Standard"),
                fontSize = 12.sp,
                letterSpacing = 0.sp,
                color = palette.textTertiary,
            )
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                Text(
                    text = markedImlaei,
                    fontFamily = arabicFontFamily,
                    fontSize = (20f * fontScale.coerceIn(0.85f, 1.4f)).sp,
                    letterSpacing = 0.sp,
                    color = palette.text,
                )
            }
        }

        Text(
            text = "${rasmKindLocalizedLabel(note.kind, strings)}: ${rasmLocalizedExplanation(note, strings)}",
            fontSize = 13.sp,
            lineHeight = 20.sp,
            letterSpacing = 0.sp,
            color = palette.textSecondary,
        )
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
        mapOf("letter" to "«${note.standard}»"),
        fallback = "«${note.standard}» is not written in the mushaf.",
    )
    RasmKind.ZIYADA -> strings.format(
        "sheets:wordStudy.rasm.note.ziyada",
        mapOf("letter" to "«${note.mushaf}»"),
        fallback = "The mushaf writes an extra «${note.mushaf}».",
    )
    RasmKind.BADAL -> strings.format(
        "sheets:wordStudy.rasm.note.badal",
        mapOf("standard" to "«${note.standard}»", "mushaf" to "«${note.mushaf}»"),
        fallback = "«${note.standard}» is written as «${note.mushaf}» in the mushaf.",
    )
    RasmKind.HAMZ -> strings.format(
        "sheets:wordStudy.rasm.note.hamz",
        mapOf("standard" to "«${note.standard}»", "mushaf" to "«${note.mushaf}»"),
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
    val arabicFontFamily = rememberStudyArabicFontFamily()
    var showDifferingOnly by remember { mutableStateOf(false) }

    if (isLoading && readings.isEmpty()) {
        StudyLoadingBox(palette, modifier)
        return
    }

    if (readings.isEmpty()) {
        EmptyStudyState(
            title = strings.get("sheets:wordReadings.title", "Readings"),
            message = strings.get("sheets:wordReadings.loadFailed", "No Qira'at reading data recorded for ${verseKey.asKeyString()}."),
            palette = palette,
            modifier = modifier,
        )
        return
    }

    val differingCount = remember(readings) { readings.count { it.hasDifferences } }
    val visibleSlots = remember(readings, showDifferingOnly) {
        if (showDifferingOnly) readings.filter { it.hasDifferences } else readings
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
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
                modifier = Modifier.weight(1f),
            )
            if (differingCount in 1 until readings.size) {
                Surface(
                    shape = RoundedCornerShape(999.dp),
                    color = if (showDifferingOnly) palette.rewayahDiffTint.copy(alpha = 0.20f) else palette.pillBackground,
                    modifier = Modifier.clickable { showDifferingOnly = !showDifferingOnly },
                ) {
                    Text(
                        text = if (showDifferingOnly) "All (${strings.formatNumber(readings.size)})" else "Diffs (${strings.formatNumber(differingCount)})",
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (showDifferingOnly) palette.rewayahDiffTint else palette.text,
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
                    )
                }
            }
        }

        visibleSlots.forEach { slot ->
            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = strings.format(
                            "sheets:wordView.wordRef",
                            mapOf(
                                "verse" to verseKey.asKeyString(),
                                "n" to strings.formatNumber(slot.position),
                            ),
                            fallback = "${verseKey.asKeyString()} · word ${slot.position}",
                        ),
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.textTertiary,
                    )
                    WordReadingSlotSection(
                        slot = slot,
                        currentRewayah = currentRewayah,
                        palette = palette,
                        arabicFontFamily = arabicFontFamily,
                        fontScale = fontScale,
                        rewayahShortLabel = rewayahShortLabel,
                        showHeader = false,
                    )
                }
            }
        }

        Text(
            text = strings.get(
                "sheets:wordReadings.scope",
                "Covers 8 rewayat from 4 of the 10 readers. Most differences in pronunciation rules, such as madd length and tashil, are not listed.",
            ),
            fontSize = 11.sp,
            lineHeight = 16.sp,
            color = palette.textTertiary,
        )
        Text(
            text = strings.get(
                "sheets:wordReadings.source",
                "Text of each rewayah from the KFGQPC riwayah editions.",
            ),
            fontSize = 11.sp,
            color = palette.textTertiary,
        )
    }
}

/**
 * Reusable Qira'at / 8-Rewayat section matching `origin/develop` `WordReadingsSection.tsx`,
 * rendered both inline inside `WordCard` and per-word in [ReadingsStudyTab].
 */
@Composable
internal fun WordReadingSlotSection(
    slot: WordReadingSlot,
    currentRewayah: RewayahId,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    fontScale: Float,
    rewayahShortLabel: (RewayahId) -> String,
    showHeader: Boolean = true,
    onViewAllVerseReadings: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val silahMembers = remember(slot) {
        slot.memberOverrides.filter { it.silahIndices.isNotEmpty() }.map { it.rewayah }
    }
    val summary = when {
        slot.groups.size > 1 -> strings.get("sheets:wordReadings.differs", "Read differently across the rewayat")
        silahMembers.isNotEmpty() -> strings.format(
            "sheets:wordReadings.alikeWithSilah",
            mapOf("names" to silahMembers.joinToString(", ") { rewayahShortLabel(it) }),
            fallback = "Read the same way in all 8 rewayat; silah in ${silahMembers.joinToString(", ") { rewayahShortLabel(it) }}",
        )
        else -> strings.get("sheets:wordReadings.alike", "Read the same way in all 8 rewayat")
    }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (showHeader) {
            Text(
                text = strings.get("sheets:wordReadings.title", "Readings").uppercase(),
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = 0.8.sp,
                color = palette.textSecondary.copy(alpha = 0.80f),
                modifier = if (onViewAllVerseReadings != null) {
                    Modifier.clickable(role = Role.Button, onClick = onViewAllVerseReadings)
                } else {
                    Modifier
                },
            )
        }

        Text(
            text = summary,
            fontSize = 14.sp,
            lineHeight = 20.sp,
            fontWeight = FontWeight.Medium,
            color = palette.text.copy(alpha = 0.85f),
        )

        // Exact WordReadingsSection.tsx inner card (`text@4%` fill + `1dp text@6%` border, `14dp` radius)
        StudyCard(palette = palette, cornerRadiusDp = 14) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                slot.groups.forEachIndexed { idx, group ->
                    if (idx > 0) HorizontalDivider(color = palette.rowDivider)
                    val isCurrent = currentRewayah in group.members
                    val differs = group.kind == ReadingGroupKind.DIFFERS
                    val omitted = group.kind == ReadingGroupKind.OMITTED
                    val listSep = strings.get("sheets:wordReadings.listSeparator", ", ")
                    val narratorLabels = group.members.map { rewayahShortLabel(it) }

                    val groupOverrides = remember(slot, group) {
                        slot.memberOverrides.filter { ov ->
                            ov.rewayah in group.members &&
                                (!ov.ownText.isNullOrBlank() && ov.ownText != group.text || ov.silahIndices.isNotEmpty())
                        }
                    }

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(IntrinsicSize.Min),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        if (differs) {
                            Box(
                                modifier = Modifier
                                    .width(3.dp)
                                    .fillMaxHeight()
                                    .clip(RoundedCornerShape(2.dp))
                                    .background(palette.rewayahDiffTint),
                            )
                        }

                        Column(
                            modifier = Modifier.weight(1f),
                            horizontalAlignment = Alignment.Start,
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            if (omitted) {
                                Text(
                                    text = strings.get("sheets:wordReadings.notRead", "Not read"),
                                    fontSize = 15.sp,
                                    lineHeight = 22.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.text.copy(alpha = 0.85f),
                                )
                            } else if (group.text.isNotBlank()) {
                                val readingArabicSp = 24f * fontScale.coerceIn(0.85f, 1.35f)
                                // Drawn at intrinsic width (ReadingText.tsx:108-112) so the reading
                                // sits at row-start directly above narrators (left in LTR, right in RTL).
                                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                                    Text(
                                        text = group.text,
                                        style = digitalKhattTightTextStyle(
                                            fontFamily = arabicFontFamily,
                                            fontSizeSp = readingArabicSp,
                                            color = palette.text,
                                        ),
                                        modifier = Modifier.trimDigitalKhattVerticalPadding(
                                            fontSizeSp = readingArabicSp,
                                            ascentEm = 0.80f,
                                            descentEm = 0.33f,
                                        ),
                                    )
                                }
                            }

                            // Exact WordReadingsSection.tsx:531-561 wrapping narrator flow + inline 999dp capsule "Current" pill
                            FlowRow(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp),
                                itemVerticalAlignment = Alignment.CenterVertically,
                            ) {
                                narratorLabels.forEachIndexed { mIdx, name ->
                                    val token = if (mIdx < narratorLabels.lastIndex) {
                                        "$name${listSep.trimEnd()}"
                                    } else {
                                        name
                                    }
                                    Text(
                                        text = token,
                                        fontSize = 14.sp,
                                        lineHeight = 20.sp,
                                        fontWeight = FontWeight.Medium,
                                        color = palette.text.copy(alpha = 0.85f),
                                    )
                                }
                                if (isCurrent) {
                                    Surface(
                                        shape = RoundedCornerShape(999.dp),
                                        color = palette.text.copy(alpha = 0.08f),
                                        modifier = Modifier.padding(start = 4.dp),
                                    ) {
                                        Text(
                                            text = strings.get("sheets:wordReadings.current", "Current"),
                                            fontSize = 11.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = palette.text.copy(alpha = 0.85f),
                                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
                                        )
                                    }
                                }
                            }

                            // Individual narrator overrides (own spelling or silah indices tinted #8A4FFF)
                            groupOverrides.forEach { ov ->
                                val textToShow = ov.ownText?.takeIf { it.isNotBlank() } ?: group.text
                                val styledOverride = remember(textToShow, ov.silahIndices, palette.text, palette.silahTint) {
                                    applySilahIndices(textToShow, ov.silahIndices, palette.text, palette.silahTint)
                                }
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(
                                        text = rewayahShortLabel(ov.rewayah),
                                        fontSize = 11.5.sp,
                                        color = palette.textTertiary,
                                    )
                                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                                        Text(
                                            text = styledOverride,
                                            fontFamily = arabicFontFamily,
                                            fontSize = (19f * fontScale.coerceIn(0.85f, 1.3f)).sp,
                                            letterSpacing = 0.sp,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        if (slot.unnumberedBasmalaMembers.isNotEmpty()) {
            val names = slot.unnumberedBasmalaMembers.joinToString(", ") { rewayahShortLabel(it) }
            Text(
                text = strings.format(
                    "sheets:wordReadings.basmalaUnnumbered",
                    mapOf("names" to names),
                    fallback = "Bismillah is not counted as a verse of al-Fatiha in $names",
                ),
                fontSize = 11.5.sp,
                color = palette.textTertiary,
            )
        }

        // Exact WordReadingsSection.tsx scope & source footer lines
        if (showHeader) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = strings.get(
                        "sheets:wordReadings.scope",
                        "Covers the 8 canonical rewayat bundled in Bayaan.",
                    ),
                    fontSize = 11.sp,
                    color = palette.textTertiary,
                )
                Text(
                    text = strings.get(
                        "sheets:wordReadings.source",
                        "Readings text sourced from Digital Khatt & QUL.",
                    ),
                    fontSize = 11.sp,
                    color = palette.textTertiary,
                )
            }
        }
    }
}

private fun applySilahIndices(
    text: String,
    silahIndices: List<Int>,
    defaultColor: Color,
    silahColor: Color,
): AnnotatedString {
    if (silahIndices.isEmpty() || text.isEmpty()) return AnnotatedString(text)
    val indexSet = silahIndices.toSet()
    return buildAnnotatedString {
        text.forEachIndexed { idx, ch ->
            withStyle(SpanStyle(color = if (idx in indexSet) silahColor else defaultColor)) {
                append(ch)
            }
        }
    }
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
    tajweedEnabled: Boolean,
    palette: StudyPalette,
    isLoading: Boolean = false,
    onJumpToVerse: (VerseKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberStudyArabicFontFamily()
    val filteredMatches = remember(matches, sourceVerseKey) {
        matches.filter { it.matchedVerseKey != sourceVerseKey }
    }
    var expandedKeys by remember(sourceVerseKey) {
        mutableStateOf(filteredMatches.firstOrNull()?.let { setOf(it.matchedVerseKey) } ?: emptySet())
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

    val visibleMatches = if (showAll) filteredMatches else filteredMatches.take(INITIAL_PHRASE_MATCHES_VISIBLE)

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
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
            val isExpanded = match.matchedVerseKey in expandedKeys
            val targetSurah = RustQuranMetadata.surahById(match.matchedVerseKey.surah)
            val surahDisplay = if (strings.isRtl) {
                targetSurah?.nameArabic ?: "سورة ${match.matchedVerseKey.surah}"
            } else {
                targetSurah?.name ?: "Surah ${match.matchedVerseKey.surah}"
            }
            val targetArabic = verseArabicPreviews[match.matchedVerseKey].orEmpty()
            val formattedArabic = remember(targetArabic, tajweedEnabled, rewayah, palette.isDark, palette.text) {
                RustTajweedFormatter.formatText(
                    text = targetArabic,
                    defaultColor = palette.text,
                    isDarkMode = palette.isDark,
                    tajweedEnabled = tajweedEnabled,
                    rewayah = rewayah,
                )
            }

            StudyCard(palette = palette) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(role = Role.Button) {
                                expandedKeys = if (isExpanded) {
                                    expandedKeys - match.matchedVerseKey
                                } else {
                                    expandedKeys + match.matchedVerseKey
                                }
                            },
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = "$surahDisplay · ${match.matchedVerseKey.asKeyString()}",
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = palette.text,
                            )
                            Text(
                                text = "${strings.formatNumber(match.score)}% · ${strings.formatNumber(match.matchedWordsCount)} words",
                                fontSize = 11.5.sp,
                                color = palette.textTertiary,
                            )
                        }
                        Icon(
                            imageVector = if (isExpanded) {
                                Icons.Filled.KeyboardArrowUp
                            } else {
                                Icons.Filled.KeyboardArrowDown
                            },
                            contentDescription = null,
                            tint = palette.textSecondary,
                            modifier = Modifier.size(18.dp),
                        )
                    }

                    if (isExpanded) {
                        if (targetArabic.isNotBlank()) {
                            HorizontalDivider(color = palette.rowDivider)
                            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                                Text(
                                    text = formattedArabic,
                                    fontFamily = arabicFontFamily,
                                    fontSize = 17.sp,
                                    lineHeight = 30.sp,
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
        }

        if (!showAll && filteredMatches.size > INITIAL_PHRASE_MATCHES_VISIBLE) {
            val remaining = filteredMatches.size - INITIAL_PHRASE_MATCHES_VISIBLE
            Surface(
                shape = RoundedCornerShape(10.dp),
                color = palette.pillBackground,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button) { showAll = true },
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

// ═════════════════════════════════════════════════════════════════════════════
// 5. SHARED PHRASES ('phrases' / Mutashabihat — NEVER merged with 'similar'!)
// ═════════════════════════════════════════════════════════════════════════════

@Composable
fun SharedPhrasesStudyTab(
    sourceVerseKey: VerseKey,
    sourceArabicText: String,
    sourceWbwWords: List<WbwWord>,
    phraseGroups: List<SharedPhraseGroup>,
    verseArabicPreviews: Map<VerseKey, String>,
    rewayah: RewayahId,
    tajweedEnabled: Boolean,
    palette: StudyPalette,
    isLoading: Boolean = false,
    onJumpToVerse: (VerseKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberStudyArabicFontFamily()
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
            val phraseExcerpt = remember(group, sourceWbwWords, sourceArabicText) {
                extractSourcePhraseExcerpt(
                    sourceWbwWords = sourceWbwWords,
                    sourceArabicText = sourceArabicText,
                    fromWord = group.sourceFrom,
                    toWord = group.sourceTo,
                )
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
                    if (phraseExcerpt.isNotBlank()) {
                        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                            Text(
                                text = phraseExcerpt,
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
                                        text = match.matchedVerseKey.asKeyString(),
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
                                    val formatted = remember(previewArabic, tajweedEnabled, rewayah, palette.isDark) {
                                        RustTajweedFormatter.formatText(
                                            text = previewArabic,
                                            defaultColor = palette.text,
                                            isDarkMode = palette.isDark,
                                            tajweedEnabled = tajweedEnabled,
                                            rewayah = rewayah,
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

                    if (!showAllMatches && otherMatches.size > INITIAL_PHRASE_MATCHES_VISIBLE) {
                        val remaining = otherMatches.size - INITIAL_PHRASE_MATCHES_VISIBLE
                        Text(
                            text = strings.plural(
                                "sheets:similar.more",
                                count = remaining.toLong(),
                                params = mapOf("count" to strings.formatNumber(remaining)),
                                fallback = "+$remaining more",
                            ),
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = palette.accent,
                            modifier = Modifier
                                .clickable { expandedPhrases = expandedPhrases + group.phraseId }
                                .padding(vertical = 4.dp),
                        )
                    }
                }
            }
        }
    }
}

private fun extractSourcePhraseExcerpt(
    sourceWbwWords: List<WbwWord>,
    sourceArabicText: String,
    fromWord: Int,
    toWord: Int,
): String {
    if (fromWord <= 0 || toWord < fromWord) return ""
    val fromWbw = sourceWbwWords
        .filter { it.position in fromWord..toWord }
        .sortedBy { it.position }
        .mapNotNull { it.textUthmani ?: it.textIndoPak }
    if (fromWbw.isNotEmpty()) return fromWbw.joinToString(" ")
    val tokens = sourceArabicText.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
    val startIdx = (fromWord - 1).coerceIn(0, tokens.size)
    val endIdx = toWord.coerceIn(startIdx, tokens.size)
    return if (endIdx > startIdx) tokens.subList(startIdx, endIdx).joinToString(" ") else ""
}

// ═════════════════════════════════════════════════════════════════════════════
// 6. AYAH THEMES (موضوعات الآيات) — Strictly from Rust `themesForVerse`
// ═════════════════════════════════════════════════════════════════════════════

@OptIn(ExperimentalLayoutApi::class)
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

                if (passage.keywords.isNotEmpty()) {
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        passage.keywords.forEach { tag ->
                            Surface(
                                shape = RoundedCornerShape(999.dp),
                                color = palette.accent.copy(alpha = 0.14f),
                                border = BorderStroke(1.dp, palette.accent.copy(alpha = 0.30f)),
                            ) {
                                Text(
                                    text = tag,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = palette.accent,
                                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
                                )
                            }
                        }
                    }
                }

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
                        value = passage.passageRangeLabel,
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
    modifier: Modifier = Modifier,
) {
    val strings = LocalBayaanStrings.current
    val arabicFontFamily = rememberStudyArabicFontFamily()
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
                "No Quran occurrences found for root «$label»."
            } else {
                "Select a word root from Word Study to explore its occurrences across the Quran."
            },
            palette = palette,
            modifier = modifier,
        )
        return
    }

    val visibleHits = remember(result.hits, visibleCount) {
        result.hits.take(visibleCount)
    }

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
                    text = "${strings.formatNumber(result.root.words)} words · ${strings.formatNumber(result.root.ayahs)} ayahs",
                    fontSize = 12.sp,
                    color = palette.textSecondary,
                )
                if (rewayah != RewayahId.HAFS) {
                    Text(
                        text = "Root occurrences are indexed over the Hafs text.",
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
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                val allSelected = selectedLemmaId == null
                Surface(
                    shape = RoundedCornerShape(999.dp),
                    color = if (allSelected) palette.text else palette.cardBackground,
                    border = BorderStroke(1.dp, if (allSelected) palette.text else palette.cardBorder),
                    modifier = Modifier.clickable(role = Role.Button) { onSelectLemma(null) },
                ) {
                    Text(
                        text = "All (${strings.formatNumber(result.root.ayahs)})",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (allSelected) palette.background else palette.text,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                    )
                }

                result.lemmas.forEach { lemma ->
                    val label = lemma.lemma?.takeIf { it.isNotBlank() } ?: return@forEach
                    val selected = selectedLemmaId == lemma.id
                    Surface(
                        shape = RoundedCornerShape(999.dp),
                        color = if (selected) palette.text else palette.cardBackground,
                        border = BorderStroke(1.dp, if (selected) palette.text else palette.cardBorder),
                        modifier = Modifier.clickable(role = Role.Button) { onSelectLemma(lemma.id) },
                    ) {
                        Text(
                            text = "$label (${strings.formatNumber(lemma.ayahs)})",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            letterSpacing = 0.sp,
                            color = if (selected) palette.background else palette.text,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                        )
                    }
                }
            }
        }

        if (isLoading) {
            StudyLoadingBox(palette)
        } else if (visibleHits.isEmpty()) {
            EmptyStudyState(
                title = result.root.root,
                message = strings.get("common:status.noResults", "No occurrences found."),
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
                    onJump = { onJumpToVerse(hit.verseKey) },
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

@Composable
private fun RootOccurrenceCard(
    hit: SearchHit,
    arabicText: String,
    tajweedEnabled: Boolean,
    palette: StudyPalette,
    arabicFontFamily: FontFamily,
    onJump: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val surah = RustQuranMetadata.surahById(hit.verseKey.surah)
    val surahName = if (strings.isRtl) {
        surah?.nameArabic ?: "سورة ${hit.verseKey.surah}"
    } else {
        surah?.name ?: "Surah ${hit.verseKey.surah}"
    }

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
            val matchedPositions = buildSet {
                hit.matches.forEach { span ->
                    for (pos in span.position until (span.position + span.length)) {
                        add(pos)
                    }
                }
            }
            val words = arabicText.trim().split(Regex("\\s+"))
            buildAnnotatedString {
                words.forEachIndexed { idx, word ->
                    val pos1 = idx + 1
                    if (pos1 in matchedPositions) {
                        withStyle(
                            SpanStyle(
                                color = palette.accent,
                                fontWeight = FontWeight.Bold,
                                background = palette.accent.copy(alpha = 0.16f),
                            ),
                        ) {
                            append(word)
                        }
                    } else {
                        withStyle(SpanStyle(color = palette.text)) {
                            append(word)
                        }
                    }
                    if (idx < words.lastIndex) append(' ')
                }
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
                    text = "$surahName · ${hit.verseKey.asKeyString()}",
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = palette.accent,
                )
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
