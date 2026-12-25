package com.bayaan.nativeapp.ui.search

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiBentoColumn
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiQuranLemma
import com.bayaan.core.ffi.FfiQuranRoot
import com.bayaan.core.ffi.FfiQuranSearchOutcome
import com.bayaan.core.ffi.FfiQuranTextMatchKind
import com.bayaan.core.ffi.FfiRecentSearchItem
import com.bayaan.core.ffi.FfiRecentSearchItemKind
import com.bayaan.core.ffi.FfiRootSearchHits
import com.bayaan.core.ffi.FfiSystemPlaylistLocalizedMeta
import com.bayaan.core.models.RevelationPlace as FfiRevelationPlace
import com.bayaan.core.models.SearchHit as FfiSearchHit
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SearchMatchSpan
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.VerseKey

internal fun FfiSurahMeta.toSearchSurahMeta(): SurahMeta = SurahMeta(
    id = id.toInt(),
    name = name,
    nameArabic = nameArabic,
    translatedNameEnglish = translatedNameEnglish,
    revelationPlace = when (revelationPlace) {
        FfiRevelationPlace.MAKKAH -> RevelationPlace.MAKKAH
        FfiRevelationPlace.MADINAH -> RevelationPlace.MADINAH
    },
    revelationOrder = revelationOrder.toInt(),
    bismillahPre = bismillahPre,
    versesCount = versesCount.toInt(),
    startPage = startPage.toInt(),
    endPage = endPage.toInt(),
)

internal fun FfiCatalogReciter.toSearchReciterItem(engine: BayaanEngine): SearchReciterItem {
    val displayAr = runCatching { engine.reciterDisplayName(id, arabic = true) }.getOrNull()
        ?.takeIf { it.isNotBlank() }
        ?: nameArabic?.takeIf { it.isNotBlank() }
        ?: name
    val displayEn = runCatching { engine.reciterDisplayName(id, arabic = false) }.getOrNull()
        ?.takeIf { it.isNotBlank() }
        ?: name
    val firstStream = rewayat.firstOrNull()
    val canonical = firstStream?.let { s ->
        runCatching { engine.resolveRewayatInput(s.rawName) }.getOrNull()
            ?: runCatching { engine.resolveRewayatInput(s.slug) }.getOrNull()
    }
    val tax = if (canonical == null && firstStream != null) {
        runCatching { engine.resolveRewayahSlug(firstStream.slug) }.getOrNull()
            ?: runCatching { engine.resolveRewayahSlug(firstStream.rawName) }.getOrNull()
    } else {
        null
    }
    val primaryEn = canonical?.displayName?.takeIf { it.isNotBlank() }
        ?: tax?.shortNameEn?.takeIf { it.isNotBlank() }
        ?: firstStream?.displayName?.takeIf { it.isNotBlank() }
    val primaryAr = canonical?.displayNameAr?.takeIf { it.isNotBlank() }
        ?: tax?.shortNameArabic?.takeIf { it.isNotBlank() }
        ?: primaryEn
    return SearchReciterItem(
        id = id,
        name = name,
        nameArabic = nameArabic,
        displayNameEn = displayEn,
        displayNameAr = displayAr,
        imageUrl = imageUrl?.takeIf { it.isNotBlank() },
        rewayatCount = rewayat.size,
        primaryRewayahName = primaryEn,
        hasFollowAlong = rewayat.any { it.hasTimestamps },
        primaryRewayahNameAr = primaryAr,
    )
}

internal fun FfiSystemPlaylistLocalizedMeta.toSearchTile(): SearchSystemPlaylistTile =
    SearchSystemPlaylistTile(
        id = id,
        titleEn = titleEn,
        subtitleEn = subtitleEn?.takeIf { it.isNotBlank() },
        descriptionEn = descriptionEn,
        titleAr = titleAr,
        subtitleAr = subtitleAr?.takeIf { it.isNotBlank() },
        descriptionAr = descriptionAr,
        backgroundColorHex = backgroundColor,
        surahIds = surahIds.map { it.toInt() },
        heightMultiplier = heightMultiplier.toInt().coerceAtLeast(1),
        column = when (column) {
            FfiBentoColumn.LEFT -> SearchBentoColumn.LEFT
            FfiBentoColumn.RIGHT -> SearchBentoColumn.RIGHT
        },
        order = order.toInt(),
        estimatedDurationSecs = estimatedDurationSecs.toInt(),
    )

