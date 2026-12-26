package com.bayaan.nativeapp.ui.navigation

import com.bayaan.core.ffi.FfiReciterCollectionKind
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import java.io.ByteArrayOutputStream

/**
 * Every route of the single-stack `origin/develop` Bayaan navigation graph with typed builders
 * and parsers (pure Kotlin so route parsing is unit-testable on the JVM).
 *
 * Strictly enforces the 5 `origin/develop` top-level tabs (`home`, `surahs`, `search`,
 * `collection`, `settings`). Mushaf is a full-screen stack destination (strictly 604 pages),
 * never a bottom tab. ZERO Hifz, Khatmah, Reminders, or Onboarding routes exist.
 */
object BayaanRoutes {
    /** Canonical page count across all 4 `origin/develop` Mushaf renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`). */
    const val MUSHAF_TOTAL_PAGES: Int = 604

    // ── Strictly 5 origin/develop top-level tabs ────────────────────────────────────────────
    const val HOME = "home"
    const val SURAHS = "surahs"
    const val SEARCH = "search"
    const val COLLECTION = "collection"
    const val SETTINGS = "settings"

    // ── Full-screen stack destinations ──────────────────────────────────────────────────────
    const val RECITERS = "reciters"
    const val BROWSE_RECITERS = "browse-reciters"
    const val BROWSE_RECITERS_PATTERN =
        "browse-reciters?surah={surah}&teacher={teacher}&student={student}&collection={collection}&title={title}"
    const val BROWSE_SURAHS = "browse-surahs"
    const val SYSTEM_PLAYLIST = "system-playlist"
    const val SYSTEM_PLAYLIST_PATTERN = "system-playlist/{playlistId}"

    /** A user playlist pushed over the tab it was opened from, so Back returns there. */
    const val PLAYLIST = "playlist"
    const val PLAYLIST_PATTERN = "playlist/{playlistId}"

    const val UPLOADS = "uploads"
    const val UPLOADS_PATTERN = "uploads?organizeUploadId={organizeUploadId}"

    /** Adhkar hub; optional `category`, `dhikrId`, `saved` and `focus` open targeted screens directly. */
    const val ADHKAR = "adhkar"
    const val ADHKAR_PATTERN = "adhkar?category={category}&dhikrId={dhikrId}&saved={saved}&focus={focus}"

    const val RECITER_DETAIL_PATTERN =
        "reciters/{reciterId}?rewayatId={rewayatId}&surahId={surahId}&startSeconds={startSeconds}"
    const val MUSHAF_PATTERN = "mushaf/{page}?surah={surah}&ayah={ayah}&word={word}&rewayah={rewayah}&opened={opened}"

    /** One settings page pushed over what is open, so Back returns there (`router.push('/translations')`). */
    const val SETTINGS_PAGE = "settings-page"
    const val SETTINGS_PAGE_PATTERN = "settings-page/{route}"
    const val SHARE_CARD_PATTERN = "share/{surah}/{ayah}?end={end}"

    // ── Argument keys ───────────────────────────────────────────────────────────────────────
    const val ARG_PAGE = "page"
    const val ARG_SURAH = "surah"
    const val ARG_AYAH = "ayah"
    const val ARG_WORD = "word"
    const val ARG_REWAYAH = "rewayah"
    const val ARG_OPENED_SURAH = "opened"
    const val ARG_END = "end"
    const val ARG_RECITER_ID = "reciterId"
    const val ARG_REWAYAT_ID = "rewayatId"
    const val ARG_SURAH_ID = "surahId"
    const val ARG_START_SECONDS = "startSeconds"
    const val ARG_CATEGORY = "category"
    const val ARG_DHIKR_ID = "dhikrId"
    const val ARG_SAVED = "saved"
    const val ARG_FOCUS = "focus"
    const val ARG_ORGANIZE_UPLOAD_ID = "organizeUploadId"
    const val ARG_PLAYLIST_ID = "playlistId"
    const val ARG_TEACHER = "teacher"
    const val ARG_STUDENT = "student"
    const val ARG_COLLECTION = "collection"
    const val ARG_TITLE = "title"
    const val ARG_SETTINGS_ROUTE = "route"

