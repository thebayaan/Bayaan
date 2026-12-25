package com.bayaan.nativeapp.ui.home

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiHomeRichShelf
import com.bayaan.core.ffi.FfiHomeShelfKind
import com.bayaan.core.ffi.FfiHomeShelfVariant
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiSurahMeshPalette
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.i18n.BayaanStrings
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

@Composable
internal fun HomeShelfRow(
    shelf: FfiHomeRichShelf,
    engine: HomeFeedEngine?,
    hydrated: HomeHydratedState,
    recentPlayerBridge: PlayerBridge?,
    recentPlaybackSlice: HomePlaybackSlice?,
    strings: BayaanStrings,
    isTablet: Boolean,
    isScreenActive: Boolean,
    horizontalPadding: androidx.compose.ui.unit.Dp,
    itemGap: androidx.compose.ui.unit.Dp,
    tabletLayout: com.bayaan.core.ffi.FfiIpadShelfLayout?,
    animate: Boolean,
    activeAdhkarCard: HomeActiveAdhkarCardState?,
    onClearRecents: () -> Unit,
    onSeeMoreAdhkar: () -> Unit,
    onOpenAdhkarSession: () -> Unit,
    onToggleAdhkarPlayPause: () -> Unit,
    onLongPressAdhkarSession: () -> Unit,
    onRecentPlayToggle: (FfiListeningHistoryEntry, FfiCatalogReciter?) -> Unit,
    onRecentOpenReciter: (FfiListeningHistoryEntry) -> Unit,
    onRecentLongPress: (FfiListeningHistoryEntry, FfiCatalogReciter?) -> Unit,
    onReciterPress: (FfiCatalogReciter) -> Unit,
    onReciterLongPress: (FfiCatalogReciter) -> Unit,
    onAdhkarCategoryPress: (FfiAdhkarSuperCategory) -> Unit,
    onPlaylistPress: (FfiUserPlaylist) -> Unit,
    onRewayahPress: (com.bayaan.core.ffi.FfiHomeRewayahCard) -> Unit,
) {
    val shelfTitle = resolveHomeI18nKey(shelf.titleI18nKey, strings, shelf.titleEn)
    val action = shelf.headerAction
    val actionLabel = action?.let { resolveHomeI18nKey(it.labelI18nKey, strings, it.labelEn) }
    val onActionClick: (() -> Unit)? = when {
        action == null -> null
        shelf.kind == FfiHomeShelfKind.CONTINUE_LISTENING -> onClearRecents
        shelf.kind == FfiHomeShelfKind.ADHKAR -> onSeeMoreAdhkar
        else -> null
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .testTag("home_shelf_${shelf.id}"),
    ) {
        HomeShelfHeader(
            title = shelfTitle,
            isTablet = isTablet,
            horizontalPadding = horizontalPadding,
            actionLabel = actionLabel,
            onActionClick = onActionClick,
        )

        val rowState = rememberLazyListState()
        if (shelf.variant == FfiHomeShelfVariant.RECENT) {
            KeepScrollOffsetOnReorder(
                state = rowState,
                keys = listOfNotNull(
                    activeAdhkarCard?.takeIf { shelf.showAdhkarSessionTile }?.let { adhkarCardKey(it.listId) },
                ) + shelf.listeningHistory.map(::recentCardKey),
            )
        }
        LazyRow(
            modifier = Modifier.fillMaxWidth(),
            state = rowState,
            contentPadding = PaddingValues(horizontal = horizontalPadding),
            horizontalArrangement = Arrangement.spacedBy(itemGap),
        ) {
            when (shelf.variant) {
                FfiHomeShelfVariant.RECENT -> {
                    if (shelf.showAdhkarSessionTile && activeAdhkarCard != null) {
                        item(key = adhkarCardKey(activeAdhkarCard.listId)) {
                            HomeAdhkarSessionCard(
                                listId = activeAdhkarCard.listId,
                                displayTitle = activeAdhkarCard.displayTitle,
                                currentIndex = activeAdhkarCard.currentIndex,
                                totalItems = activeAdhkarCard.totalItems,
                                illustration = hydrated.adhkarIllustrations[activeAdhkarCard.listId],
                                isPlaying = activeAdhkarCard.isPlaying,
                                isScreenActive = isScreenActive,
                                animate = animate,
                                tabletLayout = tabletLayout,
                                onOpenSession = onOpenAdhkarSession,
                                onTogglePlayPause = onToggleAdhkarPlayPause,
                                onLongPress = onLongPressAdhkarSession,
                            )
                        }
                    }

                    items(
                        items = shelf.listeningHistory,
                        key = ::recentCardKey,
                    ) { entry ->
                        val reciter = hydrated.recitersById[entry.reciterId]
                        val surahMeta = entry.surahNumber?.toInt()?.let { hydrated.surahsById[it] }
                        val surahTitle = localizedSurahTitle(surahMeta, entry.surahNumber?.toInt(), strings)
                        val isCurrent = isHistoryEntryCurrentlyLoaded(entry, recentPlaybackSlice)
                        val isPlaying = isCurrent && (recentPlaybackSlice?.isActivelyPlaying == true)
                        val meshPalette = if (entry.isUserUpload) {
                            hydrated.uploadMeshPalettes[entry.userRecitationId ?: entry.id]
                        } else {
                            null
                        }

                        HomeRecentReciterShelfItem(
                            entry = entry,
                            reciter = reciter,
                            uploadMeshPalette = meshPalette,
                            surahTitle = surahTitle,
                            engine = engine,
                            strings = strings,
                            isCurrent = isCurrent,
                            isPlaying = isPlaying,
                            playerBridge = if (isCurrent) recentPlayerBridge else null,
                            isScreenActive = isScreenActive,
                            animate = animate,
                            tabletLayout = tabletLayout,
                            onPress = { onRecentPlayToggle(entry, reciter) },
                            onArtworkPress = if (!entry.isUserUpload) {
                                { onRecentOpenReciter(entry) }
                            } else {
                                null
                            },
                            onLongPress = { onRecentLongPress(entry, reciter) },
                        )
                    }
                }

                FfiHomeShelfVariant.DEFAULT,
                FfiHomeShelfVariant.FEATURED,
                -> {
                    val isFeatured = shelf.variant == FfiHomeShelfVariant.FEATURED
                    items(
                        items = shelf.reciters,
                        key = { "${shelf.id}_${it.id}" },
                    ) { reciter ->
                        HomeBrowseReciterCard(
                            reciter = reciter,
                            isFeatured = isFeatured,
                            tabletLayout = tabletLayout,
                            onPress = { onReciterPress(reciter) },
                            onLongPress = { onReciterLongPress(reciter) },
                        )
                    }
                }

                FfiHomeShelfVariant.CIRCULAR -> {
                    items(
                        items = shelf.reciters,
                        key = { "${shelf.id}_${it.id}" },
                    ) { reciter ->
                        HomeCircularReciterCard(
                            reciter = reciter,
                            tabletLayout = tabletLayout,
                            onPress = { onReciterPress(reciter) },
                            onLongPress = { onReciterLongPress(reciter) },
                        )
                    }
                }

                FfiHomeShelfVariant.ADHKAR_HORIZONTAL -> {
                    items(
                        items = shelf.adhkarCategories,
                        key = { it.id },
                    ) { category ->
                        HomeAdhkarBentoCard(
                            category = category,
                            illustration = hydrated.adhkarIllustrations[category.id],
                            tabletLayout = tabletLayout,
                            onPress = { onAdhkarCategoryPress(category) },
                        )
                    }
                }

                FfiHomeShelfVariant.PLAYLIST -> {
                    items(
                        items = shelf.userPlaylists,
                        key = { it.id },
                    ) { playlist ->
                        HomePlaylistCard(
                            playlist = playlist,
                            tabletLayout = tabletLayout,
                            onPress = { onPlaylistPress(playlist) },
                        )
                    }
                }

                FfiHomeShelfVariant.REWAYAT -> {
                    items(
                        items = shelf.rewayat,
                        key = { it.slug },
                    ) { rewayah ->
                        HomeRewayatCard(
                            rewayah = rewayah,
                            tabletLayout = tabletLayout,
                            onPress = { onRewayahPress(rewayah) },
                        )
                    }
                }
            }
        }

        Spacer(modifier = Modifier.height(24.dp))
    }
}

