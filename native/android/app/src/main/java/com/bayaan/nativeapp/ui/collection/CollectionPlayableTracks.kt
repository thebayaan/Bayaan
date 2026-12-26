package com.bayaan.nativeapp.ui.collection

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiDownloadQueueItem
import com.bayaan.nativeapp.core.findDownloadedSurahFile
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.ui.reciters.resolveUploadRewayahId
import com.bayaan.nativeapp.ui.uploads.UserUpload
import java.io.File

/** The tracks the player gets for downloads, loved surahs and playlist rows. */
internal class CollectionPlayableTracks(
    private val engineProvider: () -> BayaanEngine,
    private val documentsDir: File,
    private val names: CollectionNames,
    private val clockMs: () -> Long,
) {
    fun buildDownloadsPlayAllTracks(): List<AudioTrack> {
        val engine = engineProvider()
        val items = runCatching { engine.buildDownloadsPlayAllQueue(documentsDir.absolutePath) }
            .getOrDefault(emptyList())
        return mapDownloadQueueItemsToAudioTracks(engine, items)
    }

    fun buildDownloadsShuffleTracks(reciterId: String? = null): List<AudioTrack> {
        val engine = engineProvider()
        val items = runCatching {
            engine.buildDownloadsShuffleQueue(
                reciterId = reciterId,
                documentsDir = documentsDir.absolutePath,
                seed = clockMs().toULong(),
            )
        }.getOrDefault(emptyList())
        return mapDownloadQueueItemsToAudioTracks(engine, items)
    }

    fun buildReciterDownloadsPlayAllTracks(reciterId: String): List<AudioTrack> {
        val engine = engineProvider()
        val items = runCatching {
            engine.buildReciterDownloadsPlayAllQueue(reciterId, documentsDir.absolutePath)
        }.getOrDefault(emptyList())
        return mapDownloadQueueItemsToAudioTracks(engine, items)
    }

    fun buildReciterDownloadsTracksFrom(
        reciterId: String,
        surahNumber: Int,
        rewayatId: String,
    ): List<AudioTrack> {
        val engine = engineProvider()
        val items = runCatching {
            engine.buildReciterDownloadsQueueFromTrack(
                reciterId = reciterId,
                surahNumber = surahNumber.toUShort(),
                rewayatId = rewayatId,
                documentsDir = documentsDir.absolutePath,
            )
        }.getOrDefault(emptyList())
        return mapDownloadQueueItemsToAudioTracks(engine, items)
    }

    fun buildAudioTrackForLoved(track: ResolvedLovedTrack): AudioTrack? {
        val engine = engineProvider()
        val uploadId = track.userRecitationId
        if (!uploadId.isNullOrBlank()) {
            // A deleted upload has nothing to play: the catalogue recording is not what was saved.
            val path = playableUploadPath(track.localUploadPath) ?: return null
            return AudioTrack(
                id = UserUpload.trackIdFor(uploadId),
                source = AudioSourceKind.MAIN,
                title = track.uploadTitle ?: track.surahName,
                subtitle = track.rewayahDisplayName.orEmpty(),
                artist = track.reciterDisplayName,
                url = File(path).toURI().toString(),
                localPath = path,
                artworkUrl = track.reciterImageUrl,
                surah = track.uploadSurahNumber,
                reciterId = track.uploadReciterId,
                rewayahId = uploadRewayahId(engine, uploadId) ?: track.rewayatId,
            )
        }
        val rid = track.reciterId ?: return null
        return buildCatalogAudioTrack(
            engine = engine,
            surahNumber = track.surahNumber,
            surahName = track.surahName,
            reciterId = rid,
            reciterName = track.reciterDisplayName,
            reciterImageUrl = track.reciterImageUrl,
            rewayatId = track.rewayatId,
            rewayahLabel = track.rewayahDisplayName,
        )
    }

    fun buildAudioTrackForPlaylistItem(track: ResolvedPlaylistTrack): AudioTrack? {
        val engine = engineProvider()
        val uploadId = track.userRecitationId
        if (!uploadId.isNullOrBlank()) {
            val path = playableUploadPath(track.localUploadPath) ?: return null
            return AudioTrack(
                id = UserUpload.trackIdFor(uploadId),
                source = AudioSourceKind.MAIN,
                title = track.uploadTitle ?: track.surahName,
                subtitle = track.rewayahDisplayName.orEmpty(),
                artist = track.reciterDisplayName,
                url = File(path).toURI().toString(),
                localPath = path,
                artworkUrl = track.reciterImageUrl,
                surah = track.uploadSurahNumber,
                reciterId = track.uploadReciterId,
                rewayahId = uploadRewayahId(engine, uploadId) ?: track.rewayatId,
            )
        }
        return buildCatalogAudioTrack(
            engine = engine,
            surahNumber = track.surahNumber,
            surahName = track.surahName,
            reciterId = track.reciterId,
            reciterName = track.reciterDisplayName,
            reciterImageUrl = track.reciterImageUrl,
            rewayatId = track.rewayatId,
            rewayahLabel = track.rewayahDisplayName,
        )
    }

    /** The reciter's stream an upload is tagged with, which its verse timings are found by; its row holds none. */
    private fun uploadRewayahId(engine: BayaanEngine, uploadId: String): String? = runCatching {
        val upload = engine.getUserUpload(uploadId) ?: return null
        resolveUploadRewayahId(upload, upload.reciterId?.let(engine::getReciter)?.rewayat.orEmpty())
    }.getOrNull()

    private fun playableUploadPath(path: String?): String? =
        path?.takeIf { it.isNotBlank() && File(it).isFile }

    private fun buildCatalogAudioTrack(
        engine: BayaanEngine,
        surahNumber: Int,
        surahName: String,
        reciterId: String,
        reciterName: String,
        reciterImageUrl: String?,
        rewayatId: String?,
        rewayahLabel: String?,
    ): AudioTrack? {
        val localFile = findDownloadedSurahFile(engine, documentsDir, reciterId, rewayatId, surahNumber)
        val remoteUrl = runCatching {
            engine.buildSurahAudioUrl(reciterId, rewayatId, surahNumber.toUShort())
        }.getOrNull()
        // The address stays the stream, so a queue still plays after its download is removed.
        val resolvedUrl = remoteUrl ?: localFile?.toURI()?.toString() ?: return null
        return AudioTrack(
            id = "$reciterId:$surahNumber:${rewayatId.orEmpty()}",
            source = AudioSourceKind.MAIN,
            title = surahName,
            subtitle = rewayahLabel.orEmpty(),
            artist = reciterName,
            url = resolvedUrl,
            localPath = localFile?.absolutePath,
            artworkUrl = reciterImageUrl,
            surah = surahNumber,
            reciterId = reciterId,
            rewayahId = rewayatId,
        )
    }

    private fun mapDownloadQueueItemsToAudioTracks(
        engine: BayaanEngine,
        items: List<FfiDownloadQueueItem>,
    ): List<AudioTrack> {
        val isArabic = names.resolveIsArabic(engine)
        val surahsMap = names.cachedSurahsById
        val customReciters = runCatching { engine.listCustomReciters().associateBy { it.id } }.getOrDefault(emptyMap())
        val canonicalRewayat = names.loadCanonicalRewayat(engine)
        return items.map { item ->
            val surahNum = item.surahNumber.toInt()
            val reciter = runCatching { engine.getReciter(item.reciterId) }.getOrNull()
            val stream = reciter?.rewayat?.firstOrNull { it.id == item.rewayatId }
            val file = File(item.resolvedLocalPath)
            // A download saved without a rewayah holds the reciter's first one.
            val streamId = item.rewayatId.ifBlank { reciter?.rewayat?.firstOrNull()?.id }
            val remoteUrl = runCatching {
                engine.buildSurahAudioUrl(item.reciterId, streamId, item.surahNumber)
            }.getOrNull()
            AudioTrack(
                id = "${item.reciterId}:$surahNum:${item.rewayatId}",
                source = AudioSourceKind.MAIN,
                title = names.surahDisplayName(surahsMap[surahNum], surahNum, isArabic),
                subtitle = names.resolveLocalizedRewayahName(
                    engine = engine,
                    rewayatId = item.rewayatId,
                    fallbackDisplayName = stream?.displayName,
                    canonicalRewayat = canonicalRewayat,
                    isArabic = isArabic,
                ).orEmpty(),
                artist = names.resolveReciterName(engine, item.reciterId, reciter, customReciters, isArabic),
                url = remoteUrl ?: file.toURI().toString(),
                localPath = item.resolvedLocalPath,
                artworkUrl = reciter?.imageUrl,
                surah = surahNum,
                reciterId = item.reciterId,
                rewayahId = item.rewayatId,
            )
        }
    }
}
