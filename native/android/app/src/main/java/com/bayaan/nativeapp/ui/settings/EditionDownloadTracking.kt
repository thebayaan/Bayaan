package com.bayaan.nativeapp.ui.settings

import android.content.Context
import android.net.ConnectivityManager
import com.bayaan.core.ffi.FfiTafseerCatalogEntry
import java.util.WeakHashMap
import kotlin.math.roundToInt

// Following the downloads of the two catalogues: their task ids, their progress and their failures.

/**
 * The [DownloadTask] ids Rust/Android downloads emit for a catalog edition:
 * `translation:<safe_id>`, `tafseer_group:<editionId>`, or the raw identifier.
 */
private fun editionTaskIds(identifier: String, isTafseer: Boolean): List<String> {
    val prefix = if (isTafseer) "tafseer_group:" else "translation:"
    val safeId = identifier.replace(Regex("[^A-Za-z0-9._-]"), "_")
    return listOf("$prefix$identifier", "$prefix$safeId", identifier)
}

/** Whether one of the [activeTaskIds] belongs to the edition. */
internal fun isEditionDownloading(
    identifier: String,
    isTafseer: Boolean,
    activeTaskIds: Set<String>,
): Boolean = editionTaskIds(identifier, isTafseer).any { it in activeTaskIds }

/** The download task of the edition, or `null` when none is listed. */
internal fun editionTask(
    identifier: String,
    isTafseer: Boolean,
    tasks: List<DownloadTask>,
): DownloadTask? = editionTaskIds(identifier, isTafseer)
    .firstNotNullOfOrNull { id -> tasks.firstOrNull { it.id == id } }

/** Whole percent of the edition's download; 0 until a task reports a size, or after a failure. */
internal fun editionProgressPercent(
    identifier: String,
    isTafseer: Boolean,
    tasks: List<DownloadTask>,
): Int {
    val task = editionTask(identifier, isTafseer, tasks)
    // A failed task is left from an earlier attempt, not what this request has reached.
    if (task == null || task.state == DownloadState.FAILED) return 0
    val fraction = (if (isTafseer) finishedChapterFraction(task) else null) ?: task.progress
    return (fraction * 100).roundToInt()
}

/**
 * A tafsir counts whole chapters, as RN does, from the group's "done/total" subtitle. Its byte total
 * is an estimate that swings while the long surahs are still arriving.
 */
private fun finishedChapterFraction(task: DownloadTask): Float? {
    val done = task.subtitle.substringBefore('/').toIntOrNull() ?: return null
    val total = task.subtitle.substringAfter('/', "").toIntOrNull()?.takeIf { it > 0 } ?: return null
    return (done.toFloat() / total).coerceIn(0f, 1f)
}

/** Tafaseer with a download that has not finished: running, waiting, paused or failed. */
internal fun incompleteTafseerIds(identifiers: List<String>, tasks: List<DownloadTask>): Set<String> =
    identifiers.filter { id ->
        val task = editionTask(id, isTafseer = true, tasks = tasks)
        task != null && task.state != DownloadState.COMPLETED
    }.toSet()

/** The order in which the next tafseer is picked after a delete: latest download first, as the RN app lists them. */
internal fun tafseerIdsNewestFirst(installed: List<FfiTafseerCatalogEntry>): List<String> =
    installed.sortedByDescending { it.downloadedAtMs ?: Long.MIN_VALUE }.map { it.identifier }

/** An edition whose download was started on this page. */
internal data class RequestedEdition(val identifier: String, val isTafseer: Boolean)

/** [requested] maps an edition to whether its task has been seen underway. */
internal data class RequestedDownloads(
    val requested: Map<RequestedEdition, Boolean>,
    val failed: RequestedEdition?,
)

/**
 * Follows the downloads started on this page. A task that is still `FAILED` from an earlier attempt
 * is not reported: only one that fails after it was seen underway.
 */
