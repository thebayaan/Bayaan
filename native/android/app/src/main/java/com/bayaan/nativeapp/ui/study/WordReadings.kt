package com.bayaan.nativeapp.ui.study

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafLineType
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.QuranText
import kotlinx.coroutines.CancellationException

// ── Readings of one word (services/mushaf/wordReadingsFormat.ts) ─────────────

/**
 * Hafs verses whose word-by-word data writes بَعْدَ مَا as one word over two mushaf slots, and that
 * word's position.
 */
private val WBW_JOINED_WORDS = mapOf(VerseKey(2, 181) to 3, VerseKey(8, 6) to 4, VerseKey(13, 37) to 8)

/** Word-by-word position of the word at mushaf slot [slotPosition]. */
internal fun wbwPositionOf(verseKey: VerseKey, slotPosition: Int): Int {
    val joined = WBW_JOINED_WORDS[verseKey] ?: return slotPosition
    return if (slotPosition > joined) slotPosition - 1 else slotPosition
}

/** Mushaf slots of the word at word-by-word position [wbwPosition]. */
internal fun slotPositionsOf(verseKey: VerseKey, wbwPosition: Int): List<Int> {
    val joined = WBW_JOINED_WORDS[verseKey]
    return when {
        joined == null || wbwPosition < joined -> listOf(wbwPosition)
        wbwPosition == joined -> listOf(joined, joined + 1)
        else -> listOf(wbwPosition + 1)
    }
}

/** How the readings of a word reach over a neighbour: one rewayah writes the two Hafs words as one. */
internal enum class ReadingSpan { NEXT, PREVIOUS }

/** The readings of one word: [slot] is null when the index has no row, which means all read it alike. */
@Immutable
internal data class WordReading(
    val verseKey: VerseKey,
    /** Every mushaf slot the readings cover. */
    val slotPositions: List<Int>,
    val slot: WordReadingSlot?,
    val span: ReadingSpan? = null,
) {
    val differs: Boolean get() = slot != null && slot.groups.size > 1
}

/** The readings of [slot]. The two rows of words read together are neighbours with the same texts. */
internal fun readingOf(slot: WordReadingSlot, verseSlots: List<WordReadingSlot>): WordReading {
    fun isOther(other: WordReadingSlot, position: Int) =
        other.position == position && other.texts == slot.texts && other.groups == slot.groups

    val coversTwoWords = ' ' in slot.texts.firstOrNull().orEmpty()
    val span = when {
        !coversTwoWords -> null
        verseSlots.any { isOther(it, slot.position + 1) } -> ReadingSpan.NEXT
        verseSlots.any { isOther(it, slot.position - 1) } -> ReadingSpan.PREVIOUS
        else -> null
    }
    val positions = when (span) {
        ReadingSpan.NEXT -> listOf(slot.position, slot.position + 1)
        ReadingSpan.PREVIOUS -> listOf(slot.position - 1, slot.position)
        null -> listOf(slot.position)
    }
    return WordReading(
        verseKey = slot.verseKey,
        slotPositions = positions.flatMap { slotPositionsOf(slot.verseKey, it) },
        slot = slot,
        span = span,
    )
}

/** The readings of the word at word-by-word position [wbwPosition], from every row of its verse. */
internal fun readingAt(verseKey: VerseKey, wbwPosition: Int, verseSlots: List<WordReadingSlot>): WordReading {
    val slot = verseSlots.firstOrNull { it.position == wbwPosition }
        ?: return WordReading(verseKey, slotPositionsOf(verseKey, wbwPosition), slot = null)
    return readingOf(slot, verseSlots)
}

/** What the section says under the readings (`wordReadingsLabels.ts` `readingNotes`). */
@Immutable
internal data class ReadingNotes(
    val joined: List<RewayahId>,
    val apart: List<RewayahId>,
    val verseEnds: List<Pair<Int, List<RewayahId>>>,
    val noVerseEnd: List<RewayahId>,
    val basmalaUnnumbered: List<RewayahId>,
    val silah: List<RewayahId>,
)

