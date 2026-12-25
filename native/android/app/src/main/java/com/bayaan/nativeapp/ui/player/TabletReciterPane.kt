package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.reciters.ReciterPortrait
import com.bayaan.nativeapp.ui.reciters.SurahPlaybackTarget
import com.bayaan.nativeapp.ui.reciters.localizedRewayahShortName
import com.bayaan.nativeapp.ui.reciters.localizedRewayahTabLabel
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.search.SearchSurahOptionsHost
import com.bayaan.nativeapp.ui.surahs.SurahListRow
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Sort order chosen on the reciter's profile (`reciterProfileSortOption`). */
private const val PREF_SURAH_SORT = "reciterProfileSortOption"

@Immutable
private data class ReciterPaneData(
    val requestedId: String,
    val reciter: FfiCatalogReciter,
    val recordings: List<FfiCatalogRewayahStream>,
    val sort: String?,
)

/** The surahs of [recording] in the profile's sort order. */
internal fun reciterPaneSurahs(surahs: List<SurahMeta>, surahList: List<Int>, sort: String?): List<SurahMeta> {
    val available = if (surahList.isEmpty()) surahs else surahs.filter { it.id in surahList }
    return when (sort?.lowercase()) {
        "desc" -> available.sortedByDescending { it.id }
        "revelation", "rev" -> available.sortedBy { it.revelationOrder }
        else -> available.sortedBy { it.id }
    }
}

/** The queue a tap on [surahId] starts: that surah, those after it, then those before. */
internal fun queueFrom(surahs: List<SurahMeta>, surahId: Int): List<SurahMeta> {
    val start = surahs.indexOfFirst { it.id == surahId }
    return if (start < 0) emptyList() else surahs.drop(start) + surahs.take(start)
}

