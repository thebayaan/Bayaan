package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiAssetLoadReport
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiLanguageConfig
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchJumpTarget
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Low-level synchronous adapter boundary matching the generated Rust UniFFI
 * `com.bayaan.core.ffi.BayaanEngine` (`crates/bayaan-ffi`) surface 1:1.
 *
 * Implemented for Android runtime and host-JNI unit tests by [UniFfiBayaanNativeEngine]
 * (`UniFfiBayaanNativeEngine.openFast` / `UniFfiBayaanNativeEngine.inMemory`).
 */
interface BayaanNativeEngine :
    NativeUserDataStore,
    NativeMushafStore,
    NativeStudyStore,
    NativeContentStore,
    NativeAudioStore,
    NativeTimingStore,
    NativeListeningStore {
    val engineEvents: SharedFlow<FfiEngineEvent>
    val isHydrated: StateFlow<Boolean>

    fun hydrateBackground(cancel: FfiCancellationToken? = null): FfiAssetLoadReport
    fun assetStatus(): FfiAssetLoadReport
    fun reloadAssetsDir(cancel: FfiCancellationToken? = null): FfiAssetLoadReport?
    fun reloadEngine(): Boolean

    fun getAppSettings(): FfiAppSettingsSnapshot
    fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot
    fun getReadingThemes(): List<ReadingThemeDef>
    fun whatsNewShouldShow(currentVersion: String): Boolean
    fun whatsNewMarkSeen(version: String)
    fun coreVersion(): String
    fun storageProtectedCacheExclusions(): List<String>

    fun getSurahs(): List<SurahMeta>
    fun getSurah(surahId: Int): SurahMeta?
    fun getPageForVerse(verseKey: VerseKey, script: MushafScript): Int
    fun getPageForJuz(juzNumber: Int, script: MushafScript): Int
    fun getSupportedRewayat(): List<RewayahId>
    fun isValidMushafPage(script: MushafScript, pageNumber: Int): Boolean
    fun parseSearchJump(rawQuery: String, script: MushafScript, rewayah: RewayahId): SearchJumpTarget?
    fun searchSurahs(query: String): List<SurahMeta>
    fun rankReciterIds(query: String): List<String>

    fun getSupportedLanguages(): List<LanguageCode>
    fun languageConfigs(): List<FfiLanguageConfig>
    fun currentLanguage(): LanguageCode
    fun setLanguage(language: LanguageCode)
    fun formatNumber(value: Long): String
    fun translate(key: String): String
    fun translateWith(key: String, params: Map<String, String>): String
    fun translatePlural(key: String, count: Long, params: Map<String, String>): String
    fun localizedString(namespace: String, key: String, fallback: String): String
}
