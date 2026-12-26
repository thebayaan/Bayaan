package com.bayaan.nativeapp.deeplink

import com.bayaan.core.ffi.BayaanEngineInterface
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.ffi.FfiDeepLinkThemeHint
import com.bayaan.core.ffi.FfiParsedDeepLink
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.core.toFfi

/**
 * Typed destination produced by [BayaanDeepLinkRouter] strictly over Rust's
 * `BayaanEngine.parseDeepLink` / `parseDeepLinkWithContext` (`crates/bayaan-content/src/widget_car_planner.rs`).
 *
 * Strictly scoped to canonical `origin/develop` destinations (ZERO Hifz / Khatmah / Reminders /
 * Onboarding routes).
 */
sealed interface DeepLinkDestination {
    /** The app root (Home tab). */
    data object Home : DeepLinkDestination

    /** The Surahs tab root. */
    data object Surahs : DeepLinkDestination

    /** The Search tab root. */
    data object Search : DeepLinkDestination

    /** The Collection tab root. */
    data object Collection : DeepLinkDestination

    /**
     * `collection/{section}` (`downloads`, `playlists`, `loved`, `bookmarks`, `highlights`,
     * `notes`, `favorite-reciters`, `uploads`).
     */
    data class CollectionSection(val section: String) : DeepLinkDestination

    /** The Settings tab root. */
    data object Settings : DeepLinkDestination

    /** Opens the Full Player sheet (`bayaan://player`). */
    data object Player : DeepLinkDestination

    /** `reciter/{slug}` or `reciter/{slug}/{surah}`, plus optional `?rewayah=` and `?t=<seconds>`. */
    data class Reciter(
        val slug: String,
        val surah: Int? = null,
        val rewayah: String? = null,
        val startSeconds: Int? = null,
    ) : DeepLinkDestination

    /**
     * `quran/{surah}` or `quran/{surah}/{ayah}` (plus optional `?ayah=`, `?v=`, `?theme=`), and
     * `mushaf?surah=S&ayah=A`, the only form whose `?rewayah=` is read into [rewayah].
     */
    data class Quran(
        val surah: Int,
        val ayah: Int? = null,
        val rewayah: RewayahId? = null,
        val wordPosition: Int? = null,
        val themeHint: FfiDeepLinkThemeHint? = null,
    ) : DeepLinkDestination

    /**
     * `mushaf/{page}` or `mushaf?page=N`. A null [page] opens the Mushaf at the user's last-read
     * page persisted in Rust `UserDb`.
     */
    data class Mushaf(
        val page: Int? = null,
        val rewayah: RewayahId? = null,
        val themeHint: FfiDeepLinkThemeHint? = null,
    ) : DeepLinkDestination

    /**
     * `adhkar`, `adhkar/{superId}`, `adhkar/{superId}?dhikr={id}`, `adhkar/{superId}/{dhikrId}`, `adhkar/saved`.
     * [focusOnly] marks the `?dhikr=` form: it opens the list at [dhikrId], not the dhikr's reader.
     */
    data class Adhkar(
        val category: String? = null,
        val dhikrId: String? = null,
        val openSaved: Boolean = false,
        val focusOnly: Boolean = false,
    ) : DeepLinkDestination

    /** `bayaan://adhkar-playing` (lock-screen / active Adhkar session reader). */
    data object AdhkarPlaying : DeepLinkDestination

    /** Share handoff (`bayaan://dataUrl=...`) routed to Uploads. */
    data class ShareExtensionHandoff(
        val defaultsKey: String,
        val nonce: String? = null,
        val redirectType: String? = null,
    ) : DeepLinkDestination

    /** Widget action URI (`bayaan://widget/...` or `bayaan://widget-command?...`). */
    data class WidgetAction(val command: FfiWidgetCommand) : DeepLinkDestination

    /** Any unrecognized, malformed, untrusted-host, or forbidden (`hifz`/`khatmah`) link. */
    data class Unknown(val raw: String) : DeepLinkDestination
}

/**
 * Full structured parse result pairing the mapped [destination] with Rust's raw [parsed] metadata
 * (`reusesSingleMushafInstance`, `cancelsColdMushafRestore`, `canonicalUrl`, `pattern`, `source`).
 */
