package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiAdhkarAudioRef
import com.bayaan.core.ffi.FfiVerseTafseer
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.nativeapp.core.model.AdhkarCategory
import com.bayaan.nativeapp.core.model.DhikrItem
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTafseer
import com.bayaan.nativeapp.core.model.VerseTranslation
import java.io.File
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** [ContentRepository] over [BayaanNativeEngine]. */
internal class RustContentRepository(
    private val nativeEngine: BayaanNativeEngine,
    private val documentsDir: File?,
    private val ioDispatcher: CoroutineDispatcher,
) : ContentRepository {

    override suspend fun getAvailableTranslations(): List<TranslationEdition> =
        withContext(ioDispatcher) {
            nativeEngine.getAvailableTranslations()
        }

    override suspend fun getAvailableTafaseer(): List<TafseerEdition> =
        withContext(ioDispatcher) {
            nativeEngine.getAvailableTafaseer()
        }

    override suspend fun getVerseTranslation(
        verseKey: VerseKey,
        editionId: String,
    ): VerseTranslation = withContext(ioDispatcher) {
        nativeEngine.getVerseTranslation(verseKey, editionId) ?: VerseTranslation(
            verseKey = verseKey,
            editionId = editionId,
            editionName = editionId,
            text = "",
            direction = TextDirection.LTR,
        )
    }

    override suspend fun getVerseTafseer(verseKey: VerseKey, editionId: String): VerseTafseer =
        withContext(ioDispatcher) {
            nativeEngine.getVerseTafseer(verseKey, editionId) ?: VerseTafseer(
                verseKey = verseKey,
                editionId = editionId,
                editionName = editionId,
                authorName = "",
                text = "",
                direction = TextDirection.LTR,
            )
        }

    override suspend fun verseTranslations(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTranslation> = withContext(ioDispatcher) {
        nativeEngine.getVerseTranslationsRaw(verseKey, editionIds)
    }

    override suspend fun verseTafseers(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTafseer> = withContext(ioDispatcher) {
        nativeEngine.getVerseTafaseerRaw(verseKey, editionIds)
    }

    // ── Hisnul Muslim Adhkar ──────────────────────────────────────────────────

    override suspend fun getAdhkarCategories(): List<AdhkarCategory> = withContext(ioDispatcher) {
        nativeEngine.getAdhkarCategories()
    }

    override suspend fun getDhikrItems(categoryId: String): List<DhikrItem> =
        withContext(ioDispatcher) {
            nativeEngine.getDhikrItems(categoryId)
        }

    // ── Reciters, Downloads, Timestamps & Audio Coordinator ───────────────────

    override suspend fun getReciters(): List<Reciter> = withContext(ioDispatcher) {
        nativeEngine.getReciters()
    }

    override suspend fun getReciter(reciterId: String): Reciter? = withContext(ioDispatcher) {
        nativeEngine.getReciter(reciterId)
    }

    override suspend fun resolveLocalSurahPath(
        reciterId: String,
        rewayatId: String?,
        surahId: Int,
    ): String? = withContext(ioDispatcher) {
        documentsDir?.let { docs ->
            nativeEngine.resolveLocalSurahPath(
                reciterId = reciterId,
                rewayatId = rewayatId,
                surahId = surahId,
                documentsDir = docs,
            )
        }
    }

    override suspend fun resolveAdhkarAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef? =
        withContext(ioDispatcher) { nativeEngine.resolveAdhkarAudio(superId, dhikrId) }
}
