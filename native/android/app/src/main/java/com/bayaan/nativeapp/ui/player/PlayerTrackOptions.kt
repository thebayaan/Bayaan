package com.bayaan.nativeapp.ui.player

import android.content.Context
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.fromHtml
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.shareRecitationUrl
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanGroupedCard
import com.bayaan.nativeapp.ui.components.BayaanHairlineDivider
import com.bayaan.nativeapp.ui.components.DividerInsetPastIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.player.sheets.PlayerModalSheet
import com.bayaan.nativeapp.ui.reciters.matchesSurahDownloadTask
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.resolveDownloadExecutor
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.surahs.surahMeaningOrNull
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.withContext
import org.json.JSONObject

/** Rows of the player's options, in `playerOptions.tsx` order; the last two exist on Android only. */
internal enum class PlayerOption(val id: String) {
    EDIT_DETAILS("edit"),
    DOWNLOAD("download"),
    ADD_TO_COLLECTION("collection"),
    LOVE("love"),
    SHARE("share"),
    GO_TO_RECITER("reciter"),
    ABOUT_SURAH("info"),
    OPEN_MUSHAF("open_mushaf"),
    REPEAT("repeat_studio"),
}

/** Which options [track] has; empty when it is neither a surah nor an upload. */
internal fun playerOptionsFor(track: AudioTrack?, canOpenReciter: Boolean): List<PlayerOption> {
    if (track == null || track.source == AudioSourceKind.ADHKAR) return emptyList()
    val isUpload = uploadIdOf(track.id) != null
    val hasSurah = track.surah != null
    val hasReciter = !track.reciterId.isNullOrBlank()
    return buildList {
        if (isUpload) add(PlayerOption.EDIT_DETAILS)
        if (!isUpload && hasSurah && hasReciter) add(PlayerOption.DOWNLOAD)
        if (hasSurah && hasReciter) {
            add(PlayerOption.ADD_TO_COLLECTION)
            add(PlayerOption.LOVE)
        }
        if (!isUpload && hasSurah && hasReciter && !track.rewayahId.isNullOrBlank()) add(PlayerOption.SHARE)
        if (hasReciter && canOpenReciter) add(PlayerOption.GO_TO_RECITER)
        if (hasSurah) {
            add(PlayerOption.ABOUT_SURAH)
            add(PlayerOption.OPEN_MUSHAF)
            add(PlayerOption.REPEAT)
        }
    }
}

@Immutable
internal data class TrackDownload(
    val isDownloaded: Boolean = false,
    /** 0..1 while the surah downloads, else null. */
    val progress: Float? = null,
    val hasFailed: Boolean = false,
)

/** Whether the recording of [track] is on the device, kept current while it downloads. */
@Composable
internal fun rememberTrackDownload(repository: BayaanRepository?, track: AudioTrack?): TrackDownload {
    val context = LocalContext.current
    val engine = currentPlayerEngine()
    val executor = remember(context) { resolveDownloadExecutor(context, null) }
    val noTasks = remember { MutableStateFlow<Map<String, DownloadTaskProjection>>(emptyMap()) }
    val tasks by (executor?.tasks ?: noTasks).collectAsStateWithLifecycle()
    val reciterId = track?.reciterId?.takeIf { it.isNotBlank() }
    val surah = track?.surah
    val rewayatId = track?.rewayahId.orEmpty()
    val task = if (reciterId == null || surah == null) {
        null
    } else {
        tasks.values.firstOrNull { matchesSurahDownloadTask(it, reciterId, rewayatId, surah) }
    }
    val revision = rememberUserDataRevision(repository, FfiUserDataDomain.DOWNLOADS)
    val isDownloaded by produceState(false, engine, reciterId, rewayatId, surah, task?.state, revision) {
        value = engine != null && reciterId != null && surah != null && withContext(Dispatchers.IO) {
            runCatching {
                // A download of the old app can have no recitation: it is the reciter's first one.
                val isFirst by lazy { engine.getReciter(reciterId)?.rewayat?.firstOrNull()?.id == rewayatId }
                engine.downloadsForReciterSorted(reciterId).any {
                    it.surahNumber.toInt() == surah && (
                        rewayatId.isEmpty() || it.rewayatId == rewayatId || (it.rewayatId.isEmpty() && isFirst)
                        )
                }
            }.getOrDefault(false)
        }
    }
    return TrackDownload(
        isDownloaded = isDownloaded,
        progress = task?.takeIf { it.isActive && !it.waitsInBatch }?.progress,
        hasFailed = task?.state == DownloadState.FAILED,
    )
}

