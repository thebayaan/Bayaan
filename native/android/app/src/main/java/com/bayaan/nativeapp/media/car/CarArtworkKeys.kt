package com.bayaan.nativeapp.media.car

import android.net.Uri
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiCarIconName
import com.bayaan.core.ffi.FfiCarSnapshot
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.text.BreakIterator
import java.util.Locale
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/**
 * A strictly validated artwork key accepted by [CarArtworkProvider].
 * Pure Kotlin data so all parsing, traversal rejection, and URL rules are JVM-testable.
 */
sealed class ArtworkKey {
    data class Surah(val surahId: Int, val isLight: Boolean = false) : ArtworkKey()
    data class Url(val encoded: String) : ArtworkKey()
    data class Asset(val encoded: String) : ArtworkKey()
    data class Tile(val encoded: String) : ArtworkKey()

    /** A picture file shipped with the app, served as it is; [path] is one [CarArtworkKeys.isSharedPath] allows. */
    data class SharedFile(val path: String) : ArtworkKey()

    /** A reciter portrait shipped with the app, found by [slug] in [CarReciterImages]. */
    data class Reciter(val slug: String) : ArtworkKey()

    /** [name] is strictly one of [CarArtworkKeys.ICON_NAMES]; [hex] (RRGGBB) only for `"playlist"`. */
    data class Icon(
        val name: String,
        val hex: String? = null,
        val isLight: Boolean = false,
    ) : ArtworkKey()
}

/**
 * Pure validation, key-encoding, path-traversal defense, SSRF allowlist, and LRU cache math
 * shared by [CarArtworkProvider], [CarBrowseTree], and JVM/Robolectric unit tests.
 */
object CarArtworkKeys {
    const val SIZE: Int = 256
    const val MAX_DOWNLOAD_BYTES: Int = 5 * 1024 * 1024
    const val MAX_CACHE_FILES: Int = 1000
    const val MAX_CACHE_BYTES: Long = 50L * 1024 * 1024

    const val DEFAULT_SURAH_BASE: String = "https://cdn.thebayaan.com/assets/car/surah/"
    const val PLAYLIST: String = "playlist"

    /** The app icon as a picture file, in the cache folder. */
    const val APP_ICON_FILE: String = "lock-screen-app-icon.png"
    private const val SHARED_FILE_PREFIX = "file"
    const val DEFAULT_PLAYLIST_HEX: String = "6366F1"
    const val DEFAULT_TILE_HEX: String = "#333333"
    const val ICON_CORNER_RATIO: Float = 12f / 46f
    const val MAX_ASPECT: Int = 4
    const val MAX_SIDE: Int = 10_000

    /** The exact 7 bundled car icon tiles; nothing else ever reaches a resource or icon render lookup. */
    val ICON_NAMES: Set<String> = setOf(
        "loved",
        "playlists",
        "downloads",
        "uploads",
        "reciters",
        "random",
        PLAYLIST,
    )

    private val payloadPattern = Regex("^[A-Za-z0-9_-]{1,2048}$")
    private val surahKeyPattern = Regex("^surah-([0-9]{1,3})(-light)?$")
    private val reciterKeyPattern = Regex("^reciter-(?=.{1,128}$)([a-z0-9]+(?:-[a-z0-9]+)*)$")
    private val sharedPicturePattern =
        Regex("^(?:reciter-images|adhkar-images)/[^/\\\\\\p{Cntrl}]{1,200}\\.(?:png|jpe?g|webp)$", RegexOption.IGNORE_CASE)
    private val drawableNamePattern = Regex("^[A-Za-z0-9_]{1,128}$")
    private val iconKeyPattern = Regex(
        "^icon-(loved|playlists|downloads|uploads|reciters|random|playlist)(?:-(light)|-([0-9A-Fa-f]{6}))?$",
    )
    private val hex6Pattern = Regex("^#?([0-9A-Fa-f]{6})$")
    private val hexColorPattern = Regex("^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$")
    private val surahBasePattern = Regex("^https://[^\\s?#\\\\]+/$")

    private val BASE64_URL_ALPHABET =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".toCharArray()
    private val BASE64_URL_DECODE = IntArray(128) { -1 }.apply {
        BASE64_URL_ALPHABET.forEachIndexed { idx, ch -> this[ch.code] = idx }
    }