internal fun readingNotes(slot: WordReadingSlot): ReadingNotes {
    val hafsWords = slot.texts.firstOrNull()?.takeIf { it.isNotEmpty() }?.split(' ')?.size
    fun membersWhere(test: (MemberReadingOverride) -> Boolean) = slot.memberOverrides.filter(test).map { it.rewayah }
    return ReadingNotes(
        joined = membersWhere { it.wordCountOverride != null && hafsWords != null && it.wordCountOverride < hafsWords },
        apart = membersWhere { it.wordCountOverride != null && hafsWords != null && it.wordCountOverride > hafsWords },
        verseEnds = slot.memberOverrides
            .filter { (it.verseEndOverride ?: 0) > 0 }
            .groupBy({ it.verseEndOverride ?: 0 }, { it.rewayah })
            .toSortedMap()
            .toList(),
        noVerseEnd = membersWhere { it.verseEndOverride == 0 && it.rewayah !in slot.unnumberedBasmalaMembers },
        basmalaUnnumbered = slot.unnumberedBasmalaMembers,
        silah = membersWhere { it.silahIndices.isNotEmpty() },
    )
}

/** A reader's own text of the word, on a line of its own under its group. */
@Immutable
internal data class MemberLine(
    val rewayah: RewayahId,
    val text: String,
    val silahIndices: List<Int> = emptyList(),
)

/**
 * The lines under [group] in member order: each reader whose own text is recorded, and the current
 * rewayah when its mushaf spells the word otherwise ([currentOwnText]). A reading of one reader whose
 * own text is the group's gets no second, identical line.
 */
internal fun memberLines(
    slot: WordReadingSlot,
    group: ReadingGroup,
    currentRewayah: RewayahId,
    currentOwnText: String?,
): List<MemberLine> = group.members.mapNotNull { member ->
    val own = slot.memberOverrides.firstOrNull { it.rewayah == member && !it.ownText.isNullOrBlank() }
    when {
        own?.ownText != null ->
            if (group.members.size == 1 && own.ownText == group.text) null else MemberLine(member, own.ownText, own.silahIndices)
        member == currentRewayah && currentRewayah != RewayahId.HAFS && currentOwnText != null &&
            currentOwnText != group.text && group.kind != ReadingGroupKind.OMITTED -> MemberLine(member, currentOwnText)
        else -> null
    }
}

/** Silah of the group's own text: its first member's, when that member's text is the group's. */
internal fun groupSilah(slot: WordReadingSlot, group: ReadingGroup): List<Int> {
    val owner = slot.memberOverrides.firstOrNull { it.rewayah == group.members.firstOrNull() }
    return if (owner != null && owner.ownText == group.text) owner.silahIndices else emptyList()
}

private const val END_OF_AYAH = '\u06DD'

/** The words of a rewayah at [positions], without its verse numbers; null when it has none there. */
internal fun ownWordText(verseWords: Map<Int, String>, positions: List<Int>): String? = positions
    .flatMap { verseWords[it].orEmpty().split(' ') }
    .filter { it.isNotEmpty() && !it.startsWith(END_OF_AYAH) }
    .joinToString(" ")
    .ifEmpty { null }

// ── Names (services/rewayah/RewayahIdentity.ts, wordReadingsLabels.ts) ───────

private fun narratorKey(rewayah: RewayahId): String = when (rewayah) {
    RewayahId.HAFS -> "hafs"
    RewayahId.SHUBAH -> "shubah"
    RewayahId.BAZZI -> "bazzi"
    RewayahId.QUNBUL -> "qunbul"
    RewayahId.WARSH -> "warsh"
    RewayahId.QALUN -> "qalun"
    RewayahId.DURI -> "duri"
    RewayahId.SUSI -> "susi"
}

/** Key and English name of the reader a rewayah transmits. */
private fun readerOf(rewayah: RewayahId): Pair<String, String> = when (rewayah) {
    RewayahId.HAFS, RewayahId.SHUBAH -> "asim" to "Asim"
    RewayahId.BAZZI, RewayahId.QUNBUL -> "ibnKathir" to "Ibn Kathir"
    RewayahId.WARSH, RewayahId.QALUN -> "nafi" to "Nafi'"
    RewayahId.DURI, RewayahId.SUSI -> "abuAmr" to "Abu Amr"
}

