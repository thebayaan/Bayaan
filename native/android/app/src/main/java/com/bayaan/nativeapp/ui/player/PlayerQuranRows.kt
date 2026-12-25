package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.graphics.Color
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioUnitTarget
import com.bayaan.core.ffi.FfiReadingEntry
import com.bayaan.core.ffi.FfiReadingVerse
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.share.HafsVersePart
import com.bayaan.nativeapp.ui.mushaf.bundledRewayahNamed
import com.bayaan.nativeapp.ui.mushaf.silahRangesByWord
import com.bayaan.nativeapp.ui.mushaf.toAudioUnit
import com.bayaan.nativeapp.ui.mushaf.unitVerseKeyOrNull
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

/** One verse of the playing rewayah, in its own numbering (`verseUnitRows.ts`). */
@Immutable
internal data class PlayerQuranRow(
    val key: String,
    /** `"1:6"`; null for the unnumbered Fatiha basmala, which is no verse. */
    val label: String?,
    /** Hafs verse of the first word: seeking, bookmarks and study use Hafs keys. */
    val verseKey: VerseKey,
    val hafsKeys: List<VerseKey>,
    val words: List<FfiReadingWord>,
    /** Hafs verses whose translation this row shows: each under the first row holding it. */
    val translationKeys: List<VerseKey>,
    /** Hafs verses of this row that the rewayah divides between verses. */
    val dividedParts: List<HafsVersePart> = emptyList(),
)

/**
 * The rows of the projected [verses], one for each verse. The engine gives a verse that crosses a page whole on
 * both pages, so a word counts once however often it comes.
 */
internal fun buildPlayerRows(verses: List<FfiReadingVerse>): List<PlayerQuranRow> {
    val rows = verses.groupBy { it.rowKey }.map { (key, parts) ->
        val words = parts.flatMap { it.words }.distinctBy { Triple(it.wordId, it.isAyahEnd, it.text) }
        val hafsKeys = words.map { it.verseKey.toAppModel() }.distinct()
        PlayerQuranRow(
            key = key,
            label = parts.first().displayLabel,
            verseKey = parts.first().verseKey.toAppModel(),
            hafsKeys = hafsKeys,
            words = words,
            translationKeys = hafsKeys,
        )
    }
    val holders = rows.flatMap { row -> row.hafsKeys.map { it to row } }.groupBy({ it.first }, { it.second })
    return rows.map { row ->
        row.copy(
            translationKeys = row.hafsKeys.filter { holders.getValue(it).first() == row },
            dividedParts = row.hafsKeys
                .filter { holders.getValue(it).size > 1 }
                .map { key -> HafsVersePart(key.asKeyString(), holders.getValue(key).mapNotNull { it.label }) },
        )
    }
}

/** A row of the player as the verse sheet acts on it (`unitVerseActionsPayload`). */
@Immutable
data class PlayerVerseSelection(
    val rowKey: String,
    /** Hafs verse of the row's first word. */
    val verseKey: VerseKey,
    /** Every Hafs verse the row holds words of. */
    val hafsKeys: List<VerseKey>,
    /** The row's own verse in another rewayah's numbering; empty for Hafs and for the unnumbered basmala. */
    val unitKeys: List<String> = emptyList(),
    /** The Hafs verse and position of the word to study, when a word was chosen. */
    val wordVerseKey: VerseKey? = null,
    val wordPosition: Int? = null,
) {
    /** A word of the unnumbered Fatiha basmala, which is no verse to act on: Word Study alone. */
    val isWordStudyOnly: Boolean get() = rowKey == UNNUMBERED_BASMALA_ROW_KEY
}

/** `row_key` of the unnumbered Fatiha basmala (Rust `reading.rs`, RN `UNNUMBERED_BASMALA_ROW_KEY`). */
private const val UNNUMBERED_BASMALA_ROW_KEY = "basmala"

