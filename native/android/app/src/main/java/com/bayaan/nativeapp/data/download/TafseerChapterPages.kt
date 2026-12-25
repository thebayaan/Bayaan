package com.bayaan.nativeapp.data.download

import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/**
 * File format of a downloaded tafseer chapter: a JSON array with the raw body of every API page,
 * in page order, as Rust's `importTafseerChapterPagesJson` takes them. Earlier versions stored the
 * bare body of the first page, which is a JSON object.
 */
internal object TafseerChapterPages {
    private val serializer = ListSerializer(String.serializer())

    fun write(file: File, pages: List<String>) {
        file.writeText(Json.encodeToString(serializer, pages), Charsets.UTF_8)
    }

    fun read(file: File): List<String> =
        Json.decodeFromString(serializer, file.readText(Charsets.UTF_8))

    fun isPagesFile(file: File): Boolean =
        runCatching { file.inputStream().use { it.read() } == '['.code }.getOrDefault(false)
}

/**
 * Transfers everything [spec] needs into its `.part` file. A tafseer chapter comes from a paged
 * API, so all of its pages are requested ([nextTafseerPage] reads the next page number from a page
 * body); every other kind is one file.
 */
internal suspend fun ResumableFileDownloader.downloadSpecToPart(
    spec: DownloadSpec,
    isPaused: () -> Boolean,
    nextTafseerPage: (pageJson: String) -> Int?,
    onProgress: suspend (bytesDownloaded: Long, totalBytes: Long?) -> Unit,
): TransferResult {
    val partFile = File(spec.partPath)
    if (spec.kind != DownloadKind.TAFSEER_CHAPTER) {
        return downloadToPart(
            url = spec.url,
            partFile = partFile,
            isPaused = isPaused,
            onProgress = onProgress,
        )
    }

    val pages = mutableListOf<String>()
    var page = 1
    var earlierPagesBytes = 0L
    while (true) {
        val pageUrl = if (page == 1) {
            spec.url
        } else {
            spec.url.toHttpUrlOrNull()
                ?.newBuilder()
                ?.setQueryParameter("page", page.toString())
                ?.build()
                ?.toString()
                ?: return TransferResult.Failed("invalid_url", "Invalid tafseer page URL")
        }
        // The file holds a different page each time, so a byte range can never continue it.
        withContext(Dispatchers.IO) { partFile.delete() }
        val transfer = downloadToPart(
            url = pageUrl,
            partFile = partFile,
            isPaused = isPaused,
            onProgress = { bytes, _ -> onProgress(earlierPagesBytes + bytes, null) },
        )
        if (transfer !is TransferResult.Staged) return transfer

        val body: String
        val nextPage: Int?
        try {
            body = withContext(Dispatchers.IO) { partFile.readText(Charsets.UTF_8) }
            nextPage = nextTafseerPage(body)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (err: Exception) {
            return invalidPage(partFile, page, err.message)
        }
        pages += body
        earlierPagesBytes += transfer.bytesWritten
        if (nextPage == null) break
        if (nextPage <= page) return invalidPage(partFile, page, "next page is $nextPage")
        page = nextPage
    }

    return withContext(Dispatchers.IO) {
        try {
            TafseerChapterPages.write(partFile, pages)
            TransferResult.Staged(
                partFile = partFile,
                bytesWritten = partFile.length(),
                headerExpectedBytes = null,
            )
        } catch (err: IOException) {
            partFile.delete()
            // The code the downloader uses for an error while writing its file.
            TransferResult.Failed(
                errorCode = if (isDiskFull(err)) DISK_FULL else "network_io",
                message = err.message ?: "Could not store the tafseer chapter",
            )
        }
    }
}

private suspend fun invalidPage(partFile: File, page: Int, detail: String?): TransferResult.Failed {
    withContext(Dispatchers.IO) { partFile.delete() }
    return TransferResult.Failed(
        errorCode = "import_failed",
        message = "Invalid tafseer page $page: $detail",
        // Tells Rust's retry policy that the same request would fail again.
        httpStatusCode = 422,
    )
}