    // ── Builders ────────────────────────────────────────────────────────────────────────────
    fun mushaf(
        page: Int,
        verseKey: VerseKey? = null,
        wordPosition: Int? = null,
        /** The rewayah a link asked for: shown by that reader only, never saved. */
        rewayah: RewayahId? = null,
        /** The surah the reader is opened for: named as the one being read, with nothing lit. */
        openedSurah: Int? = null,
    ): String {
        val safePage = page.coerceIn(1, MUSHAF_TOTAL_PAGES)
        val surah = verseKey?.surah ?: 0
        val ayah = verseKey?.ayah ?: 0
        val safeWord = wordPosition?.takeIf { it > 0 }
        return buildString {
            append("mushaf/$safePage?surah=$surah&ayah=$ayah")
            if (safeWord != null) append("&$ARG_WORD=$safeWord")
            if (rewayah != null) append("&$ARG_REWAYAH=${rewayah.canonicalSlug}")
            if (openedSurah != null && openedSurah in 1..114) append("&$ARG_OPENED_SURAH=$openedSurah")
        }
    }

    fun reciterDetail(
        reciterId: String,
        rewayatId: String? = null,
        surahId: Int? = null,
        startSeconds: Int? = null,
    ): String {
        val base = "reciters/${encode(reciterId)}"
        val params = buildList {
            rewayatId?.trim()?.takeIf { it.isNotEmpty() }?.let { add("$ARG_REWAYAT_ID=${encode(it)}") }
            surahId?.takeIf { it in 1..114 }?.let { add("$ARG_SURAH_ID=$it") }
            startSeconds?.takeIf { it > 0 }?.let { add("$ARG_START_SECONDS=$it") }
        }
        return if (params.isEmpty()) base else "$base?${params.joinToString("&")}"
    }

    fun adhkar(
        categoryId: String? = null,
        dhikrId: String? = null,
        openSaved: Boolean = false,
        /** Open the category's list at [dhikrId] instead of the reader. */
        focusInList: Boolean = false,
    ): String {
        val cleanCategory = categoryId?.trim()?.takeIf { it.isNotEmpty() }
        val cleanDhikr = dhikrId?.trim()?.takeIf { it.isNotEmpty() }
        val params = buildList {
            if (cleanCategory != null) add("$ARG_CATEGORY=${encode(cleanCategory)}")
            if (cleanDhikr != null) add("$ARG_DHIKR_ID=${encode(cleanDhikr)}")
            if (openSaved) add("$ARG_SAVED=true")
            if (focusInList && cleanDhikr != null) add("$ARG_FOCUS=true")
        }
        return if (params.isEmpty()) ADHKAR else "$ADHKAR?${params.joinToString("&")}"
    }

    fun uploads(organizeUploadId: String? = null): String {
        val clean = organizeUploadId?.trim()?.takeIf { it.isNotEmpty() }
        return if (clean == null) UPLOADS else "$UPLOADS?$ARG_ORGANIZE_UPLOAD_ID=${encode(clean)}"
    }

    fun browseReciters(
        surahId: Int? = null,
        teacher: String? = null,
        student: String? = null,
        collectionKind: FfiReciterCollectionKind? = null,
        title: String? = null,
    ): String {
        val params = buildList {
            surahId?.takeIf { it in 1..114 }?.let { add("$ARG_SURAH=$it") }
            teacher?.trim()?.takeIf { it.isNotEmpty() }?.let { add("$ARG_TEACHER=${encode(it)}") }
            student?.trim()?.takeIf { it.isNotEmpty() }?.let { add("$ARG_STUDENT=${encode(it)}") }
            collectionKind?.let { add("$ARG_COLLECTION=${encode(it.name)}") }
            title?.trim()?.takeIf { it.isNotEmpty() }?.let { add("$ARG_TITLE=${encode(it)}") }
        }
        return if (params.isEmpty()) BROWSE_RECITERS else "$BROWSE_RECITERS?${params.joinToString("&")}"
    }