internal fun PlayerQuranRow.selection(rewayah: RewayahId, word: Pair<VerseKey, Int>? = null) = PlayerVerseSelection(
    rowKey = key,
    verseKey = verseKey,
    hafsKeys = hafsKeys,
    unitKeys = if (rewayah == RewayahId.HAFS) emptyList() else listOfNotNull(label),
    wordVerseKey = word?.first,
    wordPosition = word?.second,
)

/** The verse [unitKey] of [rewayah] as the players take it; null in Hafs and when it cannot be read. */
internal suspend fun BayaanRepository.audioUnitOf(rewayah: RewayahId, unitKey: String?): FfiAudioUnitTarget? {
    if (rewayah == RewayahId.HAFS || unitKey == null) return null
    val surah = unitVerseKeyOrNull(unitKey)?.surah ?: return null
    return try {
        rewayahVerseUnitsForSurah(rewayah, surah).firstOrNull { it.key == unitKey }?.toAudioUnit(rewayah)
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        null
    }
}

/** The verse being recited: all its Hafs verses, and its own number when the timings use the reciter's. */
@Immutable
data class PlayerRecitedVerse(
    val hafsKeys: List<VerseKey>,
    /** `"1:6"` in the reciter's rewayah; null when the timings are numbered as Hafs. */
    val reciterVerseKey: String? = null,
)

/** The verse this state's position is in, or null when none is known. */
internal fun PlayerUiState.recitedVerse(): PlayerRecitedVerse? {
    val mapped = activeMappedAyah
    val mushaf = mushafState?.takeIf { activeChannel == FfiAudioChannel.MUSHAF }
    val keys = (mapped?.hafsKeys ?: mushaf?.currentVerseKeys.orEmpty())
        .mapNotNull { VerseKey.parse(it) }
        .ifEmpty { listOfNotNull(activeVerseKey) }
    if (keys.isEmpty()) return null
    // A Mushaf session's `currentAyah` counts in the numbering of its timings.
    val ownKey = mapped?.reciterVerseKey ?: mushaf?.let { "${it.currentSurah}:${it.currentAyah}" }
    return PlayerRecitedVerse(
        hafsKeys = keys,
        reciterVerseKey = ownKey.takeIf { timingNumberingMode == FfiTimingNumberingMode.RIWAYAH },
    )
}

/**
 * Indices of the rows being recited (`playbackBandUnits`): the reciter's own verse when the timings are
 * numbered in [rewayah] (Warsh 1:6 alone, not all of Hafs 1:7), else every row holding a recited Hafs verse.
 */
internal fun recitedRows(rows: List<PlayerQuranRow>, rewayah: RewayahId, recited: PlayerRecitedVerse?): List<Int> {
    if (recited == null) return emptyList()
    if (rewayah != RewayahId.HAFS && recited.reciterVerseKey != null) {
        val own = rows.indexOfFirst { it.label == recited.reciterVerseKey }
        if (own >= 0) return listOf(own)
    }
    return rows.indices.filter { index ->
        rows[index].label != null && rows[index].hafsKeys.any(recited.hafsKeys::contains)
    }
}

/**
 * The verses of [surah] in [rewayah]. The surah is read whole or not at all (empty): a missing page
 * would leave out verses without a sign.
 */
internal suspend fun BayaanRepository.loadPlayerRows(
    surah: SurahMeta,
    rewayah: RewayahId,
    darkMode: Boolean,
    tajweedEnabled: Boolean,
): List<PlayerQuranRow> {
    val script = MushafScript.MADANI_1421
    val firstPage = getPageForVerse(VerseKey(surah.id, 1), script)
    val lastPage = getPageForVerse(VerseKey(surah.id, surah.versesCount), script)
    val pages = coroutineScope {
        (firstPage..lastPage).map { page ->
            async { getVerseByVersePage(script, rewayah, page, darkMode, tajweedEnabled, NumberingSystem.ARAB) }
        }.awaitAll()
    }
    if (pages.any { it == null }) return emptyList()
    val verses = pages.filterNotNull()
        .flatMap { it.entries }
        .mapNotNull { (it as? FfiReadingEntry.Verse)?.verse }
        .filter { it.verseKey.surah.toInt() == surah.id }
    return buildPlayerRows(verses)
}