/** The narrator alone ("Al-Duri", where the short label is "Al-Duri (Abu Amr)"). */
internal fun narratorName(rewayah: RewayahId, strings: BayaanStrings): String =
    strings.get("content:rewayat.people.${narratorKey(rewayah)}", rewayah.shortLabel)

private fun listSeparator(strings: BayaanStrings): String = strings.get("sheets:wordReadings.listSeparator", ", ")

/** "Hafs, Shu'bah (Asim) · Warsh (Nafi')": narrators under their reader, in member order. */
internal fun narratorsLabel(rewayat: List<RewayahId>, strings: BayaanStrings): String = rewayat
    .groupBy(::readerOf)
    .map { (reader, narrators) ->
        val (readerKey, readerName) = reader
        val names = narrators.joinToString(listSeparator(strings)) { narratorName(it, strings) }
        val shownReader = strings.get("content:rewayat.people.$readerKey", readerName)
        strings.format(
            "sheets:wordReadings.narrators",
            mapOf("narrators" to names, "reader" to shownReader),
            fallback = "$names ($shownReader)",
        )
    }
    .joinToString(strings.get("sheets:wordReadings.clusterSeparator", " · "))

/** "Warsh, Al-Duri (Abu Amr)": rewayat named alone, in the notes. */
private fun rewayahNames(rewayat: List<RewayahId>, strings: BayaanStrings): String =
    rewayat.joinToString(listSeparator(strings)) {
        strings.get("content:rewayah.short.${it.canonicalSlug}", it.shortLabel)
    }

internal fun readingSummary(reading: WordReading, strings: BayaanStrings): String {
    val silah = reading.slot?.let(::readingNotes)?.silah.orEmpty()
    return when {
        reading.differs -> strings.get("sheets:wordReadings.differs", "Read differently across the rewayat")
        silah.isNotEmpty() -> {
            val names = rewayahNames(silah, strings)
            strings.format(
                "sheets:wordReadings.alikeWithSilah",
                mapOf("names" to names),
                fallback = "Read the same way in all 8 rewayat; silah in $names",
            )
        }
        else -> strings.get("sheets:wordReadings.alike", "Read the same way in all 8 rewayat")
    }
}

internal fun readingNoteLines(reading: WordReading, strings: BayaanStrings): List<String> = buildList {
    val slot = reading.slot ?: return@buildList
    val notes = readingNotes(slot)
    fun addNames(key: String, rewayat: List<RewayahId>, fallback: String) {
        if (rewayat.isEmpty()) return
        val names = rewayahNames(rewayat, strings)
        add(strings.format("sheets:wordReadings.$key", mapOf("names" to names), fallback = "$fallback $names"))
    }
    addNames("writtenJoined", notes.joined, "Written as one word in")
    addNames("writtenApart", notes.apart, "Written as two words in")
    for ((verse, rewayat) in notes.verseEnds) {
        val names = rewayahNames(rewayat, strings)
        val number = strings.formatNumber(verse)
        add(
            strings.format(
                "sheets:wordReadings.verseEndHere",
                mapOf("verse" to number, "names" to names),
                fallback = "Verse $number ends after this word in $names",
            ),
        )
    }
    addNames("noVerseEndHere", notes.noVerseEnd, "No verse ends after this word in")
    addNames("basmalaUnnumbered", notes.basmalaUnnumbered, "Bismillah is not counted as a verse of al-Fatiha in")
}

// ── Loading ──────────────────────────────────────────────────────────────────

internal sealed interface VerseReadingsState {
    data object Loading : VerseReadingsState

    data class Ready(val slots: List<WordReadingSlot>) : VerseReadingsState

    data class Failed(val retry: () -> Unit) : VerseReadingsState
}

