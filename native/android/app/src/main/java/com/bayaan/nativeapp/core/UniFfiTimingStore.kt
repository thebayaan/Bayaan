package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAyahTiming
import com.bayaan.core.ffi.FfiEntryAyahRange
import com.bayaan.core.ffi.FfiLocalTimestampsStatus
import com.bayaan.core.ffi.FfiMappedAyahTiming
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiSurahTimingMapping
import com.bayaan.core.ffi.FfiTimingSetClass
import com.bayaan.core.ffi.FfiTrackedPositionResult
import com.bayaan.core.ffi.FfiWordTimingSegment
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.VerseKey

/** [NativeTimingStore] over the Rust engine. */
internal class UniFfiTimingStore(
    private val engine: BayaanEngine,
) : NativeTimingStore {

    // ── TimingNumberingService & Offline Cross-Surah `timestamps_v5.db` ───────

    override fun configureTimestampsCacheDb(dbPath: String) {
        engine.configureTimestampsCacheDb(dbPath)
    }

    override fun buildTimestampsCdnUrl(rewayahId: String, surah: Int): String =
        engine.buildTimestampsCdnUrl(
            rewayahId = rewayahId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        )

    override fun parseCdnTimestampsJson(surah: Int, json: String): List<FfiAyahTiming> =
        engine.parseCdnTimestampsJson(surah.coerceIn(1, TOTAL_SURAHS).toUShort(), json)

    override fun timestampsCacheSurahJson(
        rewayatId: String,
        surah: Int,
        json: String,
        source: String,
    ): Int = engine.timestampsCacheSurahJson(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        json = json,
        source = source,
    ).toInt()

    override fun timestampsForSurah(reciterId: String, surah: Int): List<FfiAyahTiming> =
        optionalDbCall {
            engine.timestampsForSurah(reciterId, surah.coerceIn(1, TOTAL_SURAHS).toUShort())
        }.orEmpty()

    override fun timestampsRawForSurah(rewayatId: String, surah: Int): List<FfiRawAyahTiming> =
        optionalDbCall {
            engine.timestampsRawForSurah(rewayatId, surah.coerceIn(1, TOTAL_SURAHS).toUShort())
        }.orEmpty()

    override fun timestampsIsSurahCachedLocally(rewayatId: String, surah: Int): Boolean =
        engine.timestampsIsSurahCachedLocally(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        )

    override fun timestampsIsSurahFreshLocally(rewayatId: String, surah: Int): Boolean =
        engine.timestampsIsSurahFreshLocally(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        )

    override fun timestampsLocalSurahStatus(
        rewayatId: String,
        surah: Int,
    ): FfiLocalTimestampsStatus = engine.timestampsLocalSurahStatus(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
    )

    override fun positionForVerse(reciterId: String, verseKey: VerseKey): FfiAyahTiming? =
        optionalDbCall { engine.positionForVerse(reciterId, verseKey.toFfi()) }

    override fun timingResolveSurahNumbering(
        rewayatId: String,
        surah: Int,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping = engine.timingResolveSurahNumbering(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        timingsJson = timingsJson,
        reciterRewayahName = reciterRewayahName,
        mushafRewayah = mushafRewayah.toFfi(),
    )

    override fun timingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping? = optionalDbCall {
        engine.timingResolveLocalSurahNumbering(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah.toFfi(),
        )
    }

    override fun timingTrackPositionCached(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiTrackedPositionResult = engine.timingTrackPositionCached(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
        reciterRewayahName = reciterRewayahName,
        mushafRewayah = mushafRewayah.toFfi(),
    )

    override fun timingLookupAyahAtPosition(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiMappedAyahTiming? = optionalDbCall {
        engine.timingLookupAyahAtPosition(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            positionMs = positionMs.coerceAtLeast(0L).toULong(),
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah.toFfi(),
        )
    }

    override fun timingLookupWordAtPosition(
        segments: List<FfiWordTimingSegment>,
        positionMs: Long,
    ): FfiWordTimingSegment? = engine.timingLookupWordAtPosition(
        segments = segments,
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
    )

    override fun timingIsInBasmalaIntro(
        surah: Int,
        timings: List<FfiRawAyahTiming>,
        positionMs: Long,
    ): Boolean = engine.timingIsInBasmalaIntro(
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        timings = timings,
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
    )

    override fun timingStartEntryForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiRawAyahTiming? = optionalDbCall {
        engine.timingStartEntryForHafsAyah(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            hafsAyah = hafsAyah.coerceAtLeast(1).toUShort(),
            reciterRewayahName = reciterRewayahName,
        )
    }

    override fun timingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiEntryAyahRange? = optionalDbCall {
        engine.timingEntryRangeForHafsAyah(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            hafsAyah = hafsAyah.coerceAtLeast(1).toUShort(),
            reciterRewayahName = reciterRewayahName,
        )
    }

    override fun timingDiscriminatingSampleSurahs(rewayah: RewayahId): List<Int> =
        engine.timingDiscriminatingSampleSurahs(rewayah.toFfi()).map { it.toInt() }

    override fun timingDiscriminatingSampleSurahsForRewayat(
        rewayatId: String,
        rewayah: RewayahId,
    ): List<Int> = engine.timingDiscriminatingSampleSurahsForRewayat(
        rewayatId = rewayatId,
        rewayah = rewayah.toFfi(),
    ).map { it.toInt() }

    override fun timingMissingSampleSurahs(
        rewayatId: String,
        reciterRewayahName: String?,
    ): List<Int> = engine.timingMissingSampleSurahs(
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
    ).map { it.toInt() }

    override fun timingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?,
    ): FfiTimingSetClass? = engine.timingKnownSetClass(
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
    )

    override fun timingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Boolean,
    ): FfiTimingSetClass = engine.timingCompleteSetVote(
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        timedOut = timedOut,
    )

    override fun timingRememberRewayah(rewayatId: String, rewayahName: String): String? =
        runCatching { engine.timingRememberRewayah(rewayatId, rewayahName) }.getOrNull()

    override fun timingGetRememberedRewayah(rewayatId: String): String? =
        engine.timingGetRememberedRewayah(rewayatId)

    override fun timingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: Int,
        timings: List<FfiAyahTiming>,
    ): FfiSurahTimingMapping = engine.timingMapHafsToRewayah(
        rewayah = rewayah.toFfi(),
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        timings = timings,
    )
}
