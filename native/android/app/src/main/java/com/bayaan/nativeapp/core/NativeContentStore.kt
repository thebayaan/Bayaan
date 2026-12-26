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
import java.io.File

/** Translations, tafaseer, adhkar and reciters known to the Rust engine. */
interface NativeContentStore {
    /** Bundled and downloaded editions only; the full catalogue is read from the engine directly. */
    fun getAvailableTranslations(): List<TranslationEdition>
    /** Bundled and downloaded editions only; the full catalogue is read from the engine directly. */
    fun getAvailableTafaseer(): List<TafseerEdition>
    fun listInstalledEditionIds(): Set<String>
    fun isTafseerEditionId(identifier: String): Boolean
    fun deleteDownloadedEdition(identifier: String): Boolean
    fun getVerseTranslation(verseKey: VerseKey, editionId: String): VerseTranslation?
    fun getVerseTafseer(verseKey: VerseKey, editionId: String): VerseTafseer?
    fun getVerseTranslationsRaw(verseKey: VerseKey, editionIds: List<String>): List<FfiVerseTranslation>
    fun getVerseTafaseerRaw(verseKey: VerseKey, editionIds: List<String>): List<FfiVerseTafseer>

    fun getAdhkarCategories(): List<AdhkarCategory>
    fun getDhikrItems(categoryId: String): List<DhikrItem>

    fun getReciters(): List<Reciter>
    fun getReciter(reciterId: String): Reciter?
    fun buildSurahAudioUrl(reciterId: String, rewayahId: String?, surahId: Int): String?
    fun resolveLocalSurahPath(
        reciterId: String,
        rewayatId: String?,
        surahId: Int,
        documentsDir: File,
    ): String?
    fun resolveAdhkarAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef?
}