    fun browseReciters(args: BrowseRecitersArgs): String = browseReciters(
        surahId = args.surahId,
        teacher = args.initialTeacher,
        student = args.initialStudent,
        collectionKind = args.collectionKind,
        title = args.title,
    )

    fun settingsPage(route: String): String = "$SETTINGS_PAGE/${encode(route)}"

    fun systemPlaylist(playlistId: String): String = "$SYSTEM_PLAYLIST/${encode(playlistId)}"

    fun playlist(playlistId: String): String = "$PLAYLIST/${encode(playlistId)}"

    fun shareCard(verseKey: VerseKey, endAyah: Int? = null): String {
        val end = endAyah?.takeIf { it >= verseKey.ayah } ?: verseKey.ayah
        return "share/${verseKey.surah}/${verseKey.ayah}?end=$end"
    }

    // ── Parsers ─────────────────────────────────────────────────────────────────────────────
    /** Parsed `mushaf/{page}?surah=&ayah=&word=&rewayah=` arguments (page strictly coerced to `1..604`). */
    data class MushafArgs(
        val page: Int,
        val highlightedVerse: VerseKey?,
        val wordPosition: Int? = null,
        val rewayah: RewayahId? = null,
        val openedSurah: Int? = null,
    )

    fun parseMushafArgs(
        page: Int?,
        surah: Int?,
        ayah: Int?,
        totalPages: Int = MUSHAF_TOTAL_PAGES,
        word: Int? = null,
        rewayah: String? = null,
        openedSurah: Int? = null,
    ): MushafArgs {
        val maxPages = totalPages.coerceIn(1, MUSHAF_TOTAL_PAGES)
        val verse = VerseKey.ofOrNull(surah ?: 0, ayah ?: 0)
        return MushafArgs(
            page = (page ?: 1).coerceIn(1, maxPages),
            highlightedVerse = verse,
            wordPosition = if (verse != null) word?.takeIf { it > 0 } else null,
            rewayah = RewayahId.entries.firstOrNull { it.canonicalSlug == rewayah },
            openedSurah = openedSurah?.takeIf { it in 1..114 },
        )
    }

    /** Parses a full `mushaf/...` route string (used by tests and deep-link plumbing). */
    fun parseMushafRoute(route: String, totalPages: Int = MUSHAF_TOTAL_PAGES): MushafArgs? {
        if (routeBase(route) != "mushaf") return null
        val path = route.substringBefore('?').split('/')
        val page = path.getOrNull(1)?.toIntOrNull() ?: return null
        val query = queryOf(route)
        return parseMushafArgs(
            page = page,
            surah = query["surah"]?.toIntOrNull(),
            ayah = query["ayah"]?.toIntOrNull(),
            totalPages = totalPages,
            word = query[ARG_WORD]?.toIntOrNull(),
            rewayah = query[ARG_REWAYAH],
            openedSurah = query[ARG_OPENED_SURAH]?.toIntOrNull(),
        )
    }

    /** Parsed `reciters/{reciterId}?rewayatId=&surahId=&startSeconds=` arguments. */
    data class ReciterDetailArgs(
        val reciterId: String,
        val initialRewayatId: String? = null,
        val initialSurahId: Int? = null,
        val initialStartSeconds: Int? = null,
    )

    fun parseReciterDetailArgs(
        reciterId: String?,
        rewayatId: String? = null,
        surahId: Int? = null,
        startSeconds: Int? = null,
    ): ReciterDetailArgs = ReciterDetailArgs(
        reciterId = reciterId.orEmpty().trim(),
        initialRewayatId = rewayatId?.trim()?.takeIf { it.isNotEmpty() },
        initialSurahId = surahId?.takeIf { it in 1..114 },
        initialStartSeconds = startSeconds?.takeIf { it > 0 },
    )

