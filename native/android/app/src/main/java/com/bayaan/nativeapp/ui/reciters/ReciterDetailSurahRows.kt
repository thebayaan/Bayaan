package com.bayaan.nativeapp.ui.reciters

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.NonSkippableComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.surahs.SurahCard
import com.bayaan.nativeapp.ui.surahs.SurahListRow
import com.bayaan.nativeapp.ui.surahs.SurahOptionsDropdownMenu
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.theme.BayaanColors
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

@NonSkippableComposable
@Composable
internal fun ReciterSurahTableRow(
    row: FfiSurahListRow.SurahRow,
    rowIdx: Int,
    rows: List<FfiSurahListRow>,
    stream: FfiCatalogRewayahStream,
    visibleIds: List<Int>,
    surahsById: Map<Int, SurahMeta>,
    palettesBySurah: Map<Int, List<String>>,
    playerState: PlayerUiState,
    currentReciter: FfiCatalogReciter,
    displayName: String,
    isTablet: Boolean,
    useTableColumns: Boolean,
    pageMargin: Dp,
    tableHorizontalInset: Dp,
    colors: BayaanColors,
    strings: BayaanStrings,
    context: Context,
    resolvedEngine: BayaanEngine?,
    scope: CoroutineScope,
    playerBridge: PlayerBridge,
    optionsTargetState: MutableState<SurahMeta?>,
    dropdownSurahIdState: MutableState<Int?>,
    playlistPickerTargetState: MutableState<SurahMeta?>,
    surahInfoIdState: MutableState<Int?>,
    onOpenSurah: (SurahMeta) -> Unit,
    playFromSurah: (Int, FfiCatalogRewayahStream, List<Int>) -> Unit,
    buildTracksForRewayah: suspend (FfiCatalogReciter, FfiCatalogRewayahStream, List<Int>) -> List<AudioTrack>,
    isSurahLoved: (Int, String?) -> Boolean,
    isSurahDownloaded: (Int, String) -> Boolean,
    downloadForPlayback: (Int, String) -> String?,
    surahDownloadProgress: (Int, String) -> Float?,
    surahOptionProgress: (Int, String) -> Float?,
    toggleLoveSurah: (Int, FfiCatalogRewayahStream) -> Unit,
    downloadOrRemove: (SurahMeta, FfiCatalogRewayahStream) -> Unit,
) {
    var optionsTarget by optionsTargetState
    var dropdownSurahId by dropdownSurahIdState
    var playlistPickerTarget by playlistPickerTargetState
    var surahInfoId by surahInfoIdState
    val sid = row.surahIds.firstOrNull()?.toInt()
    val surah = sid?.let { surahsById[it] }
    if (surah != null) {
        val isCurrent = playerState.currentTrack?.surah == surah.id &&
            playerState.currentTrack?.reciterId == currentReciter.id &&
            (playerState.currentTrack?.rewayahId == null ||
                playerState.currentTrack?.rewayahId == stream.id)
        val nextIsSurahRow = rows.getOrNull(rowIdx + 1) is FfiSurahListRow.SurahRow
        SurahListRow(
            surah = surah,
            paletteHexColors = palettesBySurah[surah.id].orEmpty(),
            onClick = { playFromSurah(surah.id, stream, visibleIds) },
            modifier = Modifier.padding(horizontal = tableHorizontalInset),
            onLongClick = { optionsTarget = surah },
            onOptionsClick = {
                if (isTablet) {
                    dropdownSurahId = surah.id
                } else {
                    optionsTarget = surah
                }
            },
            isCurrentTrack = isCurrent,
            isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
            isLoved = isSurahLoved(surah.id, stream.id),
            isDownloaded = isSurahDownloaded(surah.id, stream.id),
            downloadProgress = surahDownloadProgress(surah.id, stream.id),
            tableColumns = useTableColumns,
            optionsDropdownContent = if (isTablet && dropdownSurahId == surah.id) {
                {
                    SurahOptionsDropdownMenu(
                        expanded = true,
                        onDismiss = { dropdownSurahId = null },
                        onPlayNow = { playFromSurah(surah.id, stream, visibleIds) },
                        onOpenInMushaf = { onOpenSurah(surah) },
                        onPlayNext = {
                            scope.launch {
                                val track = buildTracksForRewayah(currentReciter, stream, listOf(surah.id)).firstOrNull()
                                    ?: return@launch
                                playerBridge.dispatch(AudioCommand.PlayNext(track = track))
                            }
                        },
                        onAddToQueue = {
                            scope.launch {
                                val track = buildTracksForRewayah(currentReciter, stream, listOf(surah.id)).firstOrNull()
                                    ?: return@launch
                                playerBridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                            }
                        },
                        isLoved = isSurahLoved(surah.id, stream.id),
                        onToggleLove = { toggleLoveSurah(surah.id, stream) },
                        onAddToPlaylist = { playlistPickerTarget = surah },
                        // As [downloadOrRemove] decides, which is not always what the row's badge says.
                        isDownloaded = downloadForPlayback(surah.id, stream.id) != null,
                        isDownloading = surahOptionProgress(surah.id, stream.id) != null,
                        downloadProgress = surahOptionProgress(surah.id, stream.id),
                        onDownloadOrRemove = { downloadOrRemove(surah, stream) },
                        onLearnAboutSurah = { surahInfoId = surah.id },
                        onShare = {
                            val msg = strings.format(
                                "sheets:homeCardOptions.shareRecitation",
                                mapOf(
                                    "reciter" to displayName,
                                    "surah" to surahDisplayName(surah, strings.isRtl),
                                    "appName" to "Bayaan",
                                ),
                            )
                            val link = resolvedEngine?.let { eng ->
                                runCatching {
                                    eng.buildUniversalLinkUrl(
                                        FfiDeepLinkRoute.ReciterRecitation(
                                            slug = currentReciter.slug,
                                            surah = surah.id.toUShort(),
                                            rewayahId = stream.id,
                                            startSeconds = null,
                                        ),
                                    )
                                }.getOrNull()
                            }
                            launchSystemShareText(
                                context,
                                if (!link.isNullOrBlank()) "$msg\n$link" else msg,
                            )
                        },
                    )
                }
            } else {
                null
            },
        )
        // A5B-V08, A5B-V09 & A5B-R2-V02: No dividers on phone; table row
        // hairlines indented to the title column (`pageMargin + 68dp`) per SurahList/index.tsx:534-539.
        if (useTableColumns && nextIsSurahRow) {
            HorizontalDivider(
                thickness = 0.5.dp,
                color = colors.text(0.10f),
                modifier = Modifier.padding(
                    start = pageMargin + 68.dp,
                    end = pageMargin,
                ),
            )
        }
    }
}

