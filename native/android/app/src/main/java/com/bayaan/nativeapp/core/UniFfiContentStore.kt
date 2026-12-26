package com.bayaan.nativeapp.core

import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAdhkarAudioRef
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiVerseTafseer
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.nativeapp.core.model.AdhkarCategory
import com.bayaan.nativeapp.core.model.DhikrItem
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTafseer
import com.bayaan.nativeapp.core.model.VerseTranslation
import java.io.File

/** [NativeContentStore] over the Rust engine. */
internal class UniFfiContentStore(
    private val engine: BayaanEngine,
) : NativeContentStore {

    // ── Content Engine: Translations, Tafaseer, Adhkar & 224+ Reciters ────────

    override fun getAvailableTranslations(): List<TranslationEdition> =
        runCatching {
            engine.listTranslationCatalog(null)
                .filter { it.installState != FfiEditionInstallState.AVAILABLE }
                .map { it.toAppModel() }
        }.getOrDefault(emptyList())

    override fun getAvailableTafaseer(): List<TafseerEdition> =
        runCatching {
            engine.listTafseerCatalog(null)
                .filter { it.installState != FfiEditionInstallState.AVAILABLE }
                .map { it.toAppModel() }
        }.getOrDefault(emptyList())

    override fun listInstalledEditionIds(): Set<String> {
        val out = linkedSetOf<String>()
        runCatching { engine.listTranslationCatalog(null) }.getOrNull().orEmpty()
            .filter { it.installState == FfiEditionInstallState.BUNDLED || it.installState == FfiEditionInstallState.INSTALLED }
            .mapTo(out) { it.identifier }
        runCatching { engine.listTafseerCatalog(null) }.getOrNull().orEmpty()
            .filter { it.installState == FfiEditionInstallState.BUNDLED || it.installState == FfiEditionInstallState.INSTALLED }
            .mapTo(out) { it.identifier }
        return out
    }

    override fun isTafseerEditionId(identifier: String): Boolean {
        val tafaseer = runCatching { engine.listTafseerCatalog(null) }.getOrNull()
        if (!tafaseer.isNullOrEmpty()) {
            return tafaseer.any { it.identifier == identifier }
        }
        return identifier.isNotEmpty() && identifier.all { it.isDigit() }
    }

    override fun deleteDownloadedEdition(identifier: String): Boolean {
        val deletedTranslation = runCatching { engine.deleteDownloadedTranslation(identifier) }
            .onFailure { err -> Log.w(TAG, "deleteDownloadedTranslation failed for '$identifier'", err) }
            .getOrDefault(false)
        val deletedTafseer = runCatching { engine.deleteDownloadedTafseer(identifier) }
            .onFailure { err -> Log.w(TAG, "deleteDownloadedTafseer failed for '$identifier'", err) }
            .getOrDefault(false)
        return deletedTranslation || deletedTafseer
    }

    override fun getVerseTranslation(verseKey: VerseKey, editionId: String): VerseTranslation? =
        optionalDbCall {
            engine.getVerseTranslations(
                surah = verseKey.surah.toUShort(),
                ayah = verseKey.ayah.toUShort(),
                editionIds = listOf(editionId),
            ).firstOrNull()?.toAppModel()
        }

    override fun getVerseTafseer(verseKey: VerseKey, editionId: String): VerseTafseer? =
        optionalDbCall {
            engine.getVerseTafaseer(
                surah = verseKey.surah.toUShort(),
                ayah = verseKey.ayah.toUShort(),
                editionIds = listOf(editionId),
            ).firstOrNull()?.toAppModel(verseKey)
        }

    override fun getVerseTranslationsRaw(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTranslation> = optionalDbCall {
        engine.getVerseTranslations(
            surah = verseKey.surah.toUShort(),
            ayah = verseKey.ayah.toUShort(),
            editionIds = editionIds,
        )
    }.orEmpty()

    override fun getVerseTafaseerRaw(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTafseer> = optionalDbCall {
        engine.getVerseTafaseer(
            surah = verseKey.surah.toUShort(),
            ayah = verseKey.ayah.toUShort(),
            editionIds = editionIds,
        )
    }.orEmpty()

    override fun getAdhkarCategories(): List<AdhkarCategory> =
        optionalDbCall {
            engine.listAdhkarSuperCategories().map { it.toAppModel() }
        }.orEmpty()

    override fun getDhikrItems(categoryId: String): List<DhikrItem> =
        optionalDbCall {
            val bundle = engine.getAdhkarForSuperCategory(categoryId)
            bundle.categoryGroups.flatMap { group -> group.adhkar.map { it.toAppModel() } }
        }.orEmpty()

    override fun getReciters(): List<Reciter> =
        optionalDbCall {
            engine.searchReciters(
                query = null,
                rewayahFilter = null,
                styleFilter = null,
                favoritesOnly = false,
            ).map { it.toAppModel() }
        }.orEmpty()

    override fun getReciter(reciterId: String): Reciter? =
        optionalDbCall {
            engine.getReciter(reciterId)?.toAppModel()
        }

    override fun buildSurahAudioUrl(reciterId: String, rewayahId: String?, surahId: Int): String? =
        runCatching {
            engine.buildSurahAudioUrl(
                reciterId = reciterId,
                rewayahId = rewayahId,
                surah = surahId.coerceIn(1, TOTAL_SURAHS).toUShort(),
            )
        }.getOrNull()

    override fun resolveLocalSurahPath(
        reciterId: String,
        rewayatId: String?,
        surahId: Int,
        documentsDir: File,
    ): String? =
        findDownloadedSurahFile(engine, documentsDir, reciterId, rewayatId, surahId)?.absolutePath

    override fun resolveAdhkarAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef? =
        optionalDbCall { engine.resolveAdhkarAudio(superId, dhikrId) }

    private companion object {
        const val TAG = "UniFfiBayaanEngine"
    }
}
