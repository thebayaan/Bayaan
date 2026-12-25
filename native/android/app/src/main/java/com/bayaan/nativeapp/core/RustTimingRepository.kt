package com.bayaan.nativeapp.core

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
import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** [TimingRepository] over [BayaanNativeEngine]. */
internal class RustTimingRepository(
    private val nativeEngine: BayaanNativeEngine,
    private val ioDispatcher: CoroutineDispatcher,
) : TimingRepository {

    // ── TimingNumberingService & Offline Cross-Surah `timestamps_v5.db` ───────

    override suspend fun configureTimestampsCacheDb(dbPath: String) = withContext(ioDispatcher) {
        nativeEngine.configureTimestampsCacheDb(dbPath)
    }

    override fun buildTimestampsCdnUrl(rewayahId: String, surah: Int): String =
        nativeEngine.buildTimestampsCdnUrl(rewayahId, surah)

    override suspend fun parseCdnTimestampsJson(surah: Int, json: String): List<FfiAyahTiming> =
        withContext(ioDispatcher) { nativeEngine.parseCdnTimestampsJson(surah, json) }

    override suspend fun timestampsCacheSurahJson(
        rewayatId: String,
        surah: Int,
        json: String,
        source: String,
    ): Int = withContext(ioDispatcher) {
        nativeEngine.timestampsCacheSurahJson(rewayatId, surah, json, source)
    }

    override suspend fun timestampsForSurah(reciterId: String, surah: Int): List<FfiAyahTiming> =
        withContext(ioDispatcher) { nativeEngine.timestampsForSurah(reciterId, surah) }

    override suspend fun timestampsRawForSurah(
        rewayatId: String,
        surah: Int,
    ): List<FfiRawAyahTiming> = withContext(ioDispatcher) {
        nativeEngine.timestampsRawForSurah(rewayatId, surah)
    }

    override fun timestampsIsSurahCachedLocally(rewayatId: String, surah: Int): Boolean =
        nativeEngine.timestampsIsSurahCachedLocally(rewayatId, surah)

    override fun timestampsIsSurahFreshLocally(rewayatId: String, surah: Int): Boolean =
        nativeEngine.timestampsIsSurahFreshLocally(rewayatId, surah)

    override fun timestampsLocalSurahStatus(
        rewayatId: String,
        surah: Int,
    ): FfiLocalTimestampsStatus = nativeEngine.timestampsLocalSurahStatus(rewayatId, surah)

    override suspend fun positionForVerse(reciterId: String, verseKey: VerseKey): FfiAyahTiming? =
        withContext(ioDispatcher) { nativeEngine.positionForVerse(reciterId, verseKey) }

    override suspend fun timingResolveSurahNumbering(
        rewayatId: String,
        surah: Int,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping = withContext(ioDispatcher) {
        nativeEngine.timingResolveSurahNumbering(
            rewayatId,
            surah,
            timingsJson,
            reciterRewayahName,
            mushafRewayah,
        )
    }

    override suspend fun timingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping? = withContext(ioDispatcher) {
        nativeEngine.timingResolveLocalSurahNumbering(
            rewayatId,
            surah,
            reciterRewayahName,
            mushafRewayah,
        )
    }

    override fun timingTrackPositionCached(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiTrackedPositionResult = nativeEngine.timingTrackPositionCached(
        rewayatId,
        surah,
        positionMs,
        reciterRewayahName,
        mushafRewayah,
    )

    override fun timingLookupAyahAtPosition(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiMappedAyahTiming? = nativeEngine.timingLookupAyahAtPosition(
        rewayatId,
        surah,
        positionMs,
        reciterRewayahName,
        mushafRewayah,
    )

    override fun timingLookupWordAtPosition(
        segments: List<FfiWordTimingSegment>,
        positionMs: Long,
    ): FfiWordTimingSegment? = nativeEngine.timingLookupWordAtPosition(segments, positionMs)

    override fun timingIsInBasmalaIntro(
        surah: Int,
        timings: List<FfiRawAyahTiming>,
        positionMs: Long,
    ): Boolean = nativeEngine.timingIsInBasmalaIntro(surah, timings, positionMs)

    override suspend fun timingStartEntryForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiRawAyahTiming? = withContext(ioDispatcher) {
        nativeEngine.timingStartEntryForHafsAyah(rewayatId, surah, hafsAyah, reciterRewayahName)
    }

    override suspend fun timingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiEntryAyahRange? = withContext(ioDispatcher) {
        nativeEngine.timingEntryRangeForHafsAyah(rewayatId, surah, hafsAyah, reciterRewayahName)
    }

    override fun timingDiscriminatingSampleSurahs(rewayah: RewayahId): List<Int> =
        nativeEngine.timingDiscriminatingSampleSurahs(rewayah)

    override fun timingDiscriminatingSampleSurahsForRewayat(
        rewayatId: String,
        rewayah: RewayahId,
    ): List<Int> = nativeEngine.timingDiscriminatingSampleSurahsForRewayat(rewayatId, rewayah)

    override fun timingMissingSampleSurahs(
        rewayatId: String,
        reciterRewayahName: String?,
    ): List<Int> = nativeEngine.timingMissingSampleSurahs(rewayatId, reciterRewayahName)

    override fun timingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?,
    ): FfiTimingSetClass? = nativeEngine.timingKnownSetClass(rewayatId, reciterRewayahName)

    override suspend fun timingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Boolean,
    ): FfiTimingSetClass = withContext(ioDispatcher) {
        nativeEngine.timingCompleteSetVote(rewayatId, reciterRewayahName, timedOut)
    }

    override suspend fun timingRememberRewayah(rewayatId: String, rewayahName: String): String? =
        withContext(ioDispatcher) { nativeEngine.timingRememberRewayah(rewayatId, rewayahName) }

    override fun timingGetRememberedRewayah(rewayatId: String): String? =
        nativeEngine.timingGetRememberedRewayah(rewayatId)

    override suspend fun timingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: Int,
        timings: List<FfiAyahTiming>,
    ): FfiSurahTimingMapping = withContext(ioDispatcher) {
        nativeEngine.timingMapHafsToRewayah(rewayah, surah, timings)
    }
}