/**
 * The readings index rows of a Hafs verse. [known] are rows the caller already has: a verse without
 * any is read here, since an empty list does not say whether its words are read alike or not loaded.
 */
@Composable
internal fun rememberVerseReadings(verseKey: VerseKey, known: List<WordReadingSlot>): VerseReadingsState {
    val repository = LocalBayaanRepository.current
    if (known.isNotEmpty() || repository == null) return remember(known) { VerseReadingsState.Ready(known) }
    var attempt by remember(verseKey) { mutableIntStateOf(0) }
    val state by produceState<Pair<VerseKey, VerseReadingsState>?>(null, repository, verseKey, attempt) {
        value = null
        val slots = try {
            RustVerseStudyGateway(repository).getVerseReadings(verseKey)
                // The index also answers with no rows when the mushaf databases are missing.
                .takeIf { it.isNotEmpty() || repository.loadHafsWords(listOf(verseKey)).isNotEmpty() }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
        value = verseKey to (slots?.let(VerseReadingsState::Ready) ?: VerseReadingsState.Failed { attempt++ })
    }
    return state?.takeIf { it.first == verseKey }?.second ?: VerseReadingsState.Loading
}

/** Words of a Hafs verse in [rewayah] by mushaf slot; a slot the rewayah leaves out is blank. */
internal suspend fun BayaanRepository.loadRewayahWords(verseKey: VerseKey, rewayah: RewayahId): Map<Int, String> {
    val page = getPageForVerse(verseKey, MushafScript.MADANI_1421)
    return getMushafPage(page, MushafScript.MADANI_1421, rewayah).lines
        .filter { it.lineType == MushafLineType.AYAH }
        .flatMap { it.words }
        .filter { it.verseKey == verseKey }
        .associate { it.position to it.text }
}

/** The current rewayah's own words of a verse; empty for Hafs, whose text the readings show, and until loaded. */
@Composable
internal fun rememberRewayahWords(verseKey: VerseKey, rewayah: RewayahId): Map<Int, String> {
    val repository = LocalBayaanRepository.current
    if (repository == null || rewayah == RewayahId.HAFS) return emptyMap()
    val words by produceState<Pair<VerseKey, Map<Int, String>>?>(null, repository, verseKey, rewayah) {
        val loaded = try {
            repository.loadRewayahWords(verseKey, rewayah)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            emptyMap()
        }
        value = verseKey to loaded
    }
    return words?.takeIf { it.first == verseKey }?.second.orEmpty()
}

// ── Section (components/sheets/verse-actions/WordReadingsSection.tsx) ────────

/** The Readings part of a word card: loading, failed with a retry, or the readings of the word. */
@Composable
internal fun WordReadingsSection(
    readings: VerseReadingsState,
    verseKey: VerseKey,
    wbwPosition: Int,
    currentRewayah: RewayahId,
    currentWords: Map<Int, String>,
    script: MushafScript,
    palette: StudyPalette,
    fontScale: Float,
    onViewAllVerseReadings: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        WordSectionTitle(
            title = strings.get("sheets:wordReadings.title", "Readings"),
            palette = palette,
            overline = true,
            onOpenAll = onViewAllVerseReadings,
        )
        when (readings) {
            VerseReadingsState.Loading -> CircularProgressIndicator(
                color = palette.textSecondary,
                modifier = Modifier.size(20.dp),
            )
            is VerseReadingsState.Failed -> Column {
                Text(
                    text = strings.get("sheets:wordReadings.loadFailed", "Couldn't load the readings."),
                    fontSize = 13.sp,
                    color = palette.textSecondary,
                )
                Box(
                    modifier = Modifier
                        .heightIn(min = 44.dp)
                        .clickable(role = Role.Button, onClick = readings.retry)
                        .padding(vertical = 12.dp),
                ) {
                    Text(
                        text = strings.get("common:actions.tryAgain", "Try again"),
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.text,
                    )
                }
            }
            is VerseReadingsState.Ready -> {
                val reading = remember(readings, verseKey, wbwPosition) {
                    readingAt(verseKey, wbwPosition, readings.slots)
                }
                WordReadingBody(
                    reading = reading,
                    currentRewayah = currentRewayah,
                    currentOwnText = ownWordText(currentWords, reading.slotPositions),
                    script = script,
                    palette = palette,
                    fontScale = fontScale,
                )
                ReadingsFooter(palette)
            }
        }
    }
}