/** The playing reciter's recordings and surahs beside the player (`TabletPlayerReciterColumn.tsx`). */
@Composable
internal fun TabletReciterPane(
    reciterId: String,
    playingRewayatId: String?,
    state: PlayerUiState,
    actions: PlayerActions,
    repository: BayaanRepository?,
    contentPadding: PaddingValues,
    modifier: Modifier = Modifier,
    onOpenProfile: (() -> Unit)? = null,
    onOpenInMushaf: (Int) -> Unit = {},
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val engine = currentPlayerEngine()
    val scope = rememberCoroutineScope()
    val data by produceState<ReciterPaneData?>(null, engine, reciterId) {
        value = engine?.let { withContext(Dispatchers.IO) { loadReciterPane(it, reciterId) } }
    }
    val loaded = data?.takeIf { it.requestedId == reciterId }
    if (loaded == null || engine == null) {
        Box(modifier.fillMaxSize().padding(contentPadding), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = colors.textSecondary)
        }
        return
    }

    var selectedId by remember(reciterId, playingRewayatId) { mutableStateOf(playingRewayatId) }
    val recording = loaded.recordings.firstOrNull { it.id == selectedId } ?: loaded.recordings.firstOrNull()
    val surahs = remember(recording, loaded.sort) {
        recording?.let { reciterPaneSurahs(RustQuranMetadata.surahs, it.surahList.map { id -> id.toInt() }, loaded.sort) }
            .orEmpty()
    }
    val lovedRevision = rememberUserDataRevision(repository, FfiUserDataDomain.LOVED_TRACKS)
    val lovedSurahs by produceState(emptySet<Int>(), engine, reciterId, recording?.id, lovedRevision) {
        value = withContext(Dispatchers.IO) {
            runCatching {
                engine.listFavoriteSurahs().filter {
                    it.userRecitationId.isNullOrBlank() && it.reciterId == loaded.reciter.id &&
                        (it.rewayatId.isNullOrBlank() || it.rewayatId == recording?.id)
                }.map { it.surahNumber.toInt() }.toSet()
            }.getOrDefault(emptySet())
        }
    }
    val downloadRevision = rememberUserDataRevision(repository, FfiUserDataDomain.DOWNLOADS)
    val downloadedSurahs by produceState(emptySet<Int>(), engine, reciterId, recording?.id, downloadRevision) {
        value = withContext(Dispatchers.IO) {
            runCatching {
                engine.downloadsForReciterSorted(loaded.reciter.id).filter { it.rewayatId == recording?.id }
                    .map { it.surahNumber.toInt() }.toSet()
            }.getOrDefault(emptySet())
        }
    }

    fun play(surah: SurahMeta) {
        val stream = recording ?: return
        val queued = queueFrom(surahs, surah.id)
        scope.launch {
            val tracks = withContext(Dispatchers.IO) {
                queued.mapNotNull { surahTrack(engine, repository, loaded.reciter, stream, it, strings) }
            }
            if (tracks.firstOrNull()?.surah != surah.id) return@launch
            actions.onDispatch(AudioCommand.LoadQueue(source = AudioSourceKind.MAIN, tracks = tracks))
        }
    }

    var optionsSurah by remember { mutableStateOf<SurahMeta?>(null) }
    if (repository != null && recording != null) {
        SearchSurahOptionsHost(
            surah = optionsSurah,
            engine = engine,
            repository = repository,
            dispatch = actions.onDispatch,
            onDismiss = { optionsSurah = null },
            onPlay = ::play,
            onOpenInMushaf = { onOpenInMushaf(it.id) },
            // Only for a reciter without the surah, which this list does not show.
            onBrowseRecitersForSurah = {},
            recording = remember(loaded.reciter, recording) { SurahPlaybackTarget.Play(loaded.reciter, recording) },
        )
    }

    LazyColumn(modifier = modifier.fillMaxSize().testTag("player_reciter_pane"), contentPadding = contentPadding) {
        item(key = "reciter") {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                ReciterPortrait(
                    imageUrl = loaded.reciter.imageUrl,
                    displayName = loaded.reciter.name,
                    reciterName = loaded.reciter.name,
                    shape = CircleShape,
                    iconSize = 18.dp,
                    modifier = Modifier.size(44.dp),
                )
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = reciterLocalizedName(loaded.reciter, strings.isRtl),
                        style = type.style(17f, FontWeight.Bold),
                        color = colors.text,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (recording != null) {
                        Text(
                            text = localizedRewayahTabLabel(recording, engine, strings),
                            style = type.style(13f, FontWeight.Medium),
                            color = colors.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                if (onOpenProfile != null) {
                    Box(
                        modifier = Modifier
                            .size(44.dp)
                            .clip(CircleShape)
                            .clickable(role = Role.Button, onClick = onOpenProfile),
                        contentAlignment = Alignment.Center,
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.ChevronRight,
                            contentDescription = strings.get(
                                "player:a11y.openFullProfile",
                                fallback = "Open full profile",
                            ),
                            tint = colors.textSecondary,
                            modifier = Modifier.size(18.dp).scale(scaleX = if (strings.isRtl) -1f else 1f, scaleY = 1f),
                        )
                    }
                }
            }
        }
        if (loaded.recordings.size > 1) {
            item(key = "recordings") {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    loaded.recordings.forEach { stream ->
                        val isSelected = stream.id == recording?.id
                        Text(
                            text = localizedRewayahTabLabel(stream, engine, strings),
                            style = type.style(13f, FontWeight.SemiBold),
                            color = if (isSelected) colors.background else colors.text,
                            modifier = Modifier
                                .clip(RoundedCornerShape(16.dp))
                                .background(if (isSelected) colors.text else colors.text(0.06f))
                                .semantics { selected = isSelected }
                                .clickable(role = Role.Button) { selectedId = stream.id }
                                .padding(horizontal = 14.dp, vertical = 8.dp),
                        )
                    }
                }
            }
        }
        items(surahs, key = { it.id }) { surah ->
            val playing = state.currentTrack
            val isCurrent = playing?.surah == surah.id &&
                playing.reciterId in listOf(reciterId, loaded.reciter.id) &&
                playing.rewayahId == recording?.id
            SurahListRow(
                surah = surah,
                paletteHexColors = emptyList(),
                onClick = { play(surah) },
                isCurrentTrack = isCurrent,
                isCurrentlyPlaying = isCurrent && state.isActivelyPlaying,
                isLoved = surah.id in lovedSurahs,
                isDownloaded = surah.id in downloadedSurahs,
                onOptionsClick = { optionsSurah = surah },
            )
        }
    }
}

private fun loadReciterPane(engine: BayaanEngine, reciterId: String): ReciterPaneData? {
    val reciter = runCatching { engine.getReciter(reciterId) }.getOrNull() ?: return null
    val recordings = runCatching { engine.sortReciterRewayatForProfile(reciter.id) }.getOrNull().orEmpty()
    return ReciterPaneData(
        requestedId = reciterId,
        reciter = reciter,
        recordings = recordings.ifEmpty { reciter.rewayat },
        sort = runCatching { engine.getPreference(PREF_SURAH_SORT) }.getOrNull(),
    )
}

private suspend fun surahTrack(
    engine: BayaanEngine,
    repository: BayaanRepository?,
    reciter: FfiCatalogReciter,
    recording: FfiCatalogRewayahStream,
    surah: SurahMeta,
    strings: BayaanStrings,
): AudioTrack? {
    val localPath = repository?.resolveLocalSurahPath(reciter.id, recording.id, surah.id)
    val url = localPath ?: runCatching {
        engine.buildSurahAudioUrl(reciter.id, recording.id, surah.id.toUShort())
    }.getOrNull()
    if (url.isNullOrBlank()) return null
    return AudioTrack(
        id = "${reciter.id}:${recording.id}:${surah.id}",
        source = AudioSourceKind.MAIN,
        title = surahDisplayName(surah, strings.isRtl),
        subtitle = localizedRewayahShortName(recording, engine, strings),
        artist = reciterLocalizedName(reciter, strings.isRtl),
        url = url,
        localPath = localPath,
        artworkUrl = reciter.imageUrl,
        surah = surah.id,
        reciterId = reciter.id,
        rewayahId = recording.id,
    )
}
