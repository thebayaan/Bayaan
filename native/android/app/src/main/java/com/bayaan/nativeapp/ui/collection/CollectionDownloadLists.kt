package com.bayaan.nativeapp.ui.collection

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiDownloadsListRow
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection

/** Downloaded surahs and running downloads as the screens show them. */
internal class CollectionDownloadLists(
    private val names: CollectionNames,
    private val downloadExecutor: BayaanDownloadExecutor?,
) {
    /** The executor's surah tasks as they are now; null when it holds none. */
    fun liveActiveDownloads(): List<ActiveSurahDownloadTask>? =
        downloadExecutor?.tasks?.value?.takeIf { it.isNotEmpty() }?.let(::activeSurahTasks)

    fun activeSurahTasks(projections: Map<String, DownloadTaskProjection>): List<ActiveSurahDownloadTask> =
        projections.values
            .filter {
                it.kind == DownloadKind.SURAH_AUDIO &&
                    it.state != DownloadState.COMPLETED &&
                    it.state != DownloadState.CANCELLED
            }
            .sortedByDescending { it.updatedAtMs }
            .map { p ->
                val parsed = RustCollectionController.parseSurahTaskId(p.taskId)
                ActiveSurahDownloadTask(
                    taskId = p.taskId,
                    title = p.title,
                    subtitle = p.subtitle,
                    reciterId = parsed?.first,
                    surahNumber = parsed?.second,
                    state = p.state,
                    bytesDone = p.bytesDone,
                    bytesTotal = p.bytesTotal,
                    errorMessage = p.errorMessage,
                    rewayatId = RustCollectionController.parseSurahTaskRewayat(p.taskId),
                )
            }

    fun loadActiveSurahDownloads(
        engine: BayaanEngine,
        surahsMap: Map<Int, FfiSurahMeta>,
        recitersMap: Map<String, FfiCatalogReciter>,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
    ): List<ActiveSurahDownloadTask> {
        liveActiveDownloads()?.let { return it }
        return runCatching { engine.downloadListTasks() }
            .getOrDefault(emptyList())
            .filter {
                it.kind == DownloadKind.SURAH_AUDIO &&
                    it.state != DownloadState.COMPLETED &&
                    it.state != DownloadState.CANCELLED
            }
            .map { st ->
                val parsed = RustCollectionController.parseSurahTaskId(st.taskId)
                val reciterId = parsed?.first
                val surahNum = parsed?.second
                val reciter = reciterId?.let { recitersMap[it] ?: runCatching { engine.getReciter(it) }.getOrNull() }
                val title = if (surahNum != null) {
                    names.surahDisplayName(surahsMap[surahNum], surahNum, isArabic)
                } else {
                    st.taskId
                }
                val subtitle = if (reciterId != null) {
                    names.resolveReciterName(engine, reciterId, reciter, customReciters, isArabic)
                } else {
                    ""
                }
                ActiveSurahDownloadTask(
                    taskId = st.taskId,
                    title = title,
                    subtitle = subtitle,
                    reciterId = reciterId,
                    surahNumber = surahNum,
                    state = st.state,
                    bytesDone = st.bytesDone.toLong(),
                    bytesTotal = st.bytesTotal?.toLong(),
                    errorMessage = st.errorMessage,
                    rewayatId = RustCollectionController.parseSurahTaskRewayat(st.taskId),
                )
            }
    }

    fun resolveDownloadedSurah(
        engine: BayaanEngine,
        dl: FfiDownloadedSurah,
        surahsMap: Map<Int, FfiSurahMeta>,
        recitersMap: Map<String, FfiCatalogReciter>,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
        langCode: FfiLanguageCode,
    ): ResolvedDownloadedSurah {
        val surahId = dl.surahNumber.toInt()
        val reciter = recitersMap[dl.reciterId] ?: runCatching { engine.getReciter(dl.reciterId) }.getOrNull()
        val stream = reciter?.rewayat?.firstOrNull { it.id == dl.rewayatId }
        val canonicalRewayat = names.loadCanonicalRewayat(engine)
        return ResolvedDownloadedSurah(
            reciterId = dl.reciterId,
            reciterDisplayName = names.resolveReciterName(engine, dl.reciterId, reciter, customReciters, isArabic),
            reciterImageUrl = reciter?.imageUrl,
            rewayatId = dl.rewayatId,
            rewayahDisplayName = names.resolveLocalizedRewayahName(
                engine = engine,
                rewayatId = dl.rewayatId,
                fallbackDisplayName = stream?.displayName,
                canonicalRewayat = canonicalRewayat,
                isArabic = isArabic,
            ),
            styleKey = names.styleKeyFor(stream),
            surahNumber = surahId,
            surahName = names.surahDisplayName(surahsMap[surahId], surahId, isArabic),
            localPath = dl.localPath,
            fileSizeBytes = dl.fileSizeBytes.toLong(),
            formattedSize = names.formatSize(engine, dl.fileSizeBytes, langCode),
            downloadedAtMs = dl.downloadedAtMs,
            reciterLookupName = reciter?.name,
        )
    }

    fun downloadedKeys(records: List<FfiDownloadedSurah>): Set<String> =
        records.map { "${it.reciterId}:${it.surahNumber.toInt()}:${it.rewayatId}" }.toSet()

    /**
     * The badge for the download that playback would use: the record of exactly this rewayah, or one
     * without a rewayah, which holds the reciter's first one (`downloadRewayatForPlayback`).
     */
    fun isDownloadedForPlayback(
        keys: Set<String>,
        reciterId: String,
        reciter: FfiCatalogReciter?,
        surah: Int,
        rewayatId: String?,
    ): Boolean {
        val requested = rewayatId?.takeIf { it.isNotBlank() }
        val servedByUnkeyed = requested == null || requested == reciter?.rewayat?.firstOrNull()?.id
        // A merged reciter's row can carry the old id while its records carry the new one.
        return listOfNotNull(reciterId, reciter?.id).any { id ->
            (requested != null && "$id:$surah:$requested" in keys) ||
                (servedByUnkeyed && "$id:$surah:" in keys)
        }
    }

    fun groupedRows(
        engine: BayaanEngine,
        surahsMap: Map<Int, FfiSurahMeta>,
        recitersMap: Map<String, FfiCatalogReciter>,
        customReciters: Map<String, FfiCustomReciter>,
        isArabic: Boolean,
        langCode: FfiLanguageCode,
    ): List<ResolvedDownloadsRow> =
        runCatching { engine.groupDownloadsForView() }.getOrDefault(emptyList()).map { row ->
            when (row) {
                is FfiDownloadsListRow.SingleTrack -> ResolvedDownloadsRow.SingleTrack(
                    track = resolveDownloadedSurah(
                        engine, row.download, surahsMap, recitersMap, customReciters, isArabic, langCode,
                    ),
                )
                is FfiDownloadsListRow.ReciterGroup -> {
                    val g = row.group
                    val reciter = recitersMap[g.reciterId] ?: runCatching { engine.getReciter(g.reciterId) }.getOrNull()
                    ResolvedDownloadsRow.ReciterGroup(
                        reciterId = g.reciterId,
                        reciterDisplayName = names.resolveReciterName(engine, g.reciterId, reciter, customReciters, isArabic),
                        reciterImageUrl = reciter?.imageUrl,
                        downloadCount = g.downloadCount.toInt(),
                        totalSizeBytes = g.totalSizeBytes.toLong(),
                        formattedTotalSize = names.formatSize(engine, g.totalSizeBytes, langCode),
                        downloads = g.downloads.map { dl ->
                            resolveDownloadedSurah(engine, dl, surahsMap, recitersMap, customReciters, isArabic, langCode)
                        },
                        reciterLookupName = reciter?.name,
                    )
                }
            }
        }
}

/** The download that playback would use, by the rule of [CollectionDownloadLists.isDownloadedForPlayback]. */
internal fun downloadForPlayback(
    records: List<FfiDownloadedSurah>,
    reciter: FfiCatalogReciter,
    surah: Int,
    rewayatId: String,
): FfiDownloadedSurah? {
    val ofSurah = records.filter { it.surahNumber.toInt() == surah }
    return ofSurah.firstOrNull { it.rewayatId == rewayatId }
        ?: ofSurah.firstOrNull { it.rewayatId.isBlank() }
            ?.takeIf { reciter.rewayat.firstOrNull()?.id == rewayatId }
}
