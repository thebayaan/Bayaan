package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.bayaan.core.ffi.FfiAudioUnitTarget
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import kotlinx.coroutines.CancellationException

/** A verse of a rewayah other than Hafs: its own number and the Hafs verses it covers. */
@Immutable
internal data class RangeUnit(
    val key: VerseKey,
    val hafsFirst: VerseKey,
    val hafsLast: VerseKey,
)

/**
 * Numbering of the range pickers (`utils/playbackRangePicker.ts`): the verses of the mushaf on
 * screen, in its own numbers. While another rewayah's verses are not available the pickers count
 * Hafs verses, and [isHafsFallback] asks for them to be labelled as such.
 */
@Immutable
internal class RangeNumbering(
    private val unitsBySurah: Map<Int, List<RangeUnit>>?,
    val isHafsFallback: Boolean,
) {
    /** The verses the ayah grid of [surah] offers. */
    fun verses(surah: Int): List<VerseKey> =
        if (unitsBySurah != null) {
            unitsBySurah[surah].orEmpty().map { it.key }
        } else {
            (1..(RustQuranMetadata.maxAyahForSurah(surah) ?: 0)).map { VerseKey(surah, it) }
        }

    /** [verse] when it is one of the shown rewayah's own verses; null while the pickers count Hafs verses. */
    fun ownVerse(verse: VerseKey?): VerseKey? =
        verse?.takeIf { unitsBySurah?.get(it.surah).orEmpty().any { unit -> unit.key == it } }

    /** [units] when they are what [hafs] was started with, and not left over from another range. */
    fun ownRange(units: Pair<VerseKey, VerseKey>?, hafs: Pair<VerseKey, VerseKey>?): Pair<VerseKey, VerseKey>? =
        units?.takeIf { unitsBySurah != null && hafs != null && hafsRange(it.first, it.second) == hafs }

    /** The first verse that holds the Hafs verse [hafs], or the next one when none does. */
    fun startFor(hafs: VerseKey?): VerseKey? =
        if (hafs == null || unitsBySurah == null) {
            hafs
        } else {
            unitsBySurah[hafs.surah]?.firstOrNull { it.hafsLast >= hafs }?.key
        }

    /** The last verse that holds the Hafs verse [hafs], or the one before when none does. */
    fun endFor(hafs: VerseKey?): VerseKey? =
        if (hafs == null || unitsBySurah == null) {
            hafs
        } else {
            unitsBySurah[hafs.surah]?.lastOrNull { it.hafsFirst <= hafs }?.key
        }

    /**
     * The verses that hold the Hafs verses [hafs] of one surah. Some begin or end inside a Hafs verse, so those that
     * begin and end where the range does come first. One Hafs verse opens on one verse: [recited] when it is among them.
     */
    fun rangeHolding(hafs: Pair<VerseKey, VerseKey>, recited: VerseKey? = null): Pair<VerseKey, VerseKey> {
        val units = unitsBySurah?.get(hafs.first.surah)?.takeIf { it.isNotEmpty() } ?: return hafs
        val holding = units.filter { it.hafsLast >= hafs.first && it.hafsFirst <= hafs.second }
            .ifEmpty { listOf(units.firstOrNull { it.hafsLast >= hafs.first } ?: units.last()) }
        val exact = holding.filter { it.hafsFirst == hafs.first && it.hafsLast == hafs.second }
        val first = holding.firstOrNull { it.hafsFirst == hafs.first } ?: holding.first()
        if (hafs.first == hafs.second) {
            val one = exact.ifEmpty { holding }.firstOrNull { it.key == recited } ?: exact.firstOrNull() ?: first
            return one.key to one.key
        }
        val last = holding.lastOrNull { it.key >= first.key && it.hafsLast == hafs.second } ?: holding.last()
        return first.key to last.key
    }

    /** [verse] of [rewayah] as the player takes it; null while the pickers count Hafs verses. */
    fun audioUnit(rewayah: RewayahId, verse: VerseKey): FfiAudioUnitTarget? =
        unitsBySurah?.get(verse.surah)?.firstOrNull { it.key == verse }?.let {
            FfiAudioUnitTarget(
                rewayah = rewayah.toFfi(),
                surah = verse.surah.toUShort(),
                ayah = verse.ayah.toUShort(),
                hafsFirstAyah = it.hafsFirst.ayah.toUShort(),
                hafsLastAyah = it.hafsLast.ayah.toUShort(),
            )
        }

    /** The Hafs verses that [start]..[end] cover, or null when either is not a verse here. */
    fun hafsRange(start: VerseKey, end: VerseKey): Pair<VerseKey, VerseKey>? {
        if (unitsBySurah == null) return start to end
        val first = unitsBySurah[start.surah]?.firstOrNull { it.key == start } ?: return null
        val last = unitsBySurah[end.surah]?.firstOrNull { it.key == end } ?: return null
        return first.hafsFirst to last.hafsLast
    }

    /** [start] and [end] as the shown rewayah's own verses, once when they are one; empty in Hafs numbers. */
    fun unitKeys(start: VerseKey, end: VerseKey): List<String> =
        if (unitsBySurah == null) emptyList() else listOf(start.asKeyString(), end.asKeyString()).distinct()

    /** Saved form of a picked verse: a pick made in the other numbering is not read back. */
    fun save(verse: VerseKey): String = "$tag|${verse.surah}|${verse.ayah}"

    fun restore(saved: String?): VerseKey? {
        val parts = saved?.split('|')?.takeIf { it.size == 3 && it[0] == tag } ?: return null
        return VerseKey(parts[1].toIntOrNull() ?: return null, parts[2].toIntOrNull() ?: return null)
    }

    private val tag: String get() = if (unitsBySurah != null) "own" else "hafs"

    companion object {
        val Hafs = RangeNumbering(unitsBySurah = null, isHafsFallback = false)
        val HafsFallback = RangeNumbering(unitsBySurah = null, isHafsFallback = true)
    }
}