data class DeepLinkResolution(
    val destination: DeepLinkDestination,
    val parsed: FfiParsedDeepLink? = null,
) {
    val reusesSingleMushafInstance: Boolean
        get() = parsed?.reusesSingleMushafInstance
            ?: (destination is DeepLinkDestination.Mushaf || destination is DeepLinkDestination.Quran)

    val cancelsColdMushafRestore: Boolean
        get() = parsed?.cancelsColdMushafRestore
            ?: (destination !is DeepLinkDestination.Unknown)
}

/**
 * Thin Kotlin deep-link router delegating 100% of canonical deep-link / Universal Link parsing,
 * warm `app/+native-intent.tsx` rewrites (`mushaf?page=N` -> `mushaf/N`, `mushaf?surah=S&ayah=A` ->
 * `quran/S?ayah=A`), bounds validation (`1..604`, `1..114`, per-surah ayah bounds), forbidden-route
 * enforcement (`hifz`, `khatmah`, `khatma`), and canonical URL building strictly to shared Rust
 * `BayaanEngine.parseDeepLink` / `parseDeepLinkWithContext` / `buildDeepLinkUrl` /
 * `buildUniversalLinkUrl`.
 */
object BayaanDeepLinkRouter {
    const val SCHEME = "bayaan"
    const val DEV_SCHEME = "bayaan-dev"
    const val WEB_HOST = "app.thebayaan.com"

    const val MIN_SURAH = 1
    const val MAX_SURAH = 114
    const val MIN_PAGE = 1
    const val MAX_PAGE = 604

    private val DEFAULT_TRUSTED_WEB_HOSTS: Set<String> = setOf(
        "thebayaan.com",
        "www.thebayaan.com",
        "app.thebayaan.com",
    )

    /** Android shell Collection sub-sections handled when not covered directly by Rust's 2 widget collection paths. */
    val COLLECTION_SECTIONS: Set<String> = setOf(
        "downloads",
        "playlists",
        "loved",
        "bookmarks",
        "highlights",
        "notes",
        "favorite-reciters",
        "uploads",
    )

    @Volatile
    private var attachedEngineProvider: (() -> BayaanEngineInterface?)? = null

    private val fallbackInMemoryEngine: BayaanEngineInterface? by lazy {
        runCatching { UniFfiBayaanNativeEngine.inMemory().engine }.getOrNull()
    }

    /** Registers the live process-wide [BayaanEngineInterface] (invoked by `MainActivity`). */
    fun attachEngineProvider(provider: (() -> BayaanEngineInterface?)?) {
        attachedEngineProvider = provider
    }

    /**
     * Returns the fork-configured HTTPS App Links host (`BuildConfig.ASSOCIATED_DOMAIN`) when set,
     * or falls back to canonical [WEB_HOST] (`app.thebayaan.com`) when blank.
     */
    fun activeWebHost(configuredDomain: String = BuildConfig.ASSOCIATED_DOMAIN): String =
        configuredDomain.trim().lowercase().ifEmpty { WEB_HOST }

    /**
     * Parses [raw] strictly via Rust [BayaanEngineInterface.parseDeepLinkWithContext] (or
     * [BayaanEngineInterface.parseDeepLink] when [isInitial] is `true`), returning both the mapped
     * [DeepLinkDestination] and Rust's [FfiParsedDeepLink] metadata.
     */
    fun resolveWithEngine(
        raw: String?,
        engine: BayaanEngineInterface,
        isInitial: Boolean = true,
        webHost: String = activeWebHost(),
    ): DeepLinkResolution {
        val trimmed = raw?.trim().orEmpty()
        if (trimmed.isEmpty()) {
            return DeepLinkResolution(DeepLinkDestination.Unknown(""))
        }

        val allowedHost = webHost.trim().lowercase().ifEmpty { WEB_HOST }
        val normalizedForRust = normalizeForkHostOrNull(trimmed, allowedHost)
            ?: return DeepLinkResolution(DeepLinkDestination.Unknown(trimmed))

        // 1. Authoritative Rust deep-link parser (all 15 canonical patterns, Universal Links,
        //    warm rewrites, bounds validation, traversal checks, and forbidden-route blocking).
        val parsed = runCatching {
            if (isInitial) {
                engine.parseDeepLink(normalizedForRust)
            } else {
                engine.parseDeepLinkWithContext(normalizedForRust, false)
            }
        }.getOrNull()

        if (parsed != null) {
            val mapped = mapFfiRoute(parsed.route, trimmed)
            return DeepLinkResolution(destination = mapped, parsed = parsed)
        }

        // 2. Thin Android shell-only shortcuts for top-level tab roots (`bayaan://`,
        //    `bayaan://home|surahs|search|collection|settings`), bare `bayaan://mushaf`, and extra
        //    Collection sections (`loved|bookmarks|highlights|notes|favorite-reciters|uploads`) —
        //    strictly guarded by Rust `shellIsForbiddenRoute`.
        val shellShortcut = resolveShellShortcutOrNull(trimmed, allowedHost, engine)
        return DeepLinkResolution(destination = shellShortcut ?: DeepLinkDestination.Unknown(trimmed))
    }

