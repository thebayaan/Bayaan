package com.bayaan.nativeapp.data.download

import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiTafseerCatalogEntry
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadPlan
import com.bayaan.core.models.DownloadStatus
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor.Companion.REPAIR_PLANNED_FILE
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor.Companion.tafseerEditionIdOf
import java.io.File

internal fun BayaanDownloadExecutor.enqueueTafseerChapters(
    editionId: String,
    surahs: List<Int>,
    title: String,
    wifiOnlyOverride: Boolean? = null,
): List<DownloadStatus> {
    val engine = engineProvider()
    val specs = surahs.flatMap { surah ->
        engine.downloadPlanTafseerChapter(
            editionId = editionId,
            surah = surah.toUShort(),
            docsDir = documentsDir.absolutePath,
        ).specs
    }
    return enqueuePlan(
        plan = DownloadPlan(
            planId = "plan:tafseer:$editionId",
            kind = DownloadKind.TAFSEER_CHAPTER,
            specs = specs,
            totalExpectedBytes = null,
            legacyCleanupPatterns = emptyList(),
        ),
        wifiOnlyOverride = wifiOnlyOverride,
        labelsByTaskId = specs.associate { it.taskId to (title to "Tafseer edition") },
    )
}

internal fun BayaanDownloadExecutor.repairTafseer(entry: FfiTafseerCatalogEntry) {
    val editionId = entry.identifier
    val dir = tafseerChapterDir(editionId)
    val files = chapterFiles(dir)
    if (files.isEmpty()) {
        if (dir.isDirectory && !hasPendingTafseerTasks(editionId)) removeTafseerFiles(editionId)
        return
    }
    val staged = files.filterValues(TafseerChapterPages::isPagesFile)

    if (entry.installState == FfiEditionInstallState.AVAILABLE) {
        if (hasPendingTafseerTasks(editionId)) return
        if (staged.size == TOTAL_SURAHS) {
            importTafseerEdition(editionId, staged)
            onTafseerImported(editionId)
        }
        removeTafseerFiles(editionId)
        return
    }

    // A chapter whose repair failed before is tried again; one in progress is left alone.
    val inProgress = setOf(PendingDownloadState.LIVE, PendingDownloadState.PAUSED)
    if (hasPendingTafseerTasks(editionId, inProgress)) return
    val engine = engineProvider()
    for ((surah, file) in staged) {
        engine.importTafseerChapterPagesJson(
            editionId,
            surah.toUShort(),
            TafseerChapterPages.read(file),
        )
        file.delete()
    }
    val firstPageOnly = files.filter { (surah, file) ->
        surah !in staged && runCatching {
            engine.tafseerChapterNextPage(file.readText(Charsets.UTF_8)) != null
        }.getOrDefault(true)
    }.keys
    // Those versions wrote one file per imported chapter, so no file means no chapter. Once the
    // repair is planned, only the files of chapters it still has to fetch are left.
    val planned = File(dir, REPAIR_PLANNED_FILE)
    val neverFetched = if (
        staged.size == files.size ||
        entry.installState == FfiEditionInstallState.BUNDLED ||
        planned.exists()
    ) {
        emptySet<Int>()
    } else {
        (1..TOTAL_SURAHS).toSet() - files.keys
    }
    val incomplete = (firstPageOnly + neverFetched).sorted()
    if (incomplete.isEmpty()) {
        removeTafseerFiles(editionId)
    } else {
        for (surah in neverFetched) chapterFile(dir, surah).createNewFile()
        planned.createNewFile()
        files.filterKeys { it !in firstPageOnly }.values.forEach { it.delete() }
        enqueueTafseerChapters(
            editionId = editionId,
            surahs = incomplete,
            title = editionDisplayName(editionId, isTafseer = true) ?: "Tafseer $editionId",
        )
    }
}

internal fun BayaanDownloadExecutor.tafseerChapterDir(editionId: String): File {
    val spec = engineProvider()
        .downloadPlanTafseerChapter(editionId, 1u, documentsDir.absolutePath)
        .specs.first()
    return requireNotNull(File(spec.finalPath).parentFile)
}

internal fun BayaanDownloadExecutor.removeTafseerFiles(editionId: String) {
    tafseerChapterDir(editionId).deleteRecursively()
}

/** Rust names the chapter files with three digits, `002.json`. */
internal fun BayaanDownloadExecutor.chapterFile(dir: File, surah: Int): File =
    File(dir, "${surah.toString().padStart(3, '0')}.json")

/** Chapter files by surah number. */
internal fun BayaanDownloadExecutor.chapterFiles(dir: File): Map<Int, File> =
    dir.listFiles().orEmpty()
        .filter { it.isFile && it.extension == "json" }
        .mapNotNull { file ->
            file.nameWithoutExtension.toIntOrNull()
                ?.takeIf { it in 1..TOTAL_SURAHS }
                ?.let { it to file }
        }
        .toMap()

internal fun BayaanDownloadExecutor.stagedChapterFiles(dir: File): Map<Int, File> =
    chapterFiles(dir).filterValues(TafseerChapterPages::isPagesFile)

internal fun BayaanDownloadExecutor.isTafseerInstalled(editionId: String): Boolean =
    engineProvider().listTafseerCatalog(null).any {
        it.identifier == editionId && it.installState != FfiEditionInstallState.AVAILABLE
    }

internal fun BayaanDownloadExecutor.hasPendingTafseerTasks(
    editionId: String,
    states: Set<PendingDownloadState> = PendingDownloadState.entries.toSet(),
): Boolean = _tasks.value.values.any { task ->
    pendingStateOf(task) in states && tafseerEditionIdOf(task) == editionId
}

/**
 * Imports a whole edition, or nothing: a reader falls back to the nearest earlier ayah, so a
 * partly imported edition would show the wrong commentary.
 */
internal fun BayaanDownloadExecutor.importTafseerEdition(
    editionId: String,
    files: Map<Int, File>,
    isCancelled: () -> Boolean = { false },
) {
    val engine = engineProvider()
    runCatching {
        for ((surah, file) in files.toSortedMap()) {
            check(!isCancelled()) { "cancelled" }
            val pages = runCatching { TafseerChapterPages.read(file) }.getOrElse { err ->
                file.delete()
                throw err
            }
            engine.importTafseerChapterPagesJson(editionId, surah.toUShort(), pages)
        }
    }.onFailure {
        runCatching { engine.deleteDownloadedTafseer(editionId) }
    }.getOrThrow()
}

internal fun BayaanDownloadExecutor.onTafseerImported(editionId: String) {
    runCatching {
        engineProvider()
            .downloadPlanTafseerChapter(editionId, 1u, documentsDir.absolutePath)
            .specs.first()
    }.onSuccess { spec -> onFileCommitted?.invoke(spec, spec.finalPath) }
}
