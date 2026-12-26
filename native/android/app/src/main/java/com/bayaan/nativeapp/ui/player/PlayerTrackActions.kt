package com.bayaan.nativeapp.ui.player

import android.widget.Toast
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.analytics.currentAnalyticsEvents
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.surahs.resolveDownloadExecutor
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The options of one recording, with what their rows show and do. */
internal class PlayerTrackOptions(
    val track: AudioTrack,
    val text: PlayerTrackText,
    val options: List<PlayerOption>,
    val download: TrackDownload,
    val isLoved: Boolean,
    val canLove: Boolean,
    val toggleLove: () -> Unit,
    val onSelect: (PlayerOption) -> Unit,
)

/** Loves and downloads [track] itself; every other option goes to [onSelect]. */
@Composable
internal fun rememberPlayerTrackOptions(
    track: AudioTrack,
    text: PlayerTrackText,
    canOpenReciter: Boolean,
    onSelect: (PlayerOption) -> Unit,
): PlayerTrackOptions {
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val repository = LocalBayaanRepository.current
    val analyticsEvents = currentAnalyticsEvents()
    val coroutineScope = rememberCoroutineScope()
    val surahId = track.surah
    val reciterId = track.reciterId?.takeIf { it.isNotBlank() }
    val uploadId = uploadIdOf(track.id)

    // Loving needs a surah and a reciter: Loved cannot show anything else.
    val canLove = surahId != null && reciterId != null
    var isLoved by remember(track.id) { mutableStateOf(false) }
    val lovedRevision = rememberUserDataRevision(repository, FfiUserDataDomain.LOVED_TRACKS)
    LaunchedEffect(repository, track.id, surahId, reciterId, track.rewayahId, lovedRevision) {
        if (repository == null || surahId == null || !canLove) {
            isLoved = false
            return@LaunchedEffect
        }
        isLoved = try {
            repository.listFavoriteSurahs().any { fav ->
                PlayerFormat.matchesFavoriteSurah(
                    favSurahNumber = fav.surahNumber.toInt(),
                    favReciterId = fav.reciterId,
                    favRewayatId = fav.rewayatId,
                    surahId = surahId,
                    reciterId = reciterId,
                    rewayatId = track.rewayahId,
                    favUserRecitationId = fav.userRecitationId,
                    uploadId = uploadId,
                )
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Throwable) {
            false
        }
    }

    val handleToggleLove: () -> Unit = {
        if (surahId != null && canLove) {
            isLoved = !isLoved
            coroutineScope.launch {
                try {
                    // An upload is loved as itself: by its own id and without a rewayah (`toggleTrackLoved`).
                    repository?.toggleFavoriteSurah(
                        surahNumber = surahId,
                        reciterId = reciterId,
                        rewayatId = track.rewayahId.takeIf { uploadId == null },
                        userRecitationId = uploadId,
                        nowMs = System.currentTimeMillis(),
                    )?.let {
                        isLoved = it
                        analyticsEvents?.favoriteToggled(surahId, reciterId.orEmpty(), isAdded = it)
                    }
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (_: Throwable) {
                    // Keep optimistic toggle if UserDb is unavailable in isolated previews.
                }
            }
        }
    }

    val download = rememberTrackDownload(repository, track)
    var requestedDownload by remember { mutableStateOf<String?>(null) }
    val showDownloadFailure: () -> Unit = {
        requestedDownload = null
        val title = strings.format(
            "sheets:options.downloadFailedTitle",
            mapOf("surah" to text.title),
            fallback = "Couldn't download ${text.title}",
        )
        val hint = strings.get(
            "sheets:options.downloadFailedHint",
            fallback = "Check your internet connection and try again.",
        )
        Toast.makeText(context, "$title: $hint", Toast.LENGTH_LONG).show()
    }
    LaunchedEffect(download.hasFailed) {
        if (download.hasFailed && requestedDownload == track.id) showDownloadFailure()
    }
    val handleDownload: () -> Unit = {
        val downloads = resolveDownloadExecutor(context, null)
        if (downloads != null && surahId != null && reciterId != null) {
            requestedDownload = track.id
            coroutineScope.launch {
                val queued = withContext(Dispatchers.IO) {
                    runCatching {
                        downloads.enqueueSurah(
                            reciterId = reciterId,
                            rewayatId = track.rewayahId,
                            surah = surahId,
                            title = text.title,
                            subtitle = text.artist,
                        )
                    }
                }
                if (queued.isFailure) showDownloadFailure()
            }
        }
    }

    return PlayerTrackOptions(
        track = track,
        text = text,
        options = playerOptionsFor(track, canOpenReciter = canOpenReciter),
        download = download,
        isLoved = isLoved,
        canLove = canLove,
        toggleLove = handleToggleLove,
        onSelect = { option ->
            when (option) {
                PlayerOption.LOVE -> handleToggleLove()
                PlayerOption.DOWNLOAD -> handleDownload()
                else -> onSelect(option)
            }
        },
    )
}