/** What "Show differences" marks in a surah: the words that differ from Hafs and the silah letters. */
@Immutable
internal data class PlayerRewayahMarks(
    val wordIds: Set<UInt>,
    val wordColor: Color,
    /** Character ranges inside a word's text, by word id. */
    val silahSpans: Map<Long, List<IntRange>>,
    val silahColor: Color,
)

/** The marks of [surah] in [rewayah], or null when it has none. */
internal suspend fun BayaanRepository.loadPlayerRewayahMarks(surah: SurahMeta, rewayah: RewayahId): PlayerRewayahMarks? {
    if (rewayah == RewayahId.HAFS) return null
    val script = MushafScript.MADANI_1421
    val firstPage = getPageForVerse(VerseKey(surah.id, 1), script)
    val lastPage = getPageForVerse(VerseKey(surah.id, surah.versesCount), script)
    val pages = coroutineScope {
        (firstPage..lastPage).map { page ->
            async {
                getPageRewayahDiffs(script, rewayah, page)?.let { diffs ->
                    val silah = if (diffs.silahSpans.isEmpty()) {
                        emptyMap()
                    } else {
                        silahRangesByWord(getMushafPage(page, script, rewayah).lines, diffs.silahSpans)
                    }
                    diffs to silah
                }
            }
        }.awaitAll()
    }.filterNotNull()
    val colors = pages.firstOrNull()?.first ?: return null
    return PlayerRewayahMarks(
        wordIds = pages.flatMapTo(HashSet()) { (diffs, _) -> diffs.wordDiffs.map { it.wordId } },
        wordColor = Color(colors.diffBackgroundArgb.toInt()),
        silahSpans = buildMap { pages.forEach { (_, silah) -> putAll(silah) } },
        silahColor = Color(colors.silahColorArgb.toInt()),
    )
}

/** The ornamental header of [surah]. For 18 surahs it is at the foot of the page before their first verse. */
internal suspend fun BayaanRepository.loadSurahBanner(surah: SurahMeta, rewayah: RewayahId): FfiSurahBannerDescriptor? =
    listOf(surah.startPage, surah.startPage - 1).filter { it > 0 }.firstNotNullOfOrNull { page ->
        getPageDecorations(MushafScript.MADANI_1421, rewayah, page)
            ?.surahBanners?.firstOrNull { it.surahNumber.toInt() == surah.id }
    }

/** The rewayah [track] recites (`useCurrentTrackRewayah.ts`): its catalog recording, else its own name, else Hafs. */
internal suspend fun BayaanRepository.resolveTrackRewayah(track: AudioTrack): RewayahId {
    val raw = track.rewayahId?.trim()?.takeIf { it.isNotEmpty() } ?: return RewayahId.HAFS
    val recording = try {
        track.reciterId?.takeIf { it.isNotBlank() }?.let { getReciter(it) }?.rewayat?.firstOrNull { it.id == raw }
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        null
    }
    return if (recording != null) recording.rewayahId ?: RewayahId.HAFS else bundledRewayahNamed(raw) ?: RewayahId.HAFS
}

/** The rewayah of [track] for [PlayerQuranView], or null until it is known. */
@Composable
internal fun rememberTrackRewayah(repository: BayaanRepository?, track: AudioTrack?): RewayahId? {
    val resolved by produceState<Pair<String, RewayahId>?>(null, repository, track?.id, track?.reciterId, track?.rewayahId) {
        value = if (repository != null && track != null) track.id to repository.resolveTrackRewayah(track) else null
    }
    return resolved?.takeIf { it.first == track?.id }?.second
}
