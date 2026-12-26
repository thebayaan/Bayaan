package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiAdhkarAudioRef
import com.bayaan.core.ffi.FfiVerseTafseer
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.nativeapp.core.model.AdhkarCategory
import com.bayaan.nativeapp.core.model.DhikrItem
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTafseer
import com.bayaan.nativeapp.core.model.VerseTranslation

/** Translations, tafaseer, adhkar, reciters and downloaded recitations. */
interface ContentRepository {
    /** Bundled and downloaded translations only: an edition without text on the device cannot be shown. */
    suspend fun getAvailableTranslations(): List<TranslationEdition>

    /** Bundled and downloaded tafaseer only: an edition without text on the device cannot be shown. */
    suspend fun getAvailableTafaseer(): List<TafseerEdition>
    suspend fun getVerseTranslation(verseKey: VerseKey, editionId: String): VerseTranslation
    suspend fun getVerseTafseer(verseKey: VerseKey, editionId: String): VerseTafseer

    /** 1. Rich multi-edition translations (with footnotes map) for [verseKey]. */
    suspend fun verseTranslations(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTranslation>

    /** 2. Rich multi-edition tafaseer (with AST `sections` & ayah range) for [verseKey]. */
    suspend fun verseTafseers(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTafseer>

    // ── Hisnul Muslim Adhkar ──────────────────────────────────────────────────

    suspend fun getAdhkarCategories(): List<AdhkarCategory>
    suspend fun getDhikrItems(categoryId: String): List<DhikrItem>

    // ── Reciters, Downloads, Timestamps & Audio Coordinator (Media3) ──────────

    suspend fun getReciters(): List<Reciter>
    suspend fun getReciter(reciterId: String): Reciter?

    /** Path of the downloaded surah to play for this recitation, see [findDownloadedSurahFile]. */
    suspend fun resolveLocalSurahPath(
        reciterId: String,
        rewayatId: String?,
        surahId: Int,
    ): String? = null

    /** Resolves bundled vs CDN audio ref for a Hisnul Muslim dhikr (`425` bundled MP3s). */
    suspend fun resolveAdhkarAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef?
}
