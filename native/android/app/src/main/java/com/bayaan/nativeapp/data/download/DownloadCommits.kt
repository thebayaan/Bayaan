package com.bayaan.nativeapp.data.download

import android.util.Log
import com.bayaan.core.models.DownloadCommitAction
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor.Companion.TAG
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor.Companion.parseMetadataInt
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor.Companion.parseMetadataString
import java.io.File

/**
 * Moves the staged file into place through Rust. An error leaves the Rust task in `Verifying`,
 * or `Completed` without a download record; calling again repeats exactly the missing step.
 */
internal fun BayaanDownloadExecutor.commitStaged(
    taskId: String,
    spec: DownloadSpec?,
    headerExpectedBytes: Long?,
    notifyCommitted: Boolean = true,
): DownloadCommitAction {
    fun commit(): DownloadCommitAction = engineProvider().downloadOnCompleted(
        taskId = taskId,
        headerExpectedBytes = headerExpectedBytes?.takeIf { it > 0L }?.toULong(),
    )
    val action = runCatching { commit() }.recoverCatching { commit() }.getOrElse { err ->
        val reason = err.message ?: err::class.simpleName.orEmpty()
        Log.e(TAG, "Could not commit download '$taskId'", err)
        failTask(taskId, spec, "commit_failed", reason)
        spec?.let {
            File(it.partPath).delete()
            File(it.finalPath).delete()
        }
        return DownloadCommitAction.DeleteCorruptAndFail(
            partPath = spec?.partPath.orEmpty(),
            reason = reason,
        )
    }
    refreshFromRust()
    val finalPath = when (action) {
        is DownloadCommitAction.CommitAtomicRename -> action.finalPath
        is DownloadCommitAction.AlreadyComplete -> action.finalPath
        is DownloadCommitAction.DeleteCorruptAndFail -> null
    }
    if (notifyCommitted && finalPath != null && spec != null) {
        onFileCommitted?.invoke(spec, finalPath)
    }
    return action
}

/**
 * Puts a translation or tafseer chapter into SQLite before its Rust task becomes `Completed`,
 * since a completed task can no longer fail. SQLite then holds the only copy that is needed.
 */
internal fun BayaanDownloadExecutor.importThenCommit(
    spec: DownloadSpec,
    headerExpectedBytes: Long?,
): DownloadCommitAction {
    val imported = runCatching { importStagedText(spec) }.getOrElse { err ->
        val reason = "Failed to import '${spec.taskId}': ${err.message ?: err::class.simpleName}"
        Log.e(TAG, reason, err)
        failTask(spec.taskId, spec, "import_failed", reason)
        File(spec.partPath).delete()
        return DownloadCommitAction.DeleteCorruptAndFail(partPath = spec.partPath, reason = reason)
    }
    val action = commitStaged(
        taskId = spec.taskId,
        spec = spec,
        headerExpectedBytes = headerExpectedBytes,
        notifyCommitted = false,
    )
    if (imported == StagedImport.WAITING_FOR_OTHER_CHAPTERS) return action
    if (action is DownloadCommitAction.DeleteCorruptAndFail) {
        // Cancelled during the import: the user no longer wants what was just stored.
        val editionId = parseMetadataString(spec.metadataJson, "edition_id").orEmpty()
        runCatching {
            when (imported) {
                StagedImport.TRANSLATION -> engineProvider().deleteDownloadedTranslation(editionId)
                StagedImport.WHOLE_TAFSEER -> engineProvider().deleteDownloadedTafseer(editionId)
                else -> Unit
            }
        }
        return action
    }
    val finalFile = File(spec.finalPath)
    if (imported == StagedImport.WHOLE_TAFSEER) {
        finalFile.parentFile?.deleteRecursively()
    } else {
        finalFile.delete()
    }
    onFileCommitted?.invoke(spec, spec.finalPath)
    return action
}

private enum class StagedImport {
    TRANSLATION,
    TAFSEER_CHAPTER,
    WHOLE_TAFSEER,
    WAITING_FOR_OTHER_CHAPTERS,
}

private fun BayaanDownloadExecutor.importStagedText(spec: DownloadSpec): StagedImport {
    val engine = engineProvider()
    val staged = File(spec.partPath)
    val editionId = requireNotNull(
        parseMetadataString(spec.metadataJson, "edition_id")?.takeIf { it.isNotBlank() },
    ) { "missing edition_id" }
    if (spec.kind == DownloadKind.TRANSLATION) {
        engine.importTranslationJson(editionId, staged.readText(Charsets.UTF_8))
        return StagedImport.TRANSLATION
    }

    val surah = requireNotNull(parseMetadataInt(spec.metadataJson, "surah")) { "missing surah" }
    val pages = TafseerChapterPages.read(staged)
    val dir = requireNotNull(File(spec.finalPath).parentFile)
    val waiting = stagedChapterFiles(dir) - surah
    if (isTafseerInstalled(editionId)) {
        engine.importTafseerChapterPagesJson(editionId, surah.toUShort(), pages)
        // Left behind when the process died in the middle of importing the whole edition.
        for ((waitingSurah, file) in waiting) {
            engine.importTafseerChapterPagesJson(
                editionId,
                waitingSurah.toUShort(),
                TafseerChapterPages.read(file),
            )
            file.delete()
        }
        return StagedImport.TAFSEER_CHAPTER
    }
    val chapters = waiting + (surah to staged)
    if (chapters.size < TOTAL_SURAHS) return StagedImport.WAITING_FOR_OTHER_CHAPTERS
    importTafseerEdition(
        editionId = editionId,
        files = chapters,
        isCancelled = { !specsByTaskId.containsKey(spec.taskId) },
    )
    return StagedImport.WHOLE_TAFSEER
}