/** Which rewayat the readings cover, and where their text is from. */
@Composable
internal fun ReadingsFooter(palette: StudyPalette) {
    val strings = LocalBayaanStrings.current
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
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
            lineHeight = 16.sp,
            color = palette.textTertiary,
        )
    }
}

/** The summary, the groups and the notes of one word's readings. */
@Composable
internal fun WordReadingBody(
    reading: WordReading,
    currentRewayah: RewayahId,
    currentOwnText: String?,
    script: MushafScript,
    palette: StudyPalette,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    val hafsFont = rememberStudyArabicFontFamily(studyArabicScript(script, RewayahId.HAFS))
    val otherFont = rememberStudyArabicFontFamily(studyArabicScript(script, RewayahId.WARSH))
    val fontOf: (RewayahId) -> FontFamily = { if (it == RewayahId.HAFS) hafsFont else otherFont }
    val slot = reading.slot
    val shownOwnText = currentOwnText?.takeIf { currentRewayah != RewayahId.HAFS }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            text = readingSummary(reading, strings),
            fontSize = 14.sp,
            lineHeight = 20.sp,
            fontWeight = FontWeight.Medium,
            color = palette.text.copy(alpha = 0.85f),
        )
        reading.span?.let { span ->
            ReadingNote(
                text = when (span) {
                    ReadingSpan.NEXT -> strings.get(
                        "sheets:wordReadings.readTogetherNext",
                        "Read together with the next word",
                    )
                    ReadingSpan.PREVIOUS -> strings.get(
                        "sheets:wordReadings.readTogetherPrevious",
                        "Read together with the previous word",
                    )
                },
                palette = palette,
            )
        }

        if (slot != null || shownOwnText != null) {
            StudyCard(palette = palette, cornerRadiusDp = 14) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    if (slot != null) {
                        slot.groups.forEachIndexed { index, group ->
                            if (index > 0) HorizontalDivider(color = palette.rowDivider)
                            ReadingGroupRow(
                                kind = group.kind,
                                text = group.text,
                                members = group.members,
                                silahIndices = groupSilah(slot, group),
                                memberLines = memberLines(slot, group, currentRewayah, shownOwnText),
                                isCurrent = currentRewayah in group.members,
                                fontOf = fontOf,
                                palette = palette,
                                fontScale = fontScale,
                            )
                        }
                    } else if (shownOwnText != null) {
                        ReadingGroupRow(
                            kind = null,
                            text = shownOwnText,
                            members = listOf(currentRewayah),
                            silahIndices = emptyList(),
                            memberLines = emptyList(),
                            isCurrent = true,
                            fontOf = fontOf,
                            palette = palette,
                            fontScale = fontScale,
                        )
                    }
                }
            }
        }

        readingNoteLines(reading, strings).forEach { ReadingNote(it, palette) }
    }
}

@Composable
private fun ReadingNote(text: String, palette: StudyPalette) {
    Text(
        text = text,
        fontSize = 13.sp,
        lineHeight = 19.sp,
        color = palette.textSecondary,
    )
}

