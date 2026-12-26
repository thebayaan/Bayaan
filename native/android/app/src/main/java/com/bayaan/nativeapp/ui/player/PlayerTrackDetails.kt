package com.bayaan.nativeapp.ui.player

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.State
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.reciters.localizedRecitationStyle
import com.bayaan.nativeapp.ui.reciters.localizedRewayahShortName
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.reciters.resolveUploadRewayahId
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.uploads.UploadRecordingType
import com.bayaan.nativeapp.ui.uploads.UploadType
import com.bayaan.nativeapp.ui.uploads.UserUpload
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Id of the user's own recording a queue track plays (`upload-<id>`, or the older `upload:<id>`), or null. */
internal fun uploadIdOf(trackId: String?): String? =
    sequenceOf("upload-", "upload:")
        .firstOrNull { trackId.orEmpty().startsWith(it) }
        ?.let { trackId.orEmpty().removePrefix(it) }
        ?.takeIf { it.isNotBlank() }

/** What the catalogue, or the uploads library, knows about a track. */
@Immutable
internal data class PlayerTrackDetails(
    val trackId: String,
    val reciter: FfiCatalogReciter? = null,
    val recording: FfiCatalogRewayahStream? = null,
    val upload: UserUpload? = null,
    /** The user's own reciter that [upload] is tagged with. */
    val customReciter: FfiCustomReciter? = null,
    /** What [upload] is queued with: the id of its [recording], or the name of its rewayah when there is none. */
    val uploadRewayahId: String? = null,
)

internal fun loadTrackDetails(engine: BayaanEngine, track: AudioTrack): PlayerTrackDetails {
    val upload = uploadIdOf(track.id)?.let { runCatching { engine.getUserUpload(it) }.getOrNull() }
    val reciterId = if (upload != null) upload.reciterId else track.reciterId
    val reciter = reciterId?.takeIf { it.isNotBlank() }?.let { runCatching { engine.getReciter(it) }.getOrNull() }
    val rewayat = reciter?.rewayat.orEmpty()
    val rewayahId = if (upload != null) resolveUploadRewayahId(upload, rewayat) else track.rewayahId
    return PlayerTrackDetails(
        trackId = track.id,
        reciter = reciter,
        recording = rewayat.firstOrNull { it.id == rewayahId },
        upload = upload?.let(UserUpload::fromFfi),
        customReciter = upload?.customReciterId?.let { id ->
            runCatching { engine.listCustomReciters() }.getOrDefault(emptyList()).firstOrNull { it.id == id }
        },
        uploadRewayahId = rewayahId.takeIf { upload != null },
    )
}

/** Details of [track], or null until they are read; those of an own recording follow its tags. */
@Composable
internal fun rememberTrackDetails(track: AudioTrack?): PlayerTrackDetails? {
    val engine = currentPlayerEngine()
    val revision = rememberUserDataRevision(LocalBayaanRepository.current, FfiUserDataDomain.UPLOADS)
    val loaded: State<PlayerTrackDetails?> = produceState<PlayerTrackDetails?>(
        null, engine, track?.id, track?.reciterId, track?.rewayahId, revision,
    ) {
        value = if (engine == null || track == null) {
            null
        } else {
            withContext(Dispatchers.IO) { loadTrackDetails(engine, track) }
        }
    }
    return loaded.value?.takeIf { it.trackId == track?.id }
}

/** [track] as the player shows it: an own recording with its tags as they are now, not as it was queued with. */
internal fun shownTrack(track: AudioTrack, details: PlayerTrackDetails?): AudioTrack {
    val upload = details?.upload ?: return track
    val tagged = track.copy(
        title = upload.displayTitle(upload.surahNumber?.let { RustQuranMetadata.surahById(it)?.name }),
        surah = upload.surahNumber,
        rewayahId = details.uploadRewayahId,
    )
    if (upload.effectiveReciterKey == track.reciterId) return tagged
    return tagged.copy(
        reciterId = upload.effectiveReciterKey,
        artist = details.reciter?.name ?: details.customReciter?.name.orEmpty(),
        artworkUrl = details.reciter?.imageUrl ?: details.customReciter?.imageUri,
    )
}

/** Title, reciter and tags of a track in the app language, whatever language it was queued in. */
@Immutable
internal data class PlayerTrackText(
    val title: String,
    val numberedTitle: String,
    val artist: String,
    val tags: List<String>,
)

