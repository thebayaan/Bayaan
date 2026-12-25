package com.bayaan.nativeapp.ui.browse

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.surahs.NowPlayingBars
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.surahs.surahMeaningOrNull
import com.bayaan.nativeapp.ui.theme.Bayaan

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun SystemPlaylistSurahRow(
    index: Int,
    surahs: List<SurahMeta>,
    playerState: PlayerUiState,
    activeReciter: FfiCatalogReciter?,
    activeRewayah: FfiCatalogRewayahStream?,
    reciterDisplay: String?,
    palettesBySurah: Map<Int, List<String>>,
    playPlaylist: (Int, Boolean) -> Unit,
    onOptions: (SurahMeta) -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current

    val surah = surahs[index]
    val isCurrent = playerState.currentTrack?.surah == surah.id &&
        playerState.currentTrack?.reciterId == activeReciter?.id &&
        (activeRewayah == null || playerState.currentTrack?.rewayahId == activeRewayah?.id)
    val displayName = surahDisplayName(surah, strings.isRtl)
    val meaning = surahMeaningOrNull(surah, strings.isRtl)

    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .combinedClickable(
                    onClick = { playPlaylist(index, false) },
                    onLongClick = {
                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                        onOptions(surah)
                    },
                )
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = "${bayaanNumber(surah.id)}. $displayName",
                    style = type.style(15f, FontWeight.SemiBold),
                    color = if (isCurrent) colors.readablePrimary else colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(bottom = 4.dp),
                )
                if (meaning != null) {
                    Text(
                        text = meaning,
                        style = type.style(13f, FontWeight.Normal),
                        color = colors.textSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (!reciterDisplay.isNullOrBlank()) {
                    Text(
                        text = bayaanString(
                            "collection:systemPlaylist.withReciter",
                            mapOf("reciter" to reciterDisplay),
                        ),
                        style = type.style(11f, FontWeight.Normal),
                        color = colors.textSecondary(0.80f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(top = 2.dp),
                    )
                }
            }

            Box(
                modifier = Modifier.padding(start = 12.dp),
                contentAlignment = Alignment.Center,
            ) {
                if (isCurrent) {
                    NowPlayingBars(
                        isPlaying = playerState.isActivelyPlaying,
                        paletteHexColors = palettesBySurah[surah.id].orEmpty(),
                    )
                } else {
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .background(colors.text(0.10f))
                            .clickable(role = Role.Button) {
                                playPlaylist(index, false)
                            }
                            .padding(horizontal = 14.dp, vertical = 8.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = bayaanString("common:actions.play"),
                            style = type.style(12f, FontWeight.Medium),
                            color = colors.text,
                            maxLines = 1,
                        )
                    }
                }
            }
        }
        HorizontalDivider(
            thickness = 0.5.dp,
            color = colors.border.copy(alpha = 0.10f),
        )
    }
}