    /** Maps Rust [FfiCarIconName] to its canonical wire icon name. */
    fun wireIconName(icon: FfiCarIconName): String = when (icon) {
        FfiCarIconName.LOVED -> "loved"
        FfiCarIconName.PLAYLISTS -> "playlists"
        FfiCarIconName.DOWNLOADS -> "downloads"
        FfiCarIconName.UPLOADS -> "uploads"
        FfiCarIconName.RECITERS -> "reciters"
        FfiCarIconName.RANDOM -> "random"
        FfiCarIconName.PLAYLIST -> PLAYLIST
    }

    /**
     * Content key for a surah card (`"surah-{id}"` or `"surah-{id}-light"`).
     * Returns `null` outside `1..114`.
     */
    fun surahKey(surahId: Int, isLight: Boolean = false): String? {
        if (surahId !in 1..114) return null
        return if (isLight) "surah-$surahId-light" else "surah-$surahId"
    }

    /**
     * Content key for an icon tile. Only `"playlist"` carries a 6-hex colour; non-playlist
     * icons accept [isLight] for light-variant tiles.
     */
    fun iconKey(name: String, hex: String?, isLight: Boolean = false): String? {
        if (name !in ICON_NAMES) return null
        if (name != PLAYLIST) {
            return if (isLight) "icon-$name-light" else "icon-$name"
        }
        val color = hex?.let { hex6Pattern.matchEntire(it)?.groupValues?.get(1) }
            ?: return "icon-$name"
        return "icon-$name-${color.uppercase(Locale.US)}"
    }

    /** Whether other apps may read the file at [path], relative to the unpacked bundle: only its pictures. */
    fun isSharedPath(path: String): Boolean =
        path == APP_ICON_FILE || (sharedPicturePattern.matches(path) && ".." !in path)

    /** Content key for a picture file of the bundle (`"file-{base64url path}"`), or `null` when it is not shared. */
    fun sharedFileKey(path: String): String? =
        path.takeIf(::isSharedPath)?.let { "$SHARED_FILE_PREFIX-${encodeBase64Url(it)}" }?.takeIf { parseKey(it) != null }

    /** Content key for a bundled reciter portrait (`"reciter-{slug}"`), or `null` for a malformed slug. */
    fun reciterKey(slug: String): String? = "reciter-$slug".takeIf(reciterKeyPattern::matches)

    /** Builds the validated content-provider key for a Rust [FfiCarArtwork]. */
    fun keyFor(artwork: FfiCarArtwork, isLight: Boolean = false): String? {
        val candidate = when (artwork) {
            is FfiCarArtwork.Surah -> surahKey(artwork.surahId.toInt(), isLight = isLight)
            is FfiCarArtwork.Icon -> iconKey(
                name = wireIconName(artwork.name),
                hex = artwork.hex,
                isLight = isLight,
            )
            is FfiCarArtwork.Url -> "url-" + encodeBase64Url(artwork.url)
            is FfiCarArtwork.Asset -> "asset-" + encodeBase64Url(artwork.uri)
            is FfiCarArtwork.Monogram -> "tile-" + encodeBase64Url("${artwork.label}|${artwork.hex}")
            is FfiCarArtwork.Color -> "tile-" + encodeBase64Url("${artwork.label}|${artwork.hex}")
        } ?: return null
        return candidate.takeIf { parseKey(it) != null }
    }

    /**
     * Strictly inspects a raw `content://` [Uri] before extracting its single path segment.
     * Rejects raw/encoded path traversal (`..`, `%2e`, `%2f`, `%5c`, `%00`, `//`, `\`, null bytes)
     * and multi-segment paths.
     */
    fun parseUriKey(uri: Uri?): Pair<String, ArtworkKey>? {
        if (uri == null) return null
        val rawPath = uri.encodedPath ?: return null
        if (containsPathTraversalOrControl(rawPath)) return null
        // Must have strictly one leading '/' and no other '/' (single path segment).
        if (!rawPath.startsWith("/") || rawPath.indexOf('/', startIndex = 1) >= 0) return null
        val segments = uri.pathSegments ?: return null
        val segment = segments.singleOrNull() ?: return null
        val parsed = parseKey(segment) ?: return null
        return segment to parsed
    }

