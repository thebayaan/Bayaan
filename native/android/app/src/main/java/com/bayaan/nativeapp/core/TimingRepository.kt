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

/** Recitation timestamps and their verse numbering. */
interface TimingRepository {

    // ── TimingNumberingService & Offline Cross-Surah `timestamps_v5.db` ───────

    suspend fun configureTimestampsCacheDb(dbPath: String)
    fun buildTimestampsCdnUrl(rewayahId: String, surah: Int): String
    suspend fun parseCdnTimestampsJson(surah: Int, json: String): List<FfiAyahTiming>
    suspend fun timestampsCacheSurahJson(
        rewayatId: String,
        surah: Int,
        json: String,
        source: String = "r2",
    ): Int
    suspend fun timestampsForSurah(reciterId: String, surah: Int): List<FfiAyahTiming>
    suspend fun timestampsRawForSurah(rewayatId: String, surah: Int): List<FfiRawAyahTiming>
    fun timestampsIsSurahCachedLocally(rewayatId: String, surah: Int): Boolean
    fun timestampsIsSurahFreshLocally(rewayatId: String, surah: Int): Boolean
    fun timestampsLocalSurahStatus(rewayatId: String, surah: Int): FfiLocalTimestampsStatus
    suspend fun positionForVerse(reciterId: String, verseKey: VerseKey): FfiAyahTiming?
    suspend fun timingResolveSurahNumbering(
        rewayatId: String,
        surah: Int,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping
    suspend fun timingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping?
    fun timingTrackPositionCached(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiTrackedPositionResult
    fun timingLookupAyahAtPosition(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiMappedAyahTiming?
    fun timingLookupWordAtPosition(
        segments: List<FfiWordTimingSegment>,
        positionMs: Long,
    ): FfiWordTimingSegment?
    fun timingIsInBasmalaIntro(
        surah: Int,
        timings: List<FfiRawAyahTiming>,
        positionMs: Long,
    ): Boolean
    suspend fun timingStartEntryForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiRawAyahTiming?
    suspend fun timingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiEntryAyahRange?
    fun timingDiscriminatingSampleSurahs(rewayah: RewayahId): List<Int>
    fun timingDiscriminatingSampleSurahsForRewayat(rewayatId: String, rewayah: RewayahId): List<Int>
    fun timingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?): List<Int>
    fun timingKnownSetClass(rewayatId: String, reciterRewayahName: String?): FfiTimingSetClass?
    suspend fun timingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Boolean,
    ): FfiTimingSetClass
    suspend fun timingRememberRewayah(rewayatId: String, rewayahName: String): String?
    fun timingGetRememberedRewayah(rewayatId: String): String?
    suspend fun timingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: Int,
        timings: List<FfiAyahTiming>,
    ): FfiSurahTimingMapping
}
