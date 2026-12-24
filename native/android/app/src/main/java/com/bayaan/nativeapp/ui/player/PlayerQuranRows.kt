package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import com.bayaan.core.ffi.FfiReadingEntry
import com.bayaan.core.ffi.FfiReadingVerse
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.share.HafsVersePart
import com.bayaan.nativeapp.ui.mushaf.matchSupportedRewayahSlug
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

/** The rows of the projected [verses]; a verse that continues on the next page is one row. */
internal fun buildPlayerRows(verses: List<FfiReadingVerse>): List<PlayerQuranRow> {
    val rows = verses.groupBy { it.rowKey }.map { (key, parts) ->
        val words = parts.flatMap { it.words }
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

/** Every verse of a Hafs surah, each with its words once [rows] holds them. */
internal fun hafsPlayerRows(surah: SurahMeta, rows: List<PlayerQuranRow> = emptyList()): List<PlayerQuranRow> {
    val loaded = rows.associateBy { it.verseKey }
    return (1..surah.versesCount).map { ayah ->
        val verseKey = VerseKey(surah.id, ayah)
        loaded[verseKey] ?: PlayerQuranRow(
            key = verseKey.asKeyString(),
            label = verseKey.asKeyString(),
            verseKey = verseKey,
            hafsKeys = listOf(verseKey),
            words = emptyList(),
            translationKeys = listOf(verseKey),
        )
    }
}

/**
 * The verses of [surah] in [rewayah]. Another rewayah's surah is read whole or not at all (empty): a
 * missing page would leave out verses without a sign.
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
    if (rewayah != RewayahId.HAFS && pages.any { it == null }) return emptyList()
    val verses = pages.filterNotNull()
        .flatMap { it.entries }
        .mapNotNull { (it as? FfiReadingEntry.Verse)?.verse }
        .filter { it.verseKey.surah.toInt() == surah.id }
    val rows = buildPlayerRows(verses)
    return if (rewayah == RewayahId.HAFS) hafsPlayerRows(surah, rows) else rows
}

/** The rewayah [track] recites (`useCurrentTrackRewayah.ts`): its catalog recording, else its own slug, else Hafs. */
internal suspend fun BayaanRepository.resolveTrackRewayah(track: AudioTrack): RewayahId {
    val raw = track.rewayahId?.trim()?.takeIf { it.isNotEmpty() } ?: return RewayahId.HAFS
    val recording = try {
        track.reciterId?.takeIf { it.isNotBlank() }?.let { getReciter(it) }?.rewayat?.firstOrNull { it.id == raw }
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        null
    }
    return if (recording != null) recording.rewayahId ?: RewayahId.HAFS else matchSupportedRewayahSlug(raw) ?: RewayahId.HAFS
}

/** The rewayah of [track] for [PlayerQuranView], or null until it is known. */
@Composable
internal fun rememberTrackRewayah(repository: BayaanRepository?, track: AudioTrack?): RewayahId? {
    val resolved by produceState<Pair<String, RewayahId>?>(null, repository, track?.id, track?.reciterId, track?.rewayahId) {
        value = if (repository != null && track != null) track.id to repository.resolveTrackRewayah(track) else null
    }
    return resolved?.takeIf { it.first == track?.id }?.second
}