/** Grows by one each time the user's [domain] data changes. */
@Composable
internal fun rememberUserDataRevision(repository: BayaanRepository?, domain: FfiUserDataDomain): Int {
    var revision by remember(repository, domain) { mutableIntStateOf(0) }
    LaunchedEffect(repository, domain) {
        repository?.engineEvents?.collect { event ->
            if (event is FfiEngineEvent.UserDataChanged && domain in event.domains) revision += 1
        }
    }
    return revision
}

internal fun playerOptionTitle(
    option: PlayerOption,
    strings: BayaanStrings,
    download: TrackDownload,
    isLoved: Boolean,
): String = when (option) {
    PlayerOption.EDIT_DETAILS -> strings.get("sheets:options.editDetails", fallback = "Edit Details")
    PlayerOption.DOWNLOAD -> when {
        download.progress != null -> {
            val percent = strings.formatNumber((download.progress * 100f).roundToInt())
            strings.format(
                "sheets:options.downloading",
                mapOf("percent" to percent),
                fallback = "Downloading $percent%",
            )
        }
        download.isDownloaded -> strings.get("sheets:options.downloaded", fallback = "Downloaded")
        else -> strings.get("common:actions.download", fallback = "Download")
    }
    PlayerOption.ADD_TO_COLLECTION ->
        strings.get("sheets:options.addToCollection", fallback = "Add to Collection")
    PlayerOption.LOVE -> if (isLoved) {
        strings.get("sheets:options.removeFromLoved", fallback = "Remove from Loved")
    } else {
        strings.get("sheets:options.addToLoved", fallback = "Add to Loved")
    }
    PlayerOption.SHARE -> strings.get("common:actions.share", fallback = "Share")
    PlayerOption.GO_TO_RECITER -> strings.get("sheets:options.goToReciter", fallback = "Go to Reciter")
    PlayerOption.ABOUT_SURAH -> strings.get("sheets:options.learnAboutSurah", fallback = "Learn About Surah")
    PlayerOption.OPEN_MUSHAF -> strings.get("sheets:whichAyah.openMushaf", fallback = "Open in mushaf")
    PlayerOption.REPEAT -> strings.get("sheets:repeat.title", fallback = "Repeat Settings")
}

