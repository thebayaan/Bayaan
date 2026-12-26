package com.bayaan.nativeapp.ui.home

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiAdhkarSessionState
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiHomeFeedOptions
import com.bayaan.core.ffi.FfiHomeRichFeed
import com.bayaan.core.ffi.FfiHomeShelfVariant
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiSurahMeshPalette
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.i18n.BayaanStrings
import kotlinx.coroutines.flow.map

@Immutable
internal data class HomePlaybackSlice(
    val activeSource: AudioSourceKind? = null,
    val status: PlaybackStatus = PlaybackStatus.IDLE,
    val isActivelyPlaying: Boolean = false,
    val currentTrack: AudioTrack? = null,
    val adhkarSession: FfiAdhkarSessionState? = null,
)

internal fun PlayerUiState.toHomePlaybackSlice(): HomePlaybackSlice = HomePlaybackSlice(
    activeSource = activeSource,
    status = status,
    isActivelyPlaying = isActivelyPlaying,
    currentTrack = currentTrack,
    adhkarSession = adhkarSession,
)

internal fun isHistoryEntryCurrentlyLoaded(
    entry: FfiListeningHistoryEntry,
    playback: HomePlaybackSlice?,
): Boolean {
    if (playback == null || playback.activeSource != AudioSourceKind.MAIN) return false
    val current = playback.currentTrack ?: return false
    return historyEntryMatchesTrack(entry, current)
}

@Immutable
internal data class HomeActiveAdhkarCardState(
    val listId: String,
    val displayTitle: String,
    val dhikrId: String?,
    val currentIndex: Int,
    val totalItems: Int,
    val isPlaying: Boolean,
    val fromCoordinator: Boolean,
)

@Immutable
internal data class HomeHydratedState(
    val feed: FfiHomeRichFeed? = null,
    val recitersById: Map<String, FfiCatalogReciter> = emptyMap(),
    val surahsById: Map<Int, FfiSurahMeta> = emptyMap(),
    val favoriteReciterIds: Set<String> = emptySet(),
    val uploadsById: Map<String, FfiUserUpload> = emptyMap(),
    val adhkarIllustrations: Map<String, FfiAdhkarIllustrationSet> = emptyMap(),
    val adhkarCategoriesById: Map<String, FfiAdhkarSuperCategory> = emptyMap(),
    val uploadMeshPalettes: Map<String, FfiSurahMeshPalette> = emptyMap(),
)

internal fun hydrateHomeStateFromRust(
    engine: HomeFeedEngine,
    timeCtx: com.bayaan.core.ffi.FfiLocalTimeContext,
    options: FfiHomeFeedOptions,
    activeAdhkarCategoryId: String?,
): HomeHydratedState {
    val rustFeed = runCatching { engine.buildRichHomeFeed(timeCtx, options) }.getOrNull()
        ?: return HomeHydratedState()
    val feed = rustFeed.copy(
        shelves = rustFeed.shelves.map { shelf ->
            if (shelf.variant == FfiHomeShelfVariant.RECENT) {
                shelf.copy(listeningHistory = collapseRecents(shelf.listeningHistory))
            } else {
                shelf
            }
        },
    )

    val reciters = HashMap<String, FfiCatalogReciter>()
    val illustrations = HashMap<String, FfiAdhkarIllustrationSet>()
    val adhkarCategories = HashMap<String, FfiAdhkarSuperCategory>()
    val uploadPalettes = HashMap<String, FfiSurahMeshPalette>()

    for (shelf in feed.shelves) {
        // A favourite who left the catalogue has no recordings here and only a stand-in name,
        // which must not replace the one saved with a recent card.
        for (r in shelf.reciters) {
            if (r.rewayat.isNotEmpty()) reciters[r.id] = r
        }
        for (hist in shelf.listeningHistory) {
            // An upload tagged with a catalogue reciter shows that reciter's photo.
            if (!reciters.containsKey(hist.reciterId)) {
                runCatching { engine.getReciter(hist.reciterId) }.getOrNull()?.let { reciters[it.id] = it }
            }
            if (hist.isUserUpload) {
                val key = hist.userRecitationId ?: hist.id
                uploadPalettes[key] = engine.meshPaletteForKey(key)
            }
        }
        for (cat in shelf.adhkarCategories) {
            adhkarCategories[cat.id] = cat
            engine.adhkarIllustrationForSuperCategory(cat.id)?.let { illustrations[cat.id] = it }
        }
    }

    if (!activeAdhkarCategoryId.isNullOrBlank() && !illustrations.containsKey(activeAdhkarCategoryId)) {
        engine.adhkarIllustrationForSuperCategory(activeAdhkarCategoryId)
            ?.let { illustrations[activeAdhkarCategoryId] = it }
    }

    val surahs = runCatching { engine.surahs() }
        .getOrDefault(emptyList())
        .associateBy { it.id.toInt() }
    val favIds = runCatching { engine.listFavoriteReciters() }
        .getOrDefault(emptyList())
        .map { it.reciterId }
        .toSet()
    val uploads = runCatching { engine.listUserUploads() }
        .getOrDefault(emptyList())
        .associateBy { it.id }

    return HomeHydratedState(
        feed = feed,
        recitersById = reciters,
        surahsById = surahs,
        favoriteReciterIds = favIds,
        uploadsById = uploads,
        adhkarIllustrations = illustrations,
        adhkarCategoriesById = adhkarCategories,
        uploadMeshPalettes = uploadPalettes,
    )
}

internal fun PlayerBridge.currentHomePlaybackSlice(): HomePlaybackSlice =
    uiState.value.toHomePlaybackSlice()

internal fun localizedSurahTitle(
    surah: FfiSurahMeta?,
    surahId: Int?,
    strings: BayaanStrings,
): String = when {
    surah != null -> if (strings.isRtl && surah.nameArabic.isNotBlank()) surah.nameArabic else surah.name
    surahId != null -> strings.format(
        key = "common:labels.surahNumber",
        params = mapOf("number" to strings.formatNumber(surahId)),
        fallback = "Surah $surahId",
    )
    else -> ""
}