/** One reading and its readers; [kind] is null for the current rewayah's spelling of a word read alike. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ReadingGroupRow(
    kind: ReadingGroupKind?,
    text: String,
    members: List<RewayahId>,
    silahIndices: List<Int>,
    memberLines: List<MemberLine>,
    isCurrent: Boolean,
    fontOf: (RewayahId) -> FontFamily,
    palette: StudyPalette,
    fontScale: Float,
) {
    val strings = LocalBayaanStrings.current
    val narrators = narratorsLabel(members, strings)
    val omitted = kind == ReadingGroupKind.OMITTED
    val textOwner = if (kind == ReadingGroupKind.AS_HAFS) RewayahId.HAFS else members.firstOrNull() ?: RewayahId.HAFS
    val spoken = when {
        omitted && isCurrent -> strings.format(
            "sheets:wordReadings.notReadA11yCurrent",
            mapOf("narrators" to narrators),
            fallback = "Not read by $narrators, including the current rewayah",
        )
        omitted -> strings.format(
            "sheets:wordReadings.notReadA11y",
            mapOf("narrators" to narrators),
            fallback = "Not read by $narrators",
        )
        isCurrent -> strings.format(
            "sheets:wordReadings.groupA11yCurrent",
            mapOf("text" to text, "narrators" to narrators),
            fallback = "$text, read by $narrators, including the current rewayah",
        )
        else -> strings.format(
            "sheets:wordReadings.groupA11y",
            mapOf("text" to text, "narrators" to narrators),
            fallback = "$text, read by $narrators",
        )
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(IntrinsicSize.Min),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (kind == ReadingGroupKind.DIFFERS) {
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
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .semantics(mergeDescendants = true) { contentDescription = spoken },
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
                } else {
                    ReadingText(
                        text = text,
                        silahIndices = silahIndices,
                        fontFamily = fontOf(textOwner),
                        fontSizeSp = 24f * fontScale.coerceIn(0.85f, 1.35f),
                        palette = palette,
                    )
                }
                FlowRow(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    itemVerticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = narrators,
                        fontSize = 14.sp,
                        lineHeight = 20.sp,
                        fontWeight = FontWeight.Medium,
                        color = palette.text.copy(alpha = 0.85f),
                    )
                    if (isCurrent) {
                        Surface(
                            shape = RoundedCornerShape(999.dp),
                            color = palette.text.copy(alpha = 0.08f),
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
                if (kind == ReadingGroupKind.DIFFERS) {
                    Text(
                        text = strings.get("sheets:wordReadings.differsFromHafs", "Differs from Hafs"),
                        fontSize = 12.sp,
                        color = palette.textSecondary,
                    )
                }
            }
            memberLines.forEach { line ->
                val name = narratorName(line.rewayah, strings)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .semantics(mergeDescendants = true) {
                            contentDescription = strings.format(
                                "sheets:wordReadings.memberA11y",
                                mapOf("name" to name, "text" to line.text),
                                fallback = "$name: ${line.text}",
                            )
                        },
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = name,
                        fontSize = 12.sp,
                        color = palette.textSecondary,
                        modifier = Modifier.weight(1f),
                    )
                    ReadingText(
                        text = line.text,
                        silahIndices = line.silahIndices,
                        fontFamily = fontOf(line.rewayah),
                        fontSizeSp = 19f * fontScale.coerceIn(0.85f, 1.35f),
                        palette = palette,
                    )
                }
            }
        }
    }
}

/** A reading in the mushaf's font, its silah marks in the silah colour. */
@Composable
private fun ReadingText(
    text: String,
    silahIndices: List<Int>,
    fontFamily: FontFamily,
    fontSizeSp: Float,
    palette: StudyPalette,
) {
    val shown = remember(text, silahIndices, palette.silahTint) { withSilah(text, silahIndices, palette.silahTint) }
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        QuranText(
            text = shown,
            color = palette.text,
            fontSizeSp = fontSizeSp,
            style = digitalKhattTightTextStyle(
                fontFamily = fontFamily,
                fontSizeSp = fontSizeSp,
                color = palette.text,
            ),
            modifier = Modifier.trimDigitalKhattVerticalPadding(
                fontSizeSp = fontSizeSp,
                ascentEm = 0.80f,
                descentEm = 0.33f,
            ),
        )
    }
}

/** [text] with the UTF-16 [silahIndices] in [silahColor]. */
internal fun withSilah(text: String, silahIndices: List<Int>, silahColor: Color): AnnotatedString =
    buildAnnotatedString {
        append(text)
        for (index in silahIndices) {
            if (index in text.indices) addStyle(SpanStyle(color = silahColor), index, index + 1)
        }
    }
