package com.bayaan.nativeapp.ui.collection

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCanonicalRewayahEntry
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiRewayahMeta
import com.bayaan.core.ffi.FfiTranslationParam
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.RecitationStyle as FfiRecitationStyle
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.ui.uploads.UserUpload

/** What the Uploads screen stores as the reciter of a playlist row when the upload has none. */
private const val NO_RECITER_PLACEHOLDER = "upload"

/** Names of surahs, reciters, rewayat and uploads in the language of the app, as Rust gives them. */
internal class CollectionNames {
    @Volatile
    var arabicLocale: Boolean = false

    @Volatile
    var cachedSurahsById: Map<Int, FfiSurahMeta> = emptyMap()

    @Volatile
    var cachedRewayahMeta: Map<FfiRewayahId, FfiRewayahMeta> = emptyMap()

    @Volatile
    private var cachedCanonicalRewayat: List<FfiCanonicalRewayahEntry> = emptyList()

    fun resolveIsArabic(engine: BayaanEngine): Boolean =
        arabicLocale || runCatching { engine.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)

    fun loadCanonicalRewayat(engine: BayaanEngine): List<FfiCanonicalRewayahEntry> {
        val existing = cachedCanonicalRewayat
        if (existing.isNotEmpty()) return existing
        val loaded = runCatching { engine.canonicalRewayatRegistry() }.getOrDefault(emptyList())
        if (loaded.isNotEmpty()) cachedCanonicalRewayat = loaded
        return loaded
    }

    fun surahDisplayName(meta: FfiSurahMeta?, surahId: Int, isArabic: Boolean): String {
        if (meta == null) return surahId.toString()
        return if (isArabic) meta.nameArabic.ifBlank { meta.name } else meta.name
    }

    /** Surah 0 is an upload saved without one: it has no surah to be named after. */
    fun rowSurahName(
        engine: BayaanEngine,
        surahsMap: Map<Int, FfiSurahMeta>,
        surahId: Int,
        isArabic: Boolean,
    ): String = if (surahId in 1..114) {
        surahDisplayName(surahsMap[surahId], surahId, isArabic)
    } else {
        translated(engine, "content:uploads.categories.other", "Recitation")
    }

    fun rewayahShortLabel(
        metaMap: Map<FfiRewayahId, FfiRewayahMeta>,
        rewayahId: FfiRewayahId,
        isArabic: Boolean,
    ): String {
        val meta = metaMap[rewayahId]
        return when {
            meta != null && isArabic -> meta.shortNameArabic
            meta != null -> meta.shortNameEn
            else -> rewayahId.toAppRewayah().shortLabel
        }
    }

    fun resolveLocalizedRewayahName(
        engine: BayaanEngine,
        rewayatId: String?,
        fallbackDisplayName: String?,
        canonicalRewayat: List<FfiCanonicalRewayahEntry>,
        isArabic: Boolean,
    ): String? {
        val cleanFallback = fallbackDisplayName?.trim()?.takeIf { it.isNotEmpty() }
        if (!isArabic) return cleanFallback
        val normalizedId = rewayatId?.trim()?.takeIf { it.isNotEmpty() }
        val normalizedFallback = cleanFallback?.lowercase()
        val matched = canonicalRewayat.firstOrNull { entry ->
            (normalizedId != null && (entry.rewayatId == normalizedId || entry.slug.equals(normalizedId, ignoreCase = true))) ||
                (normalizedFallback != null && (
                    entry.displayName.equals(cleanFallback, ignoreCase = true) ||
                        entry.canonicalApiName.equals(cleanFallback, ignoreCase = true) ||
                        entry.slug.equals(normalizedFallback, ignoreCase = true) ||
                        entry.aliases.any { it.equals(cleanFallback, ignoreCase = true) }
                    ))
        }
        if (matched != null) {
            matched.mushafRewayah?.let { rid ->
                val shortAr = cachedRewayahMeta[rid]?.shortNameArabic?.takeIf { it.isNotBlank() }
                if (shortAr != null && (cleanFallback == null || cleanFallback.length <= 16)) {
                    return shortAr
                }
            }
            if (matched.displayNameAr.isNotBlank()) return matched.displayNameAr
        }
        if (normalizedId != null) {
            val key = "content:rewayat.entries.$normalizedId.displayName"
            val translated = runCatching { engine.translate(key) }.getOrNull()?.takeIf { it != key && it.isNotBlank() }
            if (translated != null) return translated
        }
        if (normalizedFallback != null) {
            val shortKey = "content:rewayah.short.$normalizedFallback"
            val translatedShort = runCatching { engine.translate(shortKey) }
                .getOrNull()
                ?.takeIf { it != shortKey && it.isNotBlank() }
            if (translatedShort != null) return translatedShort
        }
        return cleanFallback
    }