    /**
     * Strictly validates a single artwork key segment.
     * Returns `null` for any path traversal (`..`, `/`, `\`), null byte, control char,
     * percent-encoding, non-ASCII digit, leading-zero surah ID, or malformed payload.
     */
    fun parseKey(key: String?): ArtworkKey? {
        if (key.isNullOrEmpty()) return null
        if (key.length > 2060) return null
        if (containsUnsafeKeyChars(key)) return null

        iconKeyPattern.matchEntire(key)?.let { m ->
            val name = m.groupValues[1]
            val lightFlag = m.groupValues[2].isNotEmpty()
            val hex = m.groupValues[3].ifEmpty { null }
            if (hex != null && name != PLAYLIST) return null
            if (lightFlag && name == PLAYLIST) return null
            return ArtworkKey.Icon(name = name, hex = hex, isLight = lightFlag)
        }

        surahKeyPattern.matchEntire(key)?.let { m ->
            val digits = m.groupValues[1]
            val id = digits.toIntOrNull() ?: return null
            if (id !in 1..114 || digits != id.toString()) return null
            val isLight = m.groupValues[2].isNotEmpty()
            return ArtworkKey.Surah(surahId = id, isLight = isLight)
        }

        reciterKeyPattern.matchEntire(key)?.let { m ->
            return ArtworkKey.Reciter(slug = m.groupValues[1])
        }

        val dash = key.indexOf('-')
        if (dash <= 0) return null
        val body = key.substring(dash + 1)
        if (!payloadPattern.matches(body)) return null
        return when (key.substring(0, dash)) {
            "url" -> ArtworkKey.Url(body)
            "asset" -> ArtworkKey.Asset(body)
            "tile" -> ArtworkKey.Tile(body)
            SHARED_FILE_PREFIX -> decodeBase64Url(body)?.takeIf(::isSharedPath)?.let(ArtworkKey::SharedFile)
            else -> null
        }
    }

    /** Checks raw URI encoded path for encoded or literal traversal sequences & null bytes. */
    fun containsPathTraversalOrControl(rawEncodedPath: String): Boolean {
        if (rawEncodedPath.isEmpty()) return true
        val lower = rawEncodedPath.lowercase(Locale.US)
        if (lower.contains("..") ||
            lower.contains("//") ||
            lower.contains('\\') ||
            lower.contains('\u0000') ||
            lower.contains("%2e") ||
            lower.contains("%2f") ||
            lower.contains("%5c") ||
            lower.contains("%00") ||
            lower.contains('%')
        ) {
            return true
        }
        return rawEncodedPath.any { ch -> ch.code < 0x20 || ch.code == 0x7F }
    }

    private fun containsUnsafeKeyChars(key: String): Boolean {
        if (key.contains("..") ||
            key.contains('/') ||
            key.contains('\\') ||
            key.contains('\u0000') ||
            key.contains('%')
        ) {
            return true
        }
        return key.any { ch -> ch.code < 0x20 || ch.code >= 0x7F }
    }

    fun isValidDrawableName(name: String): Boolean = drawableNamePattern.matches(name)