internal fun FfiSearchHit.toSearchVerseHit(): SearchVerseHit = SearchVerseHit(
    verseKey = VerseKey(surah = verseKey.surah.toInt(), ayah = verseKey.ayah.toInt()),
    verseIndex = verseIndex.toInt(),
    score = score.toInt(),
    matches = matches.map { span ->
        SearchMatchSpan(
            position = span.position.toInt(),
            length = span.length.toInt(),
        )
    },
    rawSnippet = snippet,
)

internal fun FfiQuranRoot.toSearchRootInfo(): SearchRootInfo = SearchRootInfo(
    id = id.toInt(),
    root = root,
    words = words.toInt(),
    ayahs = ayahs.toInt(),
)

internal fun FfiQuranLemma.toSearchRootLemma(): SearchRootLemma = SearchRootLemma(
    id = id.toInt(),
    rootId = rootId.toInt(),
    lemma = lemma?.takeIf { it.isNotBlank() },
    words = words.toInt(),
    ayahs = ayahs.toInt(),
)

internal fun FfiRootSearchHits.toSearchRootResult(): SearchRootResult = SearchRootResult(
    root = root.toSearchRootInfo(),
    lemmas = lemmas.map { it.toSearchRootLemma() },
    hits = hits.map { it.toSearchVerseHit() },
)

internal fun FfiQuranSearchOutcome.toSearchOutcome(): SearchQuranOutcome = when (this) {
    FfiQuranSearchOutcome.None -> SearchQuranOutcome.None
    is FfiQuranSearchOutcome.Text -> SearchQuranOutcome.Text(
        kind = when (result.kind) {
            FfiQuranTextMatchKind.PHRASE -> SearchQuranMatchKind.PHRASE
            FfiQuranTextMatchKind.ALL_WORDS -> SearchQuranMatchKind.ALL_WORDS
        },
        hits = result.hits.map { it.toSearchVerseHit() },
        ayahCount = result.ayahCount.toInt(),
        occurrenceCount = result.occurrenceCount.toInt(),
        rootSuggestions = rootSuggestions.map { it.toSearchRootInfo() },
    )
    is FfiQuranSearchOutcome.Root -> SearchQuranOutcome.Root(
        letters = letters,
        candidates = candidates.map { it.toSearchRootInfo() },
        result = result?.toSearchRootResult(),
    )
}

internal fun FfiRecentSearchItem.toSearchRecentItem(): SearchRecentItem = SearchRecentItem(
    kind = when (kind) {
        FfiRecentSearchItemKind.SURAH -> SearchRecentKind.SURAH
        FfiRecentSearchItemKind.RECITER -> SearchRecentKind.RECITER
        FfiRecentSearchItemKind.VERSE -> SearchRecentKind.VERSE
    },
    targetId = targetId,
    positions = positions.map { it.toInt() },
    displayLabel = displayLabel?.takeIf { it.isNotBlank() },
    timestampMs = timestampMs,
)

internal fun SearchRecentKind.toFfiKind(): FfiRecentSearchItemKind = when (this) {
    SearchRecentKind.SURAH -> FfiRecentSearchItemKind.SURAH
    SearchRecentKind.RECITER -> FfiRecentSearchItemKind.RECITER
    SearchRecentKind.VERSE -> FfiRecentSearchItemKind.VERSE
}

internal fun SearchRecentItem.toFfiRecentSearchItem(): FfiRecentSearchItem = FfiRecentSearchItem(
    kind = kind.toFfiKind(),
    targetId = targetId,
    positions = positions.map { it.coerceAtLeast(0).toUInt() },
    displayLabel = displayLabel,
    payloadJson = null,
    timestampMs = timestampMs,
)