    fun defaultRewayatIdForSurah(reciter: FfiCatalogReciter?, surahId: Int): String? {
        if (reciter == null) return null
        val target = surahId.toUShort()
        return reciter.rewayat.firstOrNull { target in it.surahList }?.id
            ?: reciter.rewayat.firstOrNull()?.id
    }

    fun styleKeyFor(stream: FfiCatalogRewayahStream?): String? = when (stream?.style) {
        FfiRecitationStyle.MURATTAL -> "common:styles.murattal"
        FfiRecitationStyle.MUJAWWAD -> "common:styles.mojawwad"
        FfiRecitationStyle.MUALLIM -> "common:styles.molim"
        else -> null
    }

    /** A reciter who left the catalogue keeps the downloads, so they can still be played and removed. Never the id. */
    fun resolveReciterName(
        engine: BayaanEngine,
        reciterId: String,
        reciter: FfiCatalogReciter?,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
    ): String {
        if (reciterId.isNotBlank()) {
            val rustName = runCatching { engine.reciterDisplayName(reciterId, isArabic) }.getOrNull()
            if (!rustName.isNullOrBlank()) return rustName
        }
        if (reciter != null) {
            return if (isArabic) reciter.nameArabic?.takeIf { it.isNotBlank() } ?: reciter.name else reciter.name
        }
        return customReciters[reciterId]?.name
            ?: if (reciterId.isBlank()) "" else translated(engine, "common:terms.reciter", "Reciter")
    }

    /** The reciter a saved row names. Uploads saved without one hold nothing, or the text "upload". */
    fun storedReciterName(
        engine: BayaanEngine,
        reciterId: String?,
        reciter: FfiCatalogReciter?,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
    ): String {
        val id = reciterId.orEmpty().takeUnless { it == NO_RECITER_PLACEHOLDER }.orEmpty()
        return resolveReciterName(engine, id, reciter, customReciters, isArabic)
            .ifBlank { unknownReciterName(engine) }
    }

    private fun unknownReciterName(engine: BayaanEngine): String =
        translated(engine, "content:uploads.unknownReciter", "Unknown")

    /** Who an upload is by, as its tags name them now: the Uploads screen's rule. */
    class UploadReciter(val reciterId: String?, val name: String, val imageUrl: String?, val lookupName: String?)

    fun uploadReciter(
        engine: BayaanEngine,
        upload: FfiUserUpload,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
    ): UploadReciter {
        val custom = upload.customReciterId?.let { customReciters[it] }
        val catalog = upload.reciterId?.takeIf { custom == null && it.isNotBlank() }
            ?.let { runCatching { engine.getReciter(it) }.getOrNull() }
        return UploadReciter(
            reciterId = UserUpload.fromFfi(upload).effectiveReciterKey,
            name = custom?.name
                ?: catalog?.let { resolveReciterName(engine, it.id, it, customReciters, isArabic) }
                // As in the player (`createUserUploadTrack`).
                ?: translated(engine, "home:home.myRecitations", "My Recitations"),
            imageUrl = custom?.imageUri ?: catalog?.imageUrl,
            lookupName = catalog?.name,
        )
    }

    fun isSurahUpload(upload: FfiUserUpload?): Boolean =
        upload?.uploadType == FfiUserUploadType.SURAH && upload.surahNumber != null

    /** The name the Uploads screen shows: an upload filed as a surah has the surah's name. */
    fun uploadDisplayTitle(
        upload: FfiUserUpload?,
        surahsMap: Map<Int, FfiSurahMeta>,
        isArabic: Boolean,
    ): String? = upload?.let {
        UserUpload.fromFfi(it).displayTitle(
            it.surahNumber?.toInt()?.let { n -> surahDisplayName(surahsMap[n], n, isArabic) },
        )
    }

    fun formatSize(engine: BayaanEngine, bytes: ULong, lang: FfiLanguageCode): String {
        if (bytes == 0uL) return ""
        val formatted = runCatching { engine.formatStorageBytes(bytes, lang) }.getOrNull() ?: return ""
        val interpolated = runCatching {
            engine.translateWith(
                formatted.unitI18nKey,
                listOf(FfiTranslationParam(key = "value", value = formatted.value)),
            )
        }.getOrNull()?.takeIf { it != formatted.unitI18nKey && !it.contains("{{") }
        return interpolated ?: "${formatted.value} ${formatted.unit.name}"
    }

    private fun translated(engine: BayaanEngine, key: String, fallback: String): String =
        runCatching { engine.translate(key) }.getOrNull()?.takeIf { it != key && it.isNotBlank() } ?: fallback
}