    fun parseReciterDetailRoute(route: String): ReciterDetailArgs? {
        if (routeBase(route) != RECITERS) return null
        val path = route.substringBefore('?').split('/')
        val rawId = path.getOrNull(1)?.takeIf { it.isNotEmpty() } ?: return null
        val query = queryOf(route)
        return parseReciterDetailArgs(
            reciterId = decode(rawId),
            rewayatId = query[ARG_REWAYAT_ID]?.let(::decode),
            surahId = query[ARG_SURAH_ID]?.toIntOrNull(),
            startSeconds = query[ARG_START_SECONDS]?.toIntOrNull(),
        )
    }

    /** Parsed `adhkar?category=&dhikrId=&saved=&focus=` arguments. */
    data class AdhkarArgs(
        val categoryId: String? = null,
        val dhikrId: String? = null,
        val openSaved: Boolean = false,
        val focusInList: Boolean = false,
    )

    fun parseAdhkarArgs(
        categoryId: String? = null,
        dhikrId: String? = null,
        openSaved: Boolean = false,
        focusInList: Boolean = false,
    ): AdhkarArgs {
        val cleanCategory = categoryId?.trim()?.takeIf { it.isNotEmpty() }
        val cleanDhikr = dhikrId?.trim()?.takeIf { it.isNotEmpty() }
        val resolvedSaved = openSaved || cleanCategory.equals("saved", ignoreCase = true)
        return AdhkarArgs(
            categoryId = cleanCategory,
            dhikrId = cleanDhikr,
            openSaved = resolvedSaved,
            focusInList = focusInList && cleanDhikr != null,
        )
    }

    fun parseAdhkarRoute(route: String): AdhkarArgs? {
        if (routeBase(route) != ADHKAR) return null
        val query = queryOf(route)
        return parseAdhkarArgs(
            categoryId = query[ARG_CATEGORY]?.let(::decode),
            dhikrId = query[ARG_DHIKR_ID]?.let(::decode),
            openSaved = query[ARG_SAVED].equals("true", ignoreCase = true),
            focusInList = query[ARG_FOCUS].equals("true", ignoreCase = true),
        )
    }

    /** Parsed `browse-reciters?...` arguments for `BrowseAllScreen`. */
    data class BrowseRecitersArgs(
        val surahId: Int? = null,
        val initialTeacher: String? = null,
        val initialStudent: String? = null,
        val collectionKind: FfiReciterCollectionKind? = null,
        val title: String? = null,
    )

    fun parseBrowseRecitersArgs(
        surahId: Int? = null,
        teacher: String? = null,
        student: String? = null,
        collectionKindName: String? = null,
        title: String? = null,
    ): BrowseRecitersArgs = BrowseRecitersArgs(
        surahId = surahId?.takeIf { it in 1..114 },
        initialTeacher = teacher?.trim()?.takeIf { it.isNotEmpty() },
        initialStudent = student?.trim()?.takeIf { it.isNotEmpty() },
        collectionKind = collectionKindName?.trim()?.takeIf { it.isNotEmpty() }?.let { raw ->
            runCatching { FfiReciterCollectionKind.valueOf(raw) }.getOrNull()
        },
        title = title?.trim()?.takeIf { it.isNotEmpty() },
    )

    fun parseBrowseRecitersRoute(route: String): BrowseRecitersArgs? {
        if (routeBase(route) != BROWSE_RECITERS) return null
        val query = queryOf(route)
        return parseBrowseRecitersArgs(
            surahId = query[ARG_SURAH]?.toIntOrNull(),
            teacher = query[ARG_TEACHER]?.let(::decode),
            student = query[ARG_STUDENT]?.let(::decode),
            collectionKindName = query[ARG_COLLECTION]?.let(::decode),
            title = query[ARG_TITLE]?.let(::decode),
        )
    }