internal fun trackRequestedDownloads(
    requested: Map<RequestedEdition, Boolean>,
    tasks: List<DownloadTask>,
    installedIds: Set<String>,
): RequestedDownloads {
    val next = mutableMapOf<RequestedEdition, Boolean>()
    var failed: RequestedEdition? = null
    requested.forEach { (edition, seenUnderway) ->
        val task = editionTask(edition.identifier, edition.isTafseer, tasks)
        when {
            // No task yet; or it was cancelled, or everything was already on disk.
            task == null -> if (!seenUnderway && edition.identifier !in installedIds) next[edition] = false
            task.state == DownloadState.COMPLETED -> Unit
            // Still paused right after the tap: the request is about to resume it.
            task.state == DownloadState.PAUSED && !seenUnderway -> next[edition] = false
            task.state != DownloadState.FAILED -> next[edition] = true
            seenUnderway -> failed = edition
            else -> next[edition] = false
        }
    }
    return RequestedDownloads(next, failed)
}

/** How long a tapped download may stay without a task before its spinner is taken away. */
internal const val DOWNLOAD_ANSWER_TIMEOUT_MS = 10_000L

/** The requests the page is still following, for as long as the process and [DownloadsController] live. */
internal object RequestedDownloadMemory {
    private val requests = WeakHashMap<DownloadsController, Map<RequestedEdition, Boolean>>()

    operator fun get(controller: DownloadsController): Map<RequestedEdition, Boolean> =
        requests[controller].orEmpty()

    operator fun set(controller: DownloadsController, requested: Map<RequestedEdition, Boolean>) {
        requests[controller] = requested
    }
}

/**
 * The [remembered] requests as a reopened page follows them: one that has a task by now was taken
 * up, so that a failure that happened meanwhile is reported.
 */
internal fun restoreRequestedDownloads(
    remembered: Map<RequestedEdition, Boolean>,
    tasks: List<DownloadTask>,
): Map<RequestedEdition, Boolean> = remembered.mapValues { (edition, seenUnderway) ->
    seenUnderway || editionTask(edition.identifier, edition.isTafseer, tasks) != null
}

/** The active translations once [deletedId] is gone; [fallbackId] only when none would be left. */
internal fun activeTranslationsAfterDelete(
    current: List<String>,
    deletedId: String,
    fallbackId: String,
): List<String> =
    if (deletedId !in current) current
    else current.filterNot { it == deletedId }.ifEmpty { listOf(fallbackId) }

/** A missing connectivity service counts as online, so the download is still tried. */
internal fun isNetworkAvailable(context: Context): Boolean {
    val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return true
    return runCatching { connectivity.activeNetwork != null }.getOrDefault(true)
}

/**
 * Normalizes catalog language strings (`"Arabic"`, `"English"`, `"Urdu"`, `"ar"`, `"en"`, etc.)
 * into canonical ISO-639 codes matching `develop-ref/components/screens/TranslationsContent.tsx:119-160`.
 */
internal fun normalizeEditionLanguageCode(raw: String): String {
    val trimmed = raw.trim().lowercase()
    if (trimmed.length in 2..3 && trimmed.all { it in 'a'..'z' }) return trimmed
    return EDITION_LANGUAGE_NAME_TO_ISO[trimmed] ?: trimmed
}

private val EDITION_LANGUAGE_NAME_TO_ISO: Map<String, String> = mapOf(
    "arabic" to "ar",
    "english" to "en",
    "urdu" to "ur",
    "bengali" to "bn",
    "bangla" to "bn",
    "turkish" to "tr",
    "french" to "fr",
    "indonesian" to "id",
    "bahasa indonesia" to "id",
    "russian" to "ru",
    "persian" to "fa",
    "farsi" to "fa",
    "spanish" to "es",
    "german" to "de",
    "malay" to "ms",
    "hindi" to "hi",
    "swahili" to "sw",
    "hausa" to "ha",
    "uzbek" to "uz",
    "bosnian" to "bs",
    "dutch" to "nl",
    "malayalam" to "ml",
    "tamil" to "ta",
    "kurdish" to "ku",
    "albanian" to "sq",
    "azerbaijani" to "az",
    "chinese" to "zh",
    "italian" to "it",
    "japanese" to "ja",
    "korean" to "ko",
    "portuguese" to "pt",
    "somali" to "so",
    "swedish" to "sv",
    "thai" to "th",
    "uyghur" to "ug",
    "pashto" to "ps",
    "amharic" to "am",
    "bulgarian" to "bg",
    "czech" to "cs",
    "divehi" to "dv",
    "finnish" to "fi",
    "polish" to "pl",
    "romanian" to "ro",
    "sindhi" to "sd",
    "tajik" to "tg",
    "tatar" to "tt",
    "ukrainian" to "uk",
    "vietnamese" to "vi",
)