internal fun playerTrackText(
    track: AudioTrack,
    details: PlayerTrackDetails?,
    strings: BayaanStrings,
    engine: BayaanEngine?,
): PlayerTrackText {
    val isUpload = uploadIdOf(track.id) != null
    val surah = shownTrack(track, details).surah
        ?.takeIf { track.source != AudioSourceKind.ADHKAR }
        ?.let(RustQuranMetadata::surahById)
    val upload = details?.upload
    val surahName = surah?.let { surahDisplayName(it, strings.isRtl) }
    val title = if (isUpload) upload?.displayTitle(surahName) ?: track.title else surahName ?: track.title
    val tags = when {
        isUpload && upload != null -> uploadTags(upload, strings)
        details?.recording != null -> listOf(localizedRewayahShortName(details.recording, engine, strings))
        else -> listOf(track.subtitle)
    }
    return PlayerTrackText(
        title = title,
        numberedTitle = if (surah != null) "${strings.formatNumber(surah.id)}. $title" else title,
        artist = details?.reciter?.let { reciterLocalizedName(it, strings.isRtl) }
            ?: details?.customReciter?.name
            ?: if (upload != null) strings.get("home:home.myRecitations", fallback = "My Recitations") else track.artist,
        tags = tags.filter { it.isNotBlank() },
    )
}

@Composable
internal fun rememberPlayerTrackText(
    track: AudioTrack,
    details: PlayerTrackDetails?,
    strings: BayaanStrings,
): PlayerTrackText {
    val engine = currentPlayerEngine()
    return remember(track, details, strings, engine) { playerTrackText(track, details, strings, engine) }
}

private fun uploadTags(upload: UserUpload, strings: BayaanStrings): List<String> = buildList {
    upload.startVerse?.let { start ->
        val from = strings.formatNumber(start)
        add(
            upload.endVerse?.let { "$from-${strings.formatNumber(it)}" }
                ?: strings.format("player:queue.verseShort", mapOf("verse" to from), fallback = "v$from"),
        )
    }
    when (upload.recordingType) {
        UploadRecordingType.SALAH -> add(strings.get("player:uploads.recordingType.salah", fallback = "Salah"))
        UploadRecordingType.STUDIO -> add(strings.get("player:uploads.recordingType.studio", fallback = "Studio"))
        null -> Unit
    }
    if (upload.uploadType == UploadType.OTHER) upload.category?.let { add(strings.get(it.sheetLabelKey)) }
}

private val TRAILING_NUMBER = Regex("""\d+$""")

/** `"Hafs • Mojawwad"`: a reciter can have two recordings of one rewayah that only the style tells apart. */
internal fun recordingLabel(
    recording: FfiCatalogRewayahStream,
    engine: BayaanEngine?,
    strings: BayaanStrings,
): String {
    val rewayah = localizedRewayahShortName(recording, engine, strings)
    val raw = recording.rawStyle.trim()
    val number = TRAILING_NUMBER.find(raw)?.value
    val base = raw.removeSuffix(number.orEmpty()).trim()
    val style = localizedRecitationStyle(recording.style, base, strings) ?: base
    return when {
        style.isBlank() -> rewayah
        number == null -> "$rewayah \u2022 $style"
        else -> "$rewayah \u2022 $style ${number.toIntOrNull()?.let(strings::formatNumber) ?: number}"
    }
}

/**
 * English name of a reciter, which the bundled portraits are filed under. A track queued in Arabic
 * carries only the Arabic name.
 */
@Composable
internal fun rememberPortraitName(reciterId: String?, artist: String?): String? {
    val engine = currentPlayerEngine()
    return produceState(artist, engine, reciterId, artist) {
        value = artist
        if (engine == null) return@produceState
        val name = withContext(Dispatchers.IO) {
            runCatching {
                when {
                    !reciterId.isNullOrBlank() -> engine.getReciter(reciterId)?.name
                    !artist.isNullOrBlank() && artist.none { it in 'A'..'z' } ->
                        engine.listRecitersSortedByName(arabic = true).firstOrNull { it.nameArabic == artist }?.name
                    else -> null
                }
            }.getOrNull()
        }
        if (name != null) value = name
    }.value
}

/**
 * Where [unitKey], a verse in the numbering of [rewayah], starts in the recording [rewayatId]
 * (`getPlayFromUnitTarget`). Null when the timings are numbered as Hafs: they only know the Hafs verse
 * around it. The timings are read in [rewayah] here because the ones the player holds name their verses in
 * the mushaf's rewayah, where "1:7" can be another verse.
 */
internal suspend fun BayaanRepository.rewayahVerseStartMs(
    rewayatId: String,
    surah: Int,
    unitKey: String,
    rewayah: RewayahId,
): Long? {
    val timings = try {
        timingResolveLocalSurahNumbering(rewayatId, surah, null, rewayah)
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        null
    }
    return timings
        ?.takeIf { it.mode == FfiTimingNumberingMode.RIWAYAH }
        ?.entries
        ?.firstOrNull { unitKey in it.unitKeys }
        ?.timestampFromMs
        ?.toLong()
}