@NonSkippableComposable
@Composable
internal fun ReciterSurahCardRow(
    row: FfiSurahListRow.SurahRow,
    stream: FfiCatalogRewayahStream,
    visibleIds: List<Int>,
    surahsById: Map<Int, SurahMeta>,
    palettesBySurah: Map<Int, List<String>>,
    playerState: PlayerUiState,
    currentReciter: FfiCatalogReciter,
    isTablet: Boolean,
    cardColumns: Int,
    listPaneWidthDp: Float,
    pageMargin: Dp,
    optionsTargetState: MutableState<SurahMeta?>,
    playFromSurah: (Int, FfiCatalogRewayahStream, List<Int>) -> Unit,
    isSurahLoved: (Int, String?) -> Boolean,
    isSurahDownloaded: (Int, String) -> Boolean,
) {
    var optionsTarget by optionsTargetState
    val horizontalCardGap = if (!isTablet && cardColumns == 2) {
        ((listPaneWidthDp - pageMargin.value * 2f) * 0.04f).coerceAtLeast(12f).dp
    } else {
        12.dp
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = pageMargin, end = pageMargin, bottom = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(horizontalCardGap),
    ) {
        for (col in 0 until cardColumns) {
            val sid = row.surahIds.getOrNull(col)?.toInt()
            val surah = sid?.let { surahsById[it] }
            if (surah != null) {
                // M-04: Scope card-view isCurrent check by rewayahId too
                val isCurrent = playerState.currentTrack?.surah == surah.id &&
                    playerState.currentTrack?.reciterId == currentReciter.id &&
                    (playerState.currentTrack?.rewayahId == null ||
                        playerState.currentTrack?.rewayahId == stream.id)
                SurahCard(
                    surah = surah,
                    paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                    onClick = { playFromSurah(surah.id, stream, visibleIds) },
                    onLongClick = { optionsTarget = surah },
                    onOptionsClick = { optionsTarget = surah },
                    isCurrentTrack = isCurrent,
                    isCurrentlyPlaying = isCurrent && playerState.isActivelyPlaying,
                    isLoved = isSurahLoved(surah.id, stream.id),
                    isDownloaded = isSurahDownloaded(surah.id, stream.id),
                    modifier = Modifier.weight(1f),
                )
            } else {
                Spacer(modifier = Modifier.weight(1f))
            }
        }
    }
}
