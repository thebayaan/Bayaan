package com.bayaan.nativeapp.media

import android.net.Uri
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import java.io.File
import kotlinx.coroutines.flow.first

/**
 * Local-first audio URI resolver:
 * 1. Valid explicit `track.localPath` (or `file://` / `content://` / `asset://` URI).
 * 2. Bundled Hisnul Muslim Adhkar MP3s (`<assetsRootDir>/audio/adhkar/<file>` -> `asset:///audio/adhkar/<file>`).
 * 3. User uploads by file name under `<documentsDir>/user-recitations`.
 * 4. Remote CDN URL as-is.
 *
 * It never looks for a downloaded surah by its file name: only the download records say which
 * recording a file holds and whether it is complete. [BayaanPlaybackController] asks them each time it
 * loads a track and passes the file as `track.localPath`.
 */
class BayaanAudioUrlResolver(
    private val documentsDir: File? = null,
    private val assetsRootDir: File? = null,
) {
    fun resolveTrackUri(track: AudioTrack): String {
        val explicitLocal = track.localPath?.trim()?.takeIf { it.isNotEmpty() }
        if (explicitLocal != null) {
            if (isDirectSchemeUri(explicitLocal)) return explicitLocal
            val localFile = File(explicitLocal)
            if (localFile.isFile && localFile.length() > 0L) {
                return Uri.fromFile(localFile).toString()
            }
        }

        return resolveRawUrl(rawUrl = track.url, source = track.source)
    }

    fun resolveRawUrl(
        rawUrl: String,
        source: AudioSourceKind = AudioSourceKind.MAIN,
    ): String {
        val trimmed = rawUrl.trim()
        if (trimmed.isEmpty()) return trimmed
        if (isDirectSchemeUri(trimmed)) return trimmed

        // 1. Bundled Adhkar audio files (relative filename like "dhikr_001.mp3" or "audio/adhkar/...").
        if (source == AudioSourceKind.ADHKAR && !isHttpUrl(trimmed)) {
            val fileName = trimmed.substringAfterLast('/')
            if (assetsRootDir != null) {
                val extracted = File(File(assetsRootDir, "audio/adhkar"), fileName)
                if (extracted.isFile && extracted.length() > 0L) {
                    return Uri.fromFile(extracted).toString()
                }
            }
            return "asset:///audio/adhkar/$fileName"
        }

        // 2. Local file path or user-recitations upload under documentsDir.
        if (!isHttpUrl(trimmed)) {
            val directFile = File(trimmed)
            if (directFile.isFile && directFile.length() > 0L) {
                return Uri.fromFile(directFile).toString()
            }
            if (documentsDir != null) {
                val userUpload = File(File(documentsDir, "user-recitations"), trimmed.substringAfterLast('/'))
                if (userUpload.isFile && userUpload.length() > 0L) {
                    return Uri.fromFile(userUpload).toString()
                }
            }
            return trimmed
        }

        return trimmed
    }

    companion object {
        fun isDirectSchemeUri(url: String): Boolean =
            url.startsWith("file://", ignoreCase = true) ||
                url.startsWith("content://", ignoreCase = true) ||
                url.startsWith("asset://", ignoreCase = true)

        fun isHttpUrl(url: String): Boolean =
            url.startsWith("https://", ignoreCase = true) ||
                url.startsWith("http://", ignoreCase = true)

        fun hasCacheBustingQuery(url: String): Boolean =
            url.contains("?v=", ignoreCase = true) || url.contains("&v=", ignoreCase = true)

        /** Matches Rust `crates/bayaan-content/src/downloads.rs::sanitize_path_token`. */
        fun sanitizePathToken(raw: String): String? {
            val clean = buildString(raw.length) {
                for (ch in raw) {
                    val isAsciiAlnum = (ch in '0'..'9') || (ch in 'A'..'Z') || (ch in 'a'..'z')
                    if (isAsciiAlnum || ch == '-' || ch == '_' || ch == '.') {
                        append(ch)
                    }
                }
            }
            return if (clean.isEmpty() || clean == "." || clean == ".." || clean.contains("..")) {
                null
            } else {
                clean
            }
        }
    }
}