    /** Convenience overload returning only [DeepLinkDestination] using an explicit Rust [engine]. */
    fun parseWithEngine(
        raw: String?,
        engine: BayaanEngineInterface,
        isInitial: Boolean = true,
        webHost: String = activeWebHost(),
    ): DeepLinkDestination = resolveWithEngine(
        raw = raw,
        engine = engine,
        isInitial = isInitial,
        webHost = webHost,
    ).destination

    /**
     * Parses [raw] via the attached live Rust engine (or a lazily opened in-memory Rust engine in
     * pure JVM tests when [engine] is omitted).
     */
    fun parse(
        raw: String?,
        webHost: String = activeWebHost(),
        engine: BayaanEngineInterface? = null,
        isInitial: Boolean = true,
    ): DeepLinkDestination {
        val resolvedEngine = engine ?: resolveEngineOrNull()
            ?: return DeepLinkDestination.Unknown(raw?.trim().orEmpty())
        return parseWithEngine(
            raw = raw,
            engine = resolvedEngine,
            isInitial = isInitial,
            webHost = webHost,
        )
    }

    /** Maps a Rust [FfiDeepLinkRoute] exhaustively into [DeepLinkDestination]. */
    fun mapFfiRoute(route: FfiDeepLinkRoute, raw: String = ""): DeepLinkDestination = when (route) {
        FfiDeepLinkRoute.Player -> DeepLinkDestination.Player
        FfiDeepLinkRoute.AdhkarPlaying -> DeepLinkDestination.AdhkarPlaying
        FfiDeepLinkRoute.AdhkarRoot -> DeepLinkDestination.Adhkar(category = null, dhikrId = null)
        is FfiDeepLinkRoute.AdhkarCategory -> {
            val isSaved = route.superId.equals("saved", ignoreCase = true)
            DeepLinkDestination.Adhkar(
                category = route.superId,
                dhikrId = route.focusDhikrId,
                openSaved = isSaved,
                focusOnly = route.focusDhikrId != null,
            )
        }
        is FfiDeepLinkRoute.AdhkarReader -> {
            val isSaved = route.superId.equals("saved", ignoreCase = true)
            DeepLinkDestination.Adhkar(
                category = route.superId,
                dhikrId = route.dhikrId,
                openSaved = isSaved,
            )
        }
        is FfiDeepLinkRoute.MushafPage -> DeepLinkDestination.Mushaf(
            page = route.page.toInt(),
            rewayah = null,
            themeHint = route.theme,
        )
        is FfiDeepLinkRoute.MushafQuery -> {
            val mappedRewayah = route.rewayah?.toAppModel()
            when {
                route.surah != null -> DeepLinkDestination.Quran(
                    surah = route.surah.toInt(),
                    ayah = route.ayah?.toInt(),
                    rewayah = mappedRewayah,
                    themeHint = route.theme,
                )
                !route.anchor.isNullOrBlank() -> {
                    val anchorVerse = VerseKey.parse(route.anchor)
                    if (anchorVerse != null) {
                        DeepLinkDestination.Quran(
                            surah = anchorVerse.surah,
                            ayah = anchorVerse.ayah,
                            rewayah = mappedRewayah,
                            themeHint = route.theme,
                        )
                    } else {
                        DeepLinkDestination.Mushaf(
                            page = route.page?.toInt(),
                            rewayah = mappedRewayah,
                            themeHint = route.theme,
                        )
                    }
                }
                else -> DeepLinkDestination.Mushaf(
                    page = route.page?.toInt(),
                    rewayah = mappedRewayah,
                    themeHint = route.theme,
                )
            }
        }
        // `quran/...` links are shared between people, so they open in the reader's own rewayah, as in
        // app/quran/[surah].tsx and [surah]/[ayah].tsx. Their `word` is no word to study either: it
        // tells which part of a split verse was shared (anchorShareUrl in utils/shareUtils.ts).
        is FfiDeepLinkRoute.QuranSurah -> DeepLinkDestination.Quran(
            surah = route.surah.toInt(),
            ayah = route.ayah?.toInt(),
            themeHint = route.theme,
        )
        is FfiDeepLinkRoute.QuranVerse -> DeepLinkDestination.Quran(
            surah = route.surah.toInt(),
            ayah = route.ayah.toInt(),
            themeHint = route.theme,
        )
        is FfiDeepLinkRoute.ReciterRecitation -> DeepLinkDestination.Reciter(
            slug = route.slug,
            surah = route.surah.toInt(),
            rewayah = route.rewayahId,
            startSeconds = route.startSeconds?.toInt(),
        )
        is FfiDeepLinkRoute.ReciterProfile -> DeepLinkDestination.Reciter(
            slug = route.slug,
        )
        FfiDeepLinkRoute.CollectionDownloads -> DeepLinkDestination.CollectionSection("downloads")
        FfiDeepLinkRoute.CollectionPlaylists -> DeepLinkDestination.CollectionSection("playlists")
        is FfiDeepLinkRoute.ShareExtensionHandoff -> DeepLinkDestination.ShareExtensionHandoff(
            defaultsKey = route.defaultsKey,
            nonce = route.nonce,
            redirectType = route.redirectType,
        )
        FfiDeepLinkRoute.DevRecitationSpike -> {
            // Disabled in production Android parity (`RECITATION_AVAILABLE = false`).
            DeepLinkDestination.Unknown(raw)
        }
        is FfiDeepLinkRoute.WidgetAction -> DeepLinkDestination.WidgetAction(route.command)
    }