    data class ShareCardArgs(val verseKey: VerseKey, val endAyah: Int)

    fun parseShareCardArgs(surah: Int?, ayah: Int?, end: Int?): ShareCardArgs? {
        val key = VerseKey.ofOrNull(surah ?: return null, ayah ?: return null) ?: return null
        return ShareCardArgs(key, (end ?: key.ayah).coerceAtLeast(key.ayah))
    }

    fun parseShareCardRoute(route: String): ShareCardArgs? {
        if (routeBase(route) != "share") return null
        val path = route.substringBefore('?').split('/')
        val query = queryOf(route)
        return parseShareCardArgs(
            path.getOrNull(1)?.toIntOrNull(),
            path.getOrNull(2)?.toIntOrNull(),
            query["end"]?.toIntOrNull(),
        )
    }

    // ── Classification ──────────────────────────────────────────────────────────────────────
    /** Destination name of a route or route pattern (`mushaf/{page}?...` → `mushaf`). */
    fun routeBase(route: String?): String? =
        route?.substringBefore('?')?.substringBefore('/')?.takeIf { it.isNotEmpty() }

    /** Exact 5 `origin/develop` top-level tab routes in canonical order. */
    val TOP_LEVEL_TABS: List<String> = listOf(HOME, SURAHS, SEARCH, COLLECTION, SETTINGS)

    private val topLevel: Set<String> = TOP_LEVEL_TABS.toSet()

    fun isTopLevel(route: String?): Boolean = routeBase(route) in topLevel && route?.contains('/') == false

    /** Which floating chrome a destination shows. */
    data class ChromeState(val showTabBar: Boolean, val showMiniPlayer: Boolean)

    /**
     * The phone tab bar stays over the pages pushed from a tab, as RN's tab navigator keeps it
     * (`app/(tabs)/_layout.tsx`); only the screens above the tabs hide the floating chrome.
     */
    fun chromeFor(route: String?, isTablet: Boolean): ChromeState {
        val base = routeBase(route)
        val aboveTabs = base == "share" || coversShell(route)
        return ChromeState(
            showTabBar = !isTablet && base != null && !aboveTabs,
            showMiniPlayer = !isTablet && !aboveTabs,
        )
    }

    /** Screens that also cover the tablet sidebar: the reader and the pages pushed over it. */
    fun coversShell(route: String?): Boolean = routeBase(route).let { it == "mushaf" || it == SETTINGS_PAGE }

    private fun queryOf(route: String): Map<String, String> {
        val query = route.substringAfter('?', "")
        if (query.isEmpty()) return emptyMap()
        return query.split('&').mapNotNull { pair ->
            val idx = pair.indexOf('=')
            if (idx <= 0) null else pair.substring(0, idx) to pair.substring(idx + 1)
        }.toMap()
    }

    /** Percent-encodes characters that would break a route path segment/query value. */
    internal fun encode(value: String): String = buildString {
        for (ch in value) {
            if (ch.isLetterOrDigit() || ch == '-' || ch == '_' || ch == '.') append(ch)
            else ch.toString().toByteArray(Charsets.UTF_8).forEach { append('%').append("%02X".format(it)) }
        }
    }

    /** Percent-decodes a UTF-8 route path segment/query value without throwing on malformed escapes. */
    internal fun decode(value: String): String {
        if (!value.contains('%')) return value
        val out = ByteArrayOutputStream(value.length)
        var i = 0
        while (i < value.length) {
            val ch = value[i]
            if (ch == '%' && i + 2 < value.length) {
                val hi = value[i + 1].digitToIntOrNull(16)
                val lo = value[i + 2].digitToIntOrNull(16)
                if (hi != null && lo != null) {
                    out.write((hi shl 4) or lo)
                    i += 3
                    continue
                }
            }
            out.write(ch.toString().toByteArray(Charsets.UTF_8))
            i += 1
        }
        return out.toString(Charsets.UTF_8.name())
    }
}