private fun adhkarCardKey(listId: String): String = "adhkar_session_$listId"

/**
 * Isolates live ~250 ms `positionMs`/`durationMs` progress collection strictly to the single
 * currently-playing Continue Listening card so neither `HomeScreen` nor any sibling shelf/card
 * recomposes on playback ticks (`MAJOR-CS-03`).
 */
@Composable
private fun HomeRecentReciterShelfItem(
    entry: FfiListeningHistoryEntry,
    reciter: FfiCatalogReciter?,
    uploadMeshPalette: FfiSurahMeshPalette?,
    surahTitle: String,
    engine: HomeFeedEngine?,
    strings: BayaanStrings,
    isCurrent: Boolean,
    isPlaying: Boolean,
    playerBridge: PlayerBridge?,
    isScreenActive: Boolean,
    animate: Boolean,
    tabletLayout: com.bayaan.core.ffi.FfiIpadShelfLayout?,
    onPress: () -> Unit,
    onArtworkPress: (() -> Unit)?,
    onLongPress: () -> Unit,
) {
    val liveTiming = if (isCurrent && playerBridge != null) {
        val timingFlow = remember(playerBridge) {
            playerBridge.uiState
                .map { it.positionMs to it.durationMs }
                .distinctUntilChanged()
        }
        val initial = remember(playerBridge) {
            playerBridge.currentPlaybackTiming()
        }
        timingFlow.collectAsStateWithLifecycle(initialValue = initial).value
    } else {
        null
    }

    val liveDurationMs = if (liveTiming != null && liveTiming.second > 0L) {
        liveTiming.second
    } else {
        entry.durationMs.toLong()
    }
    val livePositionMs = if (liveTiming != null && liveTiming.second > 0L) {
        liveTiming.first.coerceIn(0L, liveDurationMs)
    } else {
        entry.positionMs.toLong()
    }
    val durSec = liveDurationMs.toDouble() / 1_000.0
    val posSec = livePositionMs.toDouble() / 1_000.0
    val remSec = (durSec - posSec).coerceAtLeast(0.0)
    val rustRemaining = engine?.formatRemainingTime(remSec, durSec) ?: "—"
    val remainingLabel = localizeRemainingTime(rustRemaining, strings)
    val progress = if (durSec > 0.0) (posSec / durSec).toFloat().coerceIn(0f, 1f) else 0f

    HomeRecentReciterCard(
        entry = entry,
        reciter = reciter,
        uploadMeshPalette = uploadMeshPalette,
        surahName = surahTitle,
        remainingLabel = remainingLabel,
        progressFraction = progress,
        isCurrentTrack = isCurrent,
        isPlaying = isPlaying,
        isScreenActive = isScreenActive,
        animate = animate,
        tabletLayout = tabletLayout,
        onPress = onPress,
        onArtworkPress = onArtworkPress,
        onLongPress = onLongPress,
    )
}

private fun PlayerBridge.currentPlaybackTiming(): Pair<Long, Long> {
    val s = uiState.value
    return s.positionMs to s.durationMs
}