/**
 * `"106:5"` of a rewayah that counts more verses than Hafs. `VerseKey.parse` checks against the Hafs
 * counts and would refuse it.
 */
internal fun unitVerseKeyOrNull(unitKey: String): VerseKey? {
    val parts = unitKey.split(':')
    return VerseKey(parts.getOrNull(0)?.toIntOrNull() ?: return null, parts.getOrNull(1)?.toIntOrNull() ?: return null)
}

internal fun FfiVerseUnit.toRangeUnit(): RangeUnit? {
    val hafs = hafsKeys.mapNotNull { key ->
        val parts = key.split(':').map { it.toIntOrNull() }
        val hafsSurah = parts.getOrNull(0) ?: return@mapNotNull null
        VerseKey(hafsSurah, parts.getOrNull(1) ?: return@mapNotNull null)
    }
    if (hafs.isEmpty()) return null
    return RangeUnit(VerseKey(surah.toInt(), ayah.toInt()), hafs.min(), hafs.max())
}

/**
 * Verses of [rewayah] for the pickers, read one surah at a time as they are asked for. The
 * pickers move to the rewayah's own numbers once the surahs of the shown range have loaded.
 */
@Stable
internal class RangeUnitsState(
    private val repository: BayaanRepository?,
    private val rewayah: RewayahId,
) {
    private var units by mutableStateOf<Map<Int, List<RangeUnit>>>(emptyMap())
    private var isReady by mutableStateOf(false)

    val numbering: RangeNumbering by derivedStateOf {
        when {
            rewayah == RewayahId.HAFS -> RangeNumbering.Hafs
            isReady -> RangeNumbering(units, isHafsFallback = false)
            else -> RangeNumbering.HafsFallback
        }
    }

    /** Loads the surahs of the shown range; stays on Hafs numbers when one cannot be read. */
    suspend fun loadRange(surahs: Set<Int>) {
        if (surahs.isNotEmpty() && surahs.all { load(it) }) isReady = true
    }

    /** True when the verses of [surah] are available. */
    suspend fun load(surah: Int): Boolean {
        if (rewayah == RewayahId.HAFS || repository == null) return false
        if (surah in units) return true
        val loaded = try {
            repository.rewayahVerseUnitsForSurah(rewayah, surah).mapNotNull { it.toRangeUnit() }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            emptyList()
        }
        if (loaded.isEmpty()) return false
        units = units + (surah to loaded)
        return true
    }
}

/** The surah of a verse saved by [RangeNumbering.save], in either numbering. */
internal fun savedVerseSurah(saved: String?): Int? = saved?.split('|')?.getOrNull(1)?.toIntOrNull()