    /**
     * Builds the canonical `bayaan://...` URI for [destination] strictly via Rust
     * [BayaanEngineInterface.buildDeepLinkUrl] for all canonical FFI routes (and `$SCHEME://...`
     * for Android shell tab shortcuts), or `null` for [DeepLinkDestination.Unknown].
     */
    fun toUri(
        destination: DeepLinkDestination,
        engine: BayaanEngineInterface? = null,
    ): String? {
        if (destination is DeepLinkDestination.Unknown) return null
        val ffiRoute = toFfiRouteOrNull(destination)
        if (ffiRoute != null) {
            val resolvedEngine = engine ?: resolveEngineOrNull()
            if (resolvedEngine != null) {
                return runCatching { resolvedEngine.buildDeepLinkUrl(ffiRoute) }.getOrNull()
            }
        }
        return when (destination) {
            DeepLinkDestination.Home -> "$SCHEME://home"
            DeepLinkDestination.Surahs -> "$SCHEME://surahs"
            DeepLinkDestination.Search -> "$SCHEME://search"
            DeepLinkDestination.Collection -> "$SCHEME://collection"
            is DeepLinkDestination.CollectionSection -> {
                val section = destination.section.trim().lowercase().takeIf { it in COLLECTION_SECTIONS }
                if (section != null) "$SCHEME://collection/$section" else "$SCHEME://collection"
            }
            DeepLinkDestination.Settings -> "$SCHEME://settings"
            DeepLinkDestination.Player -> "$SCHEME://player"
            DeepLinkDestination.AdhkarPlaying -> "$SCHEME://adhkar-playing"
            is DeepLinkDestination.Mushaf -> {
                val page = destination.page?.takeIf { it in MIN_PAGE..MAX_PAGE }
                if (page != null) "$SCHEME://mushaf/$page" else "$SCHEME://mushaf"
            }
            is DeepLinkDestination.Adhkar -> buildString {
                append("$SCHEME://adhkar")
                val cat = destination.category?.trim()?.takeIf { it.isNotEmpty() }
                    ?: if (destination.openSaved) "saved" else null
                if (cat != null) {
                    append('/').append(cat)
                    destination.dhikrId?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        append(if (destination.focusOnly) "?dhikr=" else "/").append(it)
                    }
                }
            }
            is DeepLinkDestination.Quran -> buildString {
                val s = destination.surah.coerceIn(MIN_SURAH, MAX_SURAH)
                append("$SCHEME://quran/").append(s)
                destination.ayah?.takeIf { it >= 1 }?.let { append('/').append(it) }
            }
            is DeepLinkDestination.Reciter -> buildString {
                append("$SCHEME://reciter/").append(destination.slug)
                destination.surah?.takeIf { it in MIN_SURAH..MAX_SURAH }?.let { append('/').append(it) }
                val params = buildList {
                    destination.rewayah?.takeIf { it.isNotBlank() }?.let { add("rewayah=$it") }
                    destination.startSeconds?.takeIf { it > 0 }?.let { add("t=$it") }
                }
                if (params.isNotEmpty()) append('?').append(params.joinToString("&"))
            }
            is DeepLinkDestination.ShareExtensionHandoff -> "$SCHEME://dataUrl=${destination.defaultsKey}"
            is DeepLinkDestination.WidgetAction -> null
            is DeepLinkDestination.Unknown -> null
        }
    }

    /**
     * Builds the canonical `https://app.thebayaan.com/...` Universal Link strictly via Rust
     * [BayaanEngineInterface.buildUniversalLinkUrl], or `null` for app-internal destinations.
     */
    fun toUniversalLinkUrl(
        destination: DeepLinkDestination,
        engine: BayaanEngineInterface? = null,
    ): String? {
        val ffiRoute = toFfiRouteOrNull(destination) ?: return null
        val resolvedEngine = engine ?: resolveEngineOrNull() ?: return null
        return runCatching { resolvedEngine.buildUniversalLinkUrl(ffiRoute) }.getOrNull()
    }

    private fun toFfiRouteOrNull(destination: DeepLinkDestination): FfiDeepLinkRoute? = when (destination) {
        DeepLinkDestination.Player -> FfiDeepLinkRoute.Player
        DeepLinkDestination.AdhkarPlaying -> FfiDeepLinkRoute.AdhkarPlaying
        is DeepLinkDestination.Adhkar -> {
            val cat = destination.category?.trim()?.takeIf { it.isNotEmpty() }
                ?: if (destination.openSaved) "saved" else null
            val dhikr = destination.dhikrId?.trim()?.takeIf { it.isNotEmpty() }
            when {
                cat == null -> FfiDeepLinkRoute.AdhkarRoot
                dhikr == null -> FfiDeepLinkRoute.AdhkarCategory(superId = cat, focusDhikrId = null)
                destination.focusOnly -> FfiDeepLinkRoute.AdhkarCategory(superId = cat, focusDhikrId = dhikr)
                else -> FfiDeepLinkRoute.AdhkarReader(superId = cat, dhikrId = dhikr)
            }
        }
        is DeepLinkDestination.Mushaf -> {
            val page = destination.page?.takeIf { it in MIN_PAGE..MAX_PAGE } ?: return null
            if (destination.rewayah != null) {
                FfiDeepLinkRoute.MushafQuery(
                    page = page.toUShort(),
                    surah = null,
                    ayah = null,
                    anchor = null,
                    rewayah = destination.rewayah.toFfi(),
                    theme = destination.themeHint,
                )
            } else {
                FfiDeepLinkRoute.MushafPage(
                    page = page.toUShort(),
                    theme = destination.themeHint,
                )
            }
        }
        is DeepLinkDestination.Quran -> {
            val surah = destination.surah.takeIf { it in MIN_SURAH..MAX_SURAH } ?: return null
            val ayah = destination.ayah?.takeIf { it >= 1 }
            if (ayah != null) {
                FfiDeepLinkRoute.QuranVerse(
                    surah = surah.toUShort(),
                    ayah = ayah.toUShort(),
                    rewayah = destination.rewayah?.toFfi(),
                    word = destination.wordPosition?.takeIf { it >= 1 }?.toUShort(),
                    theme = destination.themeHint,
                )
            } else {
                FfiDeepLinkRoute.QuranSurah(
                    surah = surah.toUShort(),
                    ayah = null,
                    rewayah = destination.rewayah?.toFfi(),
                    theme = destination.themeHint,
                )
            }
        }
        is DeepLinkDestination.Reciter -> {
            val slug = destination.slug.trim().takeIf { it.isNotEmpty() } ?: return null
            val surah = destination.surah?.takeIf { it in MIN_SURAH..MAX_SURAH }
            if (surah != null) {
                FfiDeepLinkRoute.ReciterRecitation(
                    slug = slug,
                    surah = surah.toUShort(),
                    rewayahId = destination.rewayah?.takeIf { it.isNotBlank() },
                    startSeconds = destination.startSeconds?.takeIf { it > 0 }?.toUInt(),
                )
            } else {
                FfiDeepLinkRoute.ReciterProfile(slug = slug)
            }
        }
        is DeepLinkDestination.CollectionSection -> when (destination.section.trim().lowercase()) {
            "downloads" -> FfiDeepLinkRoute.CollectionDownloads
            "playlists" -> FfiDeepLinkRoute.CollectionPlaylists
            else -> null
        }
        is DeepLinkDestination.ShareExtensionHandoff -> FfiDeepLinkRoute.ShareExtensionHandoff(
            defaultsKey = destination.defaultsKey,
            nonce = destination.nonce,
            redirectType = destination.redirectType,
        )
        is DeepLinkDestination.WidgetAction -> FfiDeepLinkRoute.WidgetAction(destination.command)
        DeepLinkDestination.Home,
        DeepLinkDestination.Surahs,
        DeepLinkDestination.Search,
        DeepLinkDestination.Collection,
        DeepLinkDestination.Settings,
        is DeepLinkDestination.Unknown,
        -> null
    }

    /**
     * Enforces fork-configured [allowedHost] for `https://` Universal Links when a fork overrides
     * `BuildConfig.ASSOCIATED_DOMAIN` to a custom domain outside Rust's default trusted hosts.
     */
    private fun normalizeForkHostOrNull(raw: String, allowedHost: String): String? {
        val schemeEnd = raw.indexOf("://")
        if (schemeEnd <= 0) return null
        val scheme = raw.substring(0, schemeEnd).lowercase()
        if (scheme != "https") return raw

        val afterScheme = raw.substring(schemeEnd + 3)
        val delimIdx = afterScheme.indexOfFirst { it == '/' || it == '?' || it == '#' }
        val authority = if (delimIdx >= 0) afterScheme.substring(0, delimIdx) else afterScheme
        val rest = if (delimIdx >= 0) afterScheme.substring(delimIdx) else ""
        if (authority.contains('@') || authority.contains(':')) return null

        val hostLower = authority.lowercase()
        val isCustomForkHost = allowedHost !in DEFAULT_TRUSTED_WEB_HOSTS
        return if (isCustomForkHost) {
            if (hostLower == allowedHost) "https://$WEB_HOST$rest" else null
        } else {
            raw
        }
    }

    private fun resolveShellShortcutOrNull(
        raw: String,
        allowedHost: String,
        engine: BayaanEngineInterface,
    ): DeepLinkDestination? {
        val withoutFragment = raw.substringBefore('#')
        val schemeEnd = withoutFragment.indexOf("://")
        if (schemeEnd <= 0) return null
        val scheme = withoutFragment.substring(0, schemeEnd).lowercase()
        val afterScheme = withoutFragment.substring(schemeEnd + 3)
        val beforeQuery = afterScheme.substringBefore('?')
        val queryPart = afterScheme.substringAfter('?', "")

        if (scheme == "https") {
            val authority = beforeQuery.substringBefore('/')
            if (authority.contains('@') || authority.contains(':')) return null
            val hostLower = authority.lowercase()
            val hostAllowed = if (allowedHost !in DEFAULT_TRUSTED_WEB_HOSTS) {
                hostLower == allowedHost
            } else {
                hostLower in DEFAULT_TRUSTED_WEB_HOSTS
            }
            if (!hostAllowed) return null
            val pathOnly = beforeQuery.substringAfter('/', "").trim('/')
            return if (pathOnly.isEmpty() && queryPart.isEmpty()) DeepLinkDestination.Home else null
        }

        if (scheme != SCHEME && scheme != DEV_SCHEME) return null

        if (runCatching { engine.shellIsForbiddenRoute(beforeQuery) }.getOrDefault(false)) {
            return null
        }

        val segments = beforeQuery.split('/').filter { it.isNotEmpty() }
        if (segments.isEmpty()) return DeepLinkDestination.Home

        val first = segments[0].lowercase()
        return when {
            first == "home" && segments.size == 1 -> DeepLinkDestination.Home
            first == "surahs" && segments.size == 1 -> DeepLinkDestination.Surahs
            first == "search" && segments.size == 1 -> DeepLinkDestination.Search
            first == "settings" && segments.size == 1 -> DeepLinkDestination.Settings
            first == "mushaf" && segments.size == 1 && queryPart.isEmpty() ->
                DeepLinkDestination.Mushaf(page = null)
            first == "collection" && segments.size == 1 -> DeepLinkDestination.Collection
            first == "collection" && segments.size == 2 -> {
                val section = segments[1].lowercase()
                if (section in COLLECTION_SECTIONS) {
                    DeepLinkDestination.CollectionSection(section)
                } else {
                    null
                }
            }
            else -> null
        }
    }

    private fun resolveEngineOrNull(): BayaanEngineInterface? =
        runCatching { attachedEngineProvider?.invoke() }.getOrNull() ?: fallbackInMemoryEngine
}