    /** On-disk cache file name: SHA-256 hex of the key, so caller keys never touch the filesystem. */
    fun fileNameFor(key: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(key.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(Locale.US, it) } + ".png"

    /** Every HTTPS artwork URL referenced by [snapshot] and optional [nowPlayingArtwork]. */
    fun allowedUrls(
        snapshot: FfiCarSnapshot?,
        nowPlayingArtwork: FfiCarArtwork? = null,
    ): Set<String> {
        val out = HashSet<String>()
        fun add(artwork: FfiCarArtwork?) {
            val url = when (artwork) {
                is FfiCarArtwork.Url -> artwork.url
                is FfiCarArtwork.Asset -> artwork.uri
                else -> null
            } ?: return
            if (isHttps(url)) out.add(url)
        }
        add(nowPlayingArtwork)
        if (snapshot == null) return out
        snapshot.reciters.forEach { add(it.artwork) }
        snapshot.libraryItems.forEach { add(it.artwork) }
        snapshot.homeSections.forEach { section -> section.items.forEach { add(it.artwork) } }
        snapshot.lists.forEach { list -> list.items.forEach { add(it.artwork) } }
        snapshot.searchRecents.forEach { add(it.artwork) }
        return out
    }

    /**
     * Extracts allowed HTTPS artwork URLs and `surahArtworkBase` directly from persisted
     * `bayaan-car/snapshot.json` (written by Rust `CarSnapshotDocument` or legacy RN v2).
     */
    fun extractDiskSnapshotMetadata(snapshotJson: String): DiskSnapshotMetadata? = runCatching {
        val root = Json.parseToJsonElement(snapshotJson) as? JsonObject ?: return null
        val version = (root["version"] as? JsonPrimitive)?.contentOrNull?.toIntOrNull()
        if (version != null && version != 1) return null

        val surahBase = (root["surahArtworkBase"] as? JsonPrimitive)?.contentOrNull
        val urls = HashSet<String>()

        fun collectArtwork(obj: JsonObject?) {
            if (obj == null) return
            val kind = (obj["kind"] as? JsonPrimitive)?.contentOrNull
            val candidate = when (kind) {
                "url" -> (obj["url"] as? JsonPrimitive)?.contentOrNull
                "asset" -> (obj["uri"] as? JsonPrimitive)?.contentOrNull
                else -> null
            }
            if (candidate != null && isHttps(candidate)) {
                urls.add(candidate)
            }
        }

        fun collectItems(arr: JsonArray?) {
            arr?.forEach { elem ->
                val item = elem as? JsonObject ?: return@forEach
                collectArtwork(item["artwork"] as? JsonObject)
            }
        }

        (root["reciters"] as? JsonArray)?.forEach { elem ->
            collectArtwork((elem as? JsonObject)?.get("artwork") as? JsonObject)
        }
        collectItems(root["library"] as? JsonArray)
        ((root["home"] as? JsonObject)?.get("sections") as? JsonArray)?.forEach { sec ->
            collectItems((sec as? JsonObject)?.get("items") as? JsonArray)
        }
        (root["lists"] as? JsonObject)?.values?.forEach { listElem ->
            collectItems((listElem as? JsonObject)?.get("items") as? JsonArray)
        }
        collectItems(root["searchRecents"] as? JsonArray)

        DiskSnapshotMetadata(
            surahArtworkBase = surahBase,
            allowedUrls = urls,
        )
    }.getOrNull()

    data class DiskSnapshotMetadata(
        val surahArtworkBase: String?,
        val allowedUrls: Set<String>,
    )

    fun isHttps(url: String): Boolean =
        url.startsWith("https://") && url.length > "https://".length && !url.contains('\u0000')

    /** The snapshot's surah base when it is a safe HTTPS URL ending in `'/'`, else [DEFAULT_SURAH_BASE]. */
    fun surahBase(fromSnapshot: String?): String =
        fromSnapshot?.takeIf {
            surahBasePattern.matches(it) &&
                !it.contains("/../") &&
                !it.contains("..") &&
                it.length > "https:///".length
        } ?: DEFAULT_SURAH_BASE

    /**
     * Surah artwork CDN URL (`{base}{id}.png` for dark/default, `{base}{id}-light.png` for light).
     * Matches Rust `carBuildSurahArtworkUrlForStyle` and `develop-ref`.
     */
    fun surahUrl(fromSnapshot: String?, surahId: Int, isLight: Boolean = false): String {
        val suffix = if (isLight) "-light.png" else ".png"
        return "${surahBase(fromSnapshot)}$surahId$suffix"
    }

    /** Largest power-of-two sample size keeping both dimensions at or above [target]. */
    fun sampleSize(width: Int, height: Int, target: Int = SIZE): Int {
        if (width <= 0 || height <= 0) return 1
        var sample = 1
        val shortSide = minOf(width, height)
        while (shortSide / (sample * 2) >= target) sample *= 2
        return sample
    }

    /** Center square crop as `(left, top, side)`. */
    fun centerSquare(width: Int, height: Int): Triple<Int, Int, Int> {
        val side = minOf(width, height)
        return Triple((width - side) / 2, (height - side) / 2, side)
    }

    /** First 3 grapheme clusters of [label], preserving case (matches iOS `label.prefix(3)`). */
    fun tileText(label: String): String {
        if (label.isBlank()) return ""
        val it = BreakIterator.getCharacterInstance(Locale.ROOT)
        it.setText(label)
        var end = 0
        var count = 0
        while (count < 3) {
            val next = it.next()
            if (next == BreakIterator.DONE) break
            end = next
            count++
        }
        return label.substring(0, end)
    }

    /** Splits `"label|hex"` on the last `'|'`; invalid or missing hex becomes [DEFAULT_TILE_HEX]. */
    fun parseTile(decoded: String): Pair<String, String> {
        val bar = decoded.lastIndexOf('|')
        if (bar < 0) return decoded to DEFAULT_TILE_HEX
        val hex = decoded.substring(bar + 1)
        return decoded.substring(0, bar) to (if (hexColorPattern.matches(hex)) hex else DEFAULT_TILE_HEX)
    }

    /** Rejects absurd dimensions and aspect ratios before pixel decode (OOM defense). */
    fun isDecodable(width: Int, height: Int): Boolean {
        if (width <= 0 || height <= 0) return false
        val long = maxOf(width, height)
        val short = minOf(width, height)
        return long <= MAX_SIDE && long <= short.toLong() * MAX_ASPECT
    }

    /** Oldest-first LRU eviction list keeping cache within [maxFiles] and [maxBytes]. */
    fun evictionOrder(
        files: List<Pair<String, Pair<Long, Long>>>,
        maxFiles: Int = MAX_CACHE_FILES,
        maxBytes: Long = MAX_CACHE_BYTES,
    ): List<String> {
        val sorted = files.sortedBy { it.second.first }
        var count = sorted.size
        var bytes = sorted.sumOf { it.second.second }
        val out = ArrayList<String>()
        for (entry in sorted) {
            if (count <= maxFiles && bytes <= maxBytes) break
            out.add(entry.first)
            count--
            bytes -= entry.second.second
        }
        return out
    }

    /** Pure RFC 4648 URL-safe Base64 encoder (no padding, works on API 24+ and pure JVM). */
    fun encodeBase64Url(text: String): String {
        val bytes = text.toByteArray(Charsets.UTF_8)
        val out = StringBuilder(((bytes.size + 2) / 3) * 4)
        var i = 0
        while (i < bytes.size) {
            val b0 = bytes[i].toInt() and 0xFF
            val hasB1 = i + 1 < bytes.size
            val hasB2 = i + 2 < bytes.size
            val b1 = if (hasB1) bytes[i + 1].toInt() and 0xFF else 0
            val b2 = if (hasB2) bytes[i + 2].toInt() and 0xFF else 0

            out.append(BASE64_URL_ALPHABET[b0 ushr 2])
            out.append(BASE64_URL_ALPHABET[((b0 and 0x03) shl 4) or (b1 ushr 4)])
            if (hasB1) {
                out.append(BASE64_URL_ALPHABET[((b1 and 0x0F) shl 2) or (b2 ushr 6)])
            }
            if (hasB2) {
                out.append(BASE64_URL_ALPHABET[b2 and 0x3F])
            }
            i += 3
        }
        return out.toString()
    }

    /** Pure RFC 4648 URL-safe Base64 decoder (no padding, rejects invalid characters/lengths). */
    fun decodeBase64Url(encoded: String): String? {
        if (encoded.isEmpty() || encoded.length % 4 == 1) return null
        val out = ByteArrayOutputStream((encoded.length * 3) / 4)
        var i = 0
        while (i < encoded.length) {
            val c0 = decodeBase64Char(encoded[i])
            val c1 = decodeBase64Char(encoded[i + 1])
            if (c0 < 0 || c1 < 0) return null
            out.write((c0 shl 2) or (c1 ushr 4))

            if (i + 2 < encoded.length) {
                val c2 = decodeBase64Char(encoded[i + 2])
                if (c2 < 0) return null
                out.write(((c1 and 0x0F) shl 4) or (c2 ushr 2))
                if (i + 3 < encoded.length) {
                    val c3 = decodeBase64Char(encoded[i + 3])
                    if (c3 < 0) return null
                    out.write(((c2 and 0x03) shl 6) or c3)
                }
            }
            i += 4
        }
        return out.toString(Charsets.UTF_8.name())
    }

    private fun decodeBase64Char(ch: Char): Int {
        val code = ch.code
        return if (code in BASE64_URL_DECODE.indices) BASE64_URL_DECODE[code] else -1
    }
}
