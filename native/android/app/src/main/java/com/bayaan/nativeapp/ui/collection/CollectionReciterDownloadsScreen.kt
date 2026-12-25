package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.testTag as semanticsTestTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.activeSurahTitleStyle
import com.bayaan.nativeapp.ui.surahs.surahMeaningOrNull
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Reciter Downloads Detail screen matching `develop-ref/components/collection/ReciterDownloadsList.tsx`:
 * - `80.dp` `6.dp`-radius reciter artwork hero + Play All / Shuffle / Remove All actions
 * - Active downloads for this reciter (Pause/Resume/Retry/Cancel)
 * - Surah list sorted by Rust `downloadsForReciterSorted(reciterId)` with `SurahNames` calligraphy glyph
 */
@Composable
fun ReciterDownloadsScreen(
    reciterId: String,
    reciterName: String,
    reciterImageUrl: String?,
    downloads: List<ResolvedDownloadedSurah>,
    activeTasksForReciter: List<ActiveSurahDownloadTask>,
    showBack: Boolean,
    onBack: () -> Unit,
    onPlayAll: () -> Unit,
    onShuffle: () -> Unit,
    onPlayFromDownload: (ResolvedDownloadedSurah) -> Unit,
    onQueueDownload: (ResolvedDownloadedSurah) -> Unit,
    onOpenReciter: () -> Unit,
    onPauseTask: (taskId: String) -> Unit,
    onResumeTask: (taskId: String) -> Unit,
    onCancelTask: (taskId: String) -> Unit,
    onDeleteDownload: (ResolvedDownloadedSurah) -> Unit,
    onDeleteAllForReciter: () -> Unit,
    modifier: Modifier = Modifier,
    reciterLookupName: String? = null,
    nowPlaying: CollectionNowPlaying = CollectionNowPlaying(),
    menu: CollectionTrackMenuCallbacks = CollectionTrackMenuCallbacks(),
    lovedTracks: List<ResolvedLovedTrack> = emptyList(),
    isOffline: Boolean = false,
    /** Gives each row the meaning and verse count of its surah. */
    surahs: List<FfiSurahMeta> = emptyList(),
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()
    val surahsByNumber = remember(surahs) { surahs.associateBy { it.id.toInt() } }

    var showRemoveAllDialog by remember { mutableStateOf(false) }
    var deletingSingle by remember { mutableStateOf<ResolvedDownloadedSurah?>(null) }

    val listState = rememberLazyListState()
    val isCompletelyEmpty = downloads.isEmpty() && activeTasksForReciter.isEmpty()
    val headerTitleAlpha by rememberCollectionTitleAlpha(listState, alwaysShown = isCompletelyEmpty)

    val subtitle = strings.plural(
        key = "collection:downloadsScreen.surahsDownloaded",
        count = downloads.size.toLong(),
        params = mapOf("count" to strings.formatNumber(downloads.size)),
    )

    val headerActions = listOf(
        CollectionOptionAction(
            label = strings.get("sheets:options.goToReciter", "Go to Reciter"),
            vectorIcon = CollectionProfileIconFilled,
            onClick = onOpenReciter,
        ),
        CollectionOptionAction(
            label = strings.get("collection:downloadsScreen.removeAll", "Remove All Downloads"),
            icon = BayaanIcon.Trash,
            destructive = true,
            enabled = downloads.isNotEmpty(),
            onClick = { showRemoveAllDialog = true },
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
                if (isCompletelyEmpty) {
                    collectionEmptyItem(key = "reciter_downloads_empty") {
                        CollectionEmptyState(
                            title = strings.get("collection:reciterDownloads.empty", "No downloads for this reciter"),
                            subtitle = "",
                            icon = {
                                BayaanIconImage(
                                    icon = BayaanIcon.Download,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(48.dp),
                                )
                            },
                        )
                    }
                    return@LazyColumn
                }

                // Reciter artwork hero (`80.dp`, `6.dp` radius) + LTR transport actions
                item(key = "reciter_downloads_hero_$reciterId") {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .statusBarsPadding()
                            .padding(start = 20.dp, end = 20.dp, top = 40.dp, bottom = 14.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        CollectionReciterImage(
                            imageUrl = reciterImageUrl,
                            contentDescription = reciterName,
                            size = 80.dp,
                            cornerRadius = 6.dp,
                            iconSize = 32.dp,
                            reciterLookupName = reciterLookupName,
                        )
                        Spacer(Modifier.height(12.dp))
                        Text(
                            text = reciterName,
                            style = Bayaan.type.style(
                                17f,
                                FontWeight.Bold,
                                letterSpacing = if (strings.allowsLetterSpacing) (-0.3).sp else 0.sp,
                            ),
                            color = colors.text,
                            textAlign = TextAlign.Center,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Spacer(Modifier.height(8.dp))
                        Text(
                            text = subtitle,
                            style = Bayaan.type.style(12f, FontWeight.Normal),
                            color = colors.text,
                            textAlign = TextAlign.Center,
                        )
                        if (downloads.isNotEmpty()) {
                            Spacer(Modifier.height(14.dp))
                            // The row keeps its order in Arabic; the menu opened from it does not.
                            val pageDirection = LocalLayoutDirection.current
                            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(42.dp)
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(colors.textSecondary(0.08f)),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        CompositionLocalProvider(LocalLayoutDirection provides pageDirection) {
                                            CollectionOptionsTrigger(
                                                title = reciterName,
                                                subtitle = subtitle,
                                                actions = headerActions,
                                                iconTint = colors.text,
                                                iconSize = 20.dp,
                                            )
                                        }
                                    }
                                    Box(
                                        modifier = Modifier
                                            .size(42.dp)
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(colors.text)
                                            .clickable(role = Role.Button, onClick = onPlayAll),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        BayaanIconImage(
                                            icon = BayaanIcon.Play,
                                            contentDescription = strings.get("common:actions.play", "Play"),
                                            tint = colors.background,
                                            modifier = Modifier
                                                .padding(start = 4.dp)
                                                .size(16.dp),
                                        )
                                    }
                                    Box(
                                        modifier = Modifier
                                            .size(42.dp)
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(colors.textSecondary(0.08f))
                                            .clickable(role = Role.Button, onClick = onShuffle),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        BayaanIconImage(
                                            icon = BayaanIcon.Shuffle,
                                            contentDescription = strings.get("common:actions.shuffle", "Shuffle"),
                                            tint = colors.text,
                                            modifier = Modifier.size(20.dp),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                if (activeTasksForReciter.isNotEmpty()) {
                    items(activeTasksForReciter, key = { "reciter_active:${it.taskId}" }) { task ->
                        ActiveDownloadTaskCard(
                            task = task,
                            onPause = { onPauseTask(task.taskId) },
                            onResume = { onResumeTask(task.taskId) },
                            onCancel = { onCancelTask(task.taskId) },
                            isOffline = isOffline,
                        )
                    }
                }

                items(downloads, key = { it.uniqueKey }) { dl ->
                    val isCurrent = nowPlaying.isCurrent(null, dl.reciterId, dl.surahNumber, dl.rewayatId)
                    ReciterDownloadedSurahRow(
                        download = dl,
                        surah = surahsByNumber[dl.surahNumber],
                        surahGlyphFont = surahGlyphFont,
                        onPlay = { onPlayFromDownload(dl) },
                        onQueue = { onQueueDownload(dl) },
                        onRemove = { deletingSingle = dl },
                        menu = menu,
                        isLoved = isLovedCollectionTrack(lovedTracks, dl.toTrackRef()),
                        isCurrent = isCurrent,
                        isPlaying = isCurrent && nowPlaying.isPlaying,
                        nowPlayingPalette = nowPlaying.palette,
                    )
                }
            }
        }

        CollectionTopBar(
            title = reciterName,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = downloads.isNotEmpty(),
            modifier = Modifier.align(Alignment.TopCenter),
        )
    }

    if (showRemoveAllDialog) {
        CollectionDestructiveDialog(
            title = strings.get("collection:downloadsScreen.removeAll", "Remove All Downloads"),
            message = strings.format(
                key = "collection:downloadsScreen.removeReciterConfirm",
                params = mapOf("reciter" to reciterName),
                fallback = "This deletes every downloaded surah by $reciterName from this device.",
            ),
            confirmLabel = strings.get("common:actions.remove", "Remove"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { showRemoveAllDialog = false },
            onConfirm = onDeleteAllForReciter,
        )
    }

    val single = deletingSingle
    if (single != null) {
        CollectionDestructiveDialog(
            title = strings.get("sheets:downloadOptions.removeTitle", "Remove Download"),
            message = strings.get(
                "sheets:downloadOptions.removeMessage",
                "Are you sure you want to remove this download?",
            ),
            confirmLabel = strings.get("common:actions.remove", "Remove"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { deletingSingle = null },
            onConfirm = { onDeleteDownload(single) },
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ReciterDownloadedSurahRow(
    download: ResolvedDownloadedSurah,
    surah: FfiSurahMeta?,
    surahGlyphFont: androidx.compose.ui.text.font.FontFamily,
    onPlay: () -> Unit,
    onQueue: () -> Unit,
    onRemove: () -> Unit,
    menu: CollectionTrackMenuCallbacks = CollectionTrackMenuCallbacks(),
    isLoved: Boolean = false,
    isCurrent: Boolean = false,
    isPlaying: Boolean = false,
    nowPlayingPalette: List<String> = emptyList(),
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    val glyph = remember(download.surahNumber) { collectionSurahGlyph(download.surahNumber) }
    var showLongPressSheet by remember { mutableStateOf(false) }

    val detailSubtitle = rewayahStyleLabel(strings, download.rewayahDisplayName, download.styleKey).orEmpty()
    // As `SurahItem.tsx`: the meaning, or the verse count where there is none to show (Arabic).
    val meaning = surah?.let {
        surahMeaningOrNull(it.toAppSurahMeta(), strings.isRtl)
            ?: strings.plural(
                key = "home:surahItem.verses",
                count = it.versesCount.toLong(),
                params = mapOf("count" to strings.formatNumber(it.versesCount.toInt())),
            )
    }
    // The glyph has a fixed box and cannot wrap, so it must not follow the font scale.
    val glyphSize = with(LocalDensity.current) { 20.dp.toSp() }

    val actions = buildList {
        add(
            CollectionOptionAction(
                label = strings.get("sheets:options.playNow", "Play Now"),
                icon = BayaanIcon.Play,
                onClick = onPlay,
            ),
        )
        addAll(
            collectionTrackActions(
                strings = strings,
                ref = download.toTrackRef(),
                menu = menu,
                isLoved = isLoved,
                onQueue = onQueue,
            ),
        )
        add(
            CollectionOptionAction(
                label = strings.get("sheets:downloadOptions.removeTitle", "Remove Download"),
                icon = BayaanIcon.Trash,
                destructive = true,
                onClick = onRemove,
            ),
        )
    }
    val nowPlayingState = strings.get("player:queue.nowPlaying", "Now Playing")

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(
                if (isCurrent) Modifier.semantics { stateDescription = nowPlayingState } else Modifier,
            )
            .combinedClickable(
                role = Role.Button,
                onClick = onPlay,
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    showLongPressSheet = true
                },
            )
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier.size(width = 60.dp, height = 45.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = glyph,
                fontFamily = surahGlyphFont,
                fontSize = glyphSize,
                color = colors.text,
                maxLines = 1,
                // The title beside it names the surah.
                modifier = Modifier.clearAndSetSemantics { semanticsTestTag = "reciter_download_glyph" },
            )
        }

        Spacer(Modifier.width(8.dp))

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            val titleStyle = Bayaan.type.style(14f, FontWeight.SemiBold)
            Text(
                text = "${strings.formatNumber(download.surahNumber)}. ${download.surahName}",
                style = if (isCurrent) {
                    activeSurahTitleStyle(titleStyle, download.surahNumber.coerceIn(1, 114))
                } else {
                    titleStyle
                },
                color = if (isCurrent) Color.Unspecified else colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Icon(
                    imageVector = A5FeatherIcons.ArrowDownCircle,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier
                        .size(12.dp)
                        .testTag("reciter_download_badge"),
                )
                if (meaning != null) {
                    Text(
                        text = meaning,
                        style = Bayaan.type.style(11.5f, FontWeight.Medium),
                        color = colors.textSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            if (detailSubtitle.isNotBlank()) {
                Text(
                    text = detailSubtitle,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        Spacer(Modifier.width(8.dp))

        CollectionOptionsTrigger(
            title = download.surahName,
            subtitle = download.reciterDisplayName,
            actions = actions,
            iconTint = colors.text,
            iconSize = 18.dp,
            indicator = if (isCurrent) {
                { CollectionNowPlayingBars(isPlaying, nowPlayingPalette) }
            } else {
                null
            },
        )
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = download.surahName,
            subtitle = download.reciterDisplayName,
            actions = actions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}
