package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan

// ── 4. Loved Surahs Screen ───────────────────────────────────────────────────

/**
 * Loved Surahs screen matching `develop-ref/app/(tabs)/(c.collection)/loved.tsx`,
 * preserving strict catalog vs upload isolation via Rust `listFavoriteSurahs()` & `toggleLovedRecitation()`.
 */
@Composable
fun LovedSurahsScreen(
    state: CollectionUiState,
    showBack: Boolean,
    onBack: () -> Unit,
    onPlayLovedAt: (tracks: List<ResolvedLovedTrack>, startIndex: Int) -> Unit,
    onShuffleLoved: (tracks: List<ResolvedLovedTrack>) -> Unit,
    onQueueTrack: (ResolvedLovedTrack) -> Unit,
    onDownloadTrack: (ResolvedLovedTrack) -> Unit,
    onDownloadAllLoved: (List<ResolvedLovedTrack>) -> Unit,
    onRemoveFromLoved: (ResolvedLovedTrack) -> Unit,
    onUnloveAll: () -> Unit,
    onOpenReciter: (String) -> Unit,
    modifier: Modifier = Modifier,
    /** Play All skips rows that cannot be played; a tap on such a row does nothing. */
    onPlayAllLoved: (tracks: List<ResolvedLovedTrack>) -> Unit = { onPlayLovedAt(it, 0) },
    nowPlaying: CollectionNowPlaying = CollectionNowPlaying(),
    menu: CollectionTrackMenuCallbacks = CollectionTrackMenuCallbacks(),
    runningDownload: DownloadBatchOutcome.Pending? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()
    // A surah of a reciter who left the catalogue cannot be shown or played (`loved.tsx`).
    val tracks = remember(state.lovedTracks) {
        state.lovedTracks.filter { it.isUpload || it.reciterLookupName != null }
    }

    var showUnloveAllDialog by remember { mutableStateOf(false) }

    val listState = rememberLazyListState()
    val headerTitleAlpha by remember(tracks.isEmpty()) {
        derivedStateOf {
            if (tracks.isEmpty()) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val title = strings.get("collection:collectionScreen.loved", "Loved")
    val subtitle = strings.plural(
        key = "common:counts.surahs",
        count = tracks.size.toLong(),
        params = mapOf("count" to strings.formatNumber(tracks.size)),
    )

    val downloadableLoved = remember(tracks) {
        tracks.filter { it.isCatalogRecitation && !it.isDownloaded }
    }
    val allDownloaded = tracks.isNotEmpty() && downloadableLoved.isEmpty()

    val headerActions = listOf(
        CollectionOptionAction(
            label = when {
                runningDownload != null -> batchMenuLabel(strings, runningDownload)
                allDownloaded -> strings.get("collection:lovedScreen.allDownloaded", "All Downloaded")
                else -> strings.get("collection:lovedScreen.downloadAll", "Download All")
            },
            icon = if (allDownloaded) BayaanIcon.Check else BayaanIcon.Download,
            enabled = runningDownload == null && !allDownloaded && downloadableLoved.isNotEmpty(),
            onClick = { onDownloadAllLoved(downloadableLoved) },
        ),
        CollectionOptionAction(
            label = strings.get("collection:lovedScreen.unloveAll", "Unlove All Surahs"),
            icon = BayaanIcon.Trash,
            destructive = true,
            enabled = state.lovedTracks.isNotEmpty(),
            onClick = { showUnloveAllDialog = true },
        ),
    )

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        CollectionMaxWidthWrapper(modifier = Modifier.fillMaxSize()) {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = bottomChrome + 32.dp),
            ) {
                item(key = "loved_hero") {
                    CollectionHeroHeader(
                        title = title,
                        subtitle = subtitle,
                        icon = {
                            BayaanIconImage(
                                icon = BayaanIcon.Heart,
                                contentDescription = null,
                                tint = colors.text,
                                filled = true,
                                modifier = Modifier.size(30.dp),
                            )
                        },
                        showPlaybackActions = tracks.isNotEmpty(),
                        playbackEnabled = tracks.isNotEmpty(),
                        onPlayAll = { onPlayAllLoved(tracks) },
                        onShuffle = { onShuffleLoved(tracks) },
                        optionsTitle = title,
                        optionsSubtitle = subtitle,
                        optionsActions = headerActions,
                    )
                }

                if (tracks.isEmpty()) {
                    item(key = "loved_empty") {
                        CollectionEmptyState(
                            title = strings.get("collection:collectionScreen.empty.loved", "No loved surahs yet"),
                            subtitle = strings.get(
                                "collection:lovedScreen.emptySubtitle",
                                "Love surahs to see them here",
                            ),
                            icon = {
                                BayaanIconImage(
                                    icon = BayaanIcon.Heart,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(48.dp),
                                )
                            },
                        )
                    }
                } else {
                    itemsIndexed(tracks, key = { _, t -> t.id }) { index, track ->
                        val rowTitle = if (track.isUpload) track.uploadTitle ?: track.surahName else track.surahName
                        val ref = track.toTrackRef()
                        val downloadProgress = if (track.isCatalogRecitation) {
                            downloadProgressFor(state.activeDownloads, track.reciterId, track.surahNumber, track.rewayatId)
                        } else {
                            null
                        }
                        val actions = buildList {
                            add(
                                CollectionOptionAction(
                                    label = strings.get("sheets:options.playNow", "Play Now"),
                                    icon = BayaanIcon.Play,
                                    onClick = { onPlayLovedAt(tracks, index) },
                                ),
                            )
                            addAll(
                                collectionTrackActions(
                                    strings = strings,
                                    ref = ref,
                                    // Every row here is loved: its love row removes it.
                                    menu = menu.copy(onToggleLove = { onRemoveFromLoved(track) }),
                                    isLoved = true,
                                    download = when {
                                        !track.isCatalogRecitation -> CollectionDownloadEntry.None
                                        downloadProgress != null -> CollectionDownloadEntry.Running(downloadProgress)
                                        track.isDownloaded -> CollectionDownloadEntry.Done
                                        else -> CollectionDownloadEntry.Available { onDownloadTrack(track) }
                                    },
                                    onQueue = { onQueueTrack(track) },
                                    onGoToReciter = if (track.isCatalogRecitation) {
                                        { onOpenReciter(track.reciterId.orEmpty()) }
                                    } else {
                                        null
                                    },
                                    canShare = canShareRecitation(state.catalogReciters, ref),
                                ),
                            )
                        }
                        val isCurrent = nowPlaying.isCurrent(
                            ref.uploadId, track.reciterId, track.surahNumber, track.rewayatId,
                        )

                        CollectionTrackRow(
                            surahNumber = if (track.isUpload) track.uploadSurahNumber ?: 0 else track.surahNumber,
                            title = rowTitle,
                            reciterName = track.reciterDisplayName,
                            artworkUrl = track.reciterImageUrl,
                            rewayahLabel = rewayahStyleLabel(strings, track.rewayahDisplayName, track.styleKey),
                            isDownloaded = track.isDownloaded,
                            optionsTitle = rowTitle,
                            optionsSubtitle = track.reciterDisplayName,
                            optionsActions = actions,
                            onClick = { onPlayLovedAt(tracks, index) },
                            surahGlyphFont = surahGlyphFont,
                            showSurahNumberPrefix = !track.isUpload || track.uploadIsSurah,
                            reciterLookupName = track.reciterLookupName,
                            isCurrent = isCurrent,
                            isPlaying = isCurrent && nowPlaying.isPlaying,
                            nowPlayingPalette = nowPlaying.palette,
                            downloadProgress = downloadProgress,
                        )
                    }
                }
            }
        }

        CollectionTopBar(
            title = title,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = tracks.isNotEmpty(),
            modifier = Modifier.align(Alignment.TopCenter),
        )
    }

    if (showUnloveAllDialog) {
        CollectionDestructiveDialog(
            title = strings.get("collection:lovedScreen.unloveAllTitle", "Unlove All Surahs?"),
            message = strings.get(
                "collection:lovedScreen.unloveAllConfirm",
                "This removes every surah from your Loved list. This can't be undone.",
            ),
            confirmLabel = strings.get("common:actions.remove", "Remove"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { showUnloveAllDialog = false },
            onConfirm = onUnloveAll,
        )
    }
}