/** The player's options on phones (`PlayerOptionsSheet.tsx`); tablets show the same rows in a menu. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PlayerOptionsSheet(
    title: String,
    subtitle: String,
    options: List<PlayerOption>,
    download: TrackDownload,
    isLoved: Boolean,
    onSelect: (PlayerOption) -> Unit,
    onDismiss: () -> Unit,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    PlayerModalSheet(
        onDismiss = onDismiss,
        title = title,
        subtitle = subtitle,
        showHeaderDivider = false,
        bottomPadding = 28.dp,
    ) {
        Column(modifier = Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
            BayaanGroupedCard(horizontalMargin = 0.dp) {
                options.forEachIndexed { index, option ->
                    if (index > 0) BayaanHairlineDivider(startInset = DividerInsetPastIcon)
                    val isInert = option == PlayerOption.DOWNLOAD &&
                        (download.isDownloaded || download.progress != null)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 50.dp)
                            .clickable(enabled = !isInert, role = Role.Button) { onSelect(option) }
                            .testTag("player_option_${option.id}")
                            .padding(horizontal = 16.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(16.dp),
                    ) {
                        Box(modifier = Modifier.size(21.dp), contentAlignment = Alignment.Center) {
                            PlayerOptionIcon(option, download, isLoved)
                        }
                        Text(
                            text = playerOptionTitle(option, strings, download, isLoved),
                            style = Bayaan.type.style(15f, FontWeight.SemiBold),
                            color = colors.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun PlayerOptionIcon(option: PlayerOption, download: TrackDownload, isLoved: Boolean) {
    val colors = Bayaan.colors
    val size = Modifier.size(20.dp)
    val progress = download.progress
    if (option == PlayerOption.DOWNLOAD && progress != null) {
        CircularProgressIndicator(
            progress = { progress },
            modifier = size,
            color = colors.text,
            trackColor = colors.text(0.15f),
            strokeWidth = 2.5.dp,
        )
        return
    }
    val vector = when (option) {
        PlayerOption.GO_TO_RECITER -> ProfileIconVector
        PlayerOption.ABOUT_SURAH -> Icons.Outlined.Info
        else -> null
    }
    if (vector != null) {
        Icon(imageVector = vector, contentDescription = null, tint = colors.text, modifier = size)
        return
    }
    BayaanIconImage(
        icon = when (option) {
            PlayerOption.EDIT_DETAILS -> BayaanIcon.Settings
            PlayerOption.DOWNLOAD -> if (download.isDownloaded) BayaanIcon.Check else BayaanIcon.Download
            PlayerOption.ADD_TO_COLLECTION -> BayaanIcon.Plus
            PlayerOption.LOVE -> BayaanIcon.Heart
            PlayerOption.SHARE -> BayaanIcon.Share
            PlayerOption.REPEAT -> BayaanIcon.Repeat
            else -> BayaanIcon.Quran
        },
        contentDescription = null,
        tint = colors.text,
        filled = option == PlayerOption.LOVE && isLoved,
        modifier = size,
    )
}

/** Shares the link of the playing recording at the current second (`handleShare`). */
internal fun shareRecording(
    context: Context,
    strings: BayaanStrings,
    track: AudioTrack,
    details: PlayerTrackDetails?,
    positionMs: Long,
) {
    val slug = details?.reciter?.slug?.takeIf { it.isNotBlank() } ?: return
    val recording = details.recording ?: return
    val surah = track.surah ?: return
    val url = runCatching {
        shareRecitationUrl(
            reciterSlug = slug,
            surahNum = surah.toUShort(),
            rewayahId = recording.id,
            timestampSec = (positionMs / 1000L).takeIf { it > 0L }?.toULong(),
        )
    }.getOrNull() ?: return
    val number = strings.formatNumber(surah)
    val text = strings.format(
        "sheets:options.shareListen",
        mapOf("surah" to number, "appName" to "Bayaan"),
        fallback = "Listen to Surah $number on Bayaan",
    )
    launchSystemShareText(context, "$text\n$url")
}

private val LINK_TAG = Regex("""</?a\b[^>]*>""")

/** The bundled introduction of [surahId] as HTML. Its links go to pages of another site, so they are dropped. */
private fun loadSurahInfo(context: Context, surahId: Int): String? = runCatching {
    val json = runCatching {
        context.assets.open("data/surahInfo.json").bufferedReader().use { it.readText() }
    }.getOrElse { File(context.filesDir, "bayaan_data/data/surahInfo.json").readText() }
    JSONObject(json).getJSONObject(surahId.toString()).getString("text").replace(LINK_TAG, "")
}.getOrNull()

/** "About Al-Baqarah", opened from the options. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AboutSurahSheet(surah: SurahMeta, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val type = Bayaan.type
    val name = surahDisplayName(surah, strings.isRtl)
    val html by produceState<String?>(null, context, surah.id) {
        value = withContext(Dispatchers.IO) { loadSurahInfo(context, surah.id) }
    }
    val text = remember(html) { html?.let { AnnotatedString.fromHtml(it) } }
    PlayerModalSheet(
        onDismiss = onDismiss,
        title = strings.format("sheets:options.aboutSurah", mapOf("surah" to name), fallback = "About $name"),
        subtitle = surahMeaningOrNull(surah, strings.isRtl),
        bottomPadding = 0.dp,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .testTag("player_about_surah"),
        ) {
            Spacer(Modifier.height(16.dp))
            if (text != null) {
                // The introductions are in English in every app language.
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Text(
                        text = text,
                        style = type.style(16f, FontWeight.Normal, lineHeight = 24f),
                        color = colors.text,
                        textAlign = TextAlign.Start,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
            Spacer(Modifier.height(40.dp))
        }
    }
}
