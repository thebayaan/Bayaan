package com.bayaan.nativeapp.media.car

import android.app.Application
import android.content.Context
import android.content.pm.ProviderInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCarArtwork
import com.bayaan.core.ffi.FfiCarBrowseTarget
import com.bayaan.core.ffi.FfiCarCompletionStatus
import com.bayaan.core.ffi.FfiCarIconName
import com.bayaan.core.ffi.FfiCarItem
import com.bayaan.core.ffi.FfiCarItemAction
import com.bayaan.core.ffi.FfiCarList
import com.bayaan.core.ffi.FfiCarReciter
import com.bayaan.core.ffi.FfiCarSection
import com.bayaan.core.ffi.FfiCarSectionStyle
import com.bayaan.core.ffi.FfiCarSnapshot
import com.bayaan.core.ffi.FfiCarTabKind
import com.bayaan.core.models.AdhkarTimeWindow
import com.bayaan.nativeapp.media.RemoteCapabilitiesMapper
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.file.Files
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Exhaustive JVM + Robolectric verification of [CarArtworkKeys] and [CarArtworkProvider]:
 * - Strict path-traversal rejection (`..`, `/`, `\`, `%2e`, `%2f`, null bytes `\u0000`, multi-segment URIs).
 * - `.png` and `-light.png` Surah artwork serving from `surahArtworkBase` + local SHA-256 LRU cache.
 * - Read-only enforcement (`mode != "r"` rejected; `query`/`insert`/`delete`/`update` no-op).
 * - SSRF allowlist protection (only HTTPS URLs in live snapshot or Now Playing are downloadable).
 * - Pipe-streamed 256×256 PNG rendering for all 7 icon tiles (dark + light + playlist hex) and monogram tiles.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class)
class CarArtworkKeysAndProviderTest {

    private lateinit var context: Context
    private lateinit var provider: CarArtworkProvider
    private lateinit var authority: String

    @Before
    fun setUp() {
        CarArtworkProvider.resetForTest()
        CarSnapshotStore.clearDiskCacheForTest()
        CarSnapshotStore.active = null
        context = ApplicationProvider.getApplicationContext()
        authority = "${context.packageName}${CarArtworkProvider.AUTHORITY_SUFFIX}"
        val info = ProviderInfo().apply {
            this.authority = this@CarArtworkKeysAndProviderTest.authority
            this.exported = true
        }
        provider = Robolectric.buildContentProvider(CarArtworkProvider::class.java)
            .create(info)
            .get()
        File(context.cacheDir, CarArtworkProvider.CACHE_SUBDIR).deleteRecursively()
    }

    @After
    fun tearDown() {
        CarArtworkProvider.resetForTest()
        CarSnapshotStore.clearDiskCacheForTest()
        CarSnapshotStore.active = null
        File(context.cacheDir, CarArtworkProvider.CACHE_SUBDIR).deleteRecursively()
    }

    // ── 1. Key Validation & Strict Path-Traversal Rejection ──────────────────

    @Test
    fun surahKeysAcceptDarkAndLight1To114AndRejectInvalidFormats() {
        assertEquals(ArtworkKey.Surah(1, isLight = false), CarArtworkKeys.parseKey("surah-1"))
        assertEquals(ArtworkKey.Surah(114, isLight = false), CarArtworkKeys.parseKey("surah-114"))
        assertEquals(ArtworkKey.Surah(18, isLight = true), CarArtworkKeys.parseKey("surah-18-light"))
        assertEquals(ArtworkKey.Surah(114, isLight = true), CarArtworkKeys.parseKey("surah-114-light"))

        listOf(
            "surah-0",
            "surah-0-light",
            "surah-115",
            "surah-115-light",
            "surah-018",
            "surah-018-light",
            "surah--1",
            "surah-1.png",
            "surah-1-dark",
            "surah-\u0661\u0668",
            "surah-\u0661",
            "surah-18/../1",
            "surah-18\u0000",
        ).forEach { key ->
            assertNull("Expected invalid surah key '$key' to be rejected", CarArtworkKeys.parseKey(key))
        }
    }

    @Test
    fun payloadKeysAndProviderRejectAllPathTraversalAndNullByteVectors() {
        assertNotNull(CarArtworkKeys.parseKey("url-aHR0cHM6Ly9leGFtcGxlLmNvbQ"))
        assertNotNull(CarArtworkKeys.parseKey("tile-QUJ8I2ZmMA"))
        assertNotNull(CarArtworkKeys.parseKey("asset-a_b-c"))
        assertNotNull(CarArtworkKeys.parseKey("url-" + "a".repeat(2048)))
        assertNull(CarArtworkKeys.parseKey("url-" + "a".repeat(2049)))

        val traversalKeys = listOf(
            "..",
            "../",
            "../../etc/passwd",
            "url-../x",
            "url-a/b",
            "url-a\\b",
            "url-..%2Fx",
            "url-..%2fx",
            "url-%2e%2e",
            "url-a.b",
            "url-",
            "tile-a b",
            "other-abc",
            "-abc",
            "",
            "url-a\u0000b",
            "surah-1\u0000.png",
            "icon-../loved",
            "icon-loved/../../etc/passwd",
            "asset-../../AndroidManifest.xml",
        )
        traversalKeys.forEach { badKey ->
            assertNull("parseKey must reject '$badKey'", CarArtworkKeys.parseKey(badKey))
        }
        assertNull(CarArtworkKeys.parseKey(null))

        val traversalUris = listOf(
            Uri.parse("content://$authority/.."),
            Uri.parse("content://$authority/../secret"),
            Uri.parse("content://$authority/../../etc/passwd"),
            Uri.parse("content://$authority/..%2F..%2Fetc%2Fpasswd"),
            Uri.parse("content://$authority/%2e%2e/surah-1"),
            Uri.parse("content://$authority/surah-18/../../etc/passwd"),
            Uri.parse("content://$authority/surah-18/extra"),
            Uri.parse("content://$authority/surah-1%00.png"),
            Uri.parse("content://$authority/url-a%5Cb"),
            Uri.parse("content://$authority//surah-1"),
            Uri.parse("content://$authority/"),
            Uri.parse("content://$authority"),
        )
        traversalUris.forEach { badUri ->
            assertNull("getType must reject '$badUri'", provider.getType(badUri))
            assertNull("openFile must reject '$badUri'", provider.openFile(badUri, "r"))
        }
    }

    @Test
    fun iconKeysValidate7CanonicalIconsLightVariantAndPlaylistHexOnly() {
        assertEquals(ArtworkKey.Icon("loved", null, false), CarArtworkKeys.parseKey("icon-loved"))
        assertEquals(ArtworkKey.Icon("loved", null, true), CarArtworkKeys.parseKey("icon-loved-light"))
        assertEquals(ArtworkKey.Icon("reciters", null, false), CarArtworkKeys.parseKey("icon-reciters"))
        assertEquals(ArtworkKey.Icon("uploads", null, true), CarArtworkKeys.parseKey("icon-uploads-light"))
        assertEquals(ArtworkKey.Icon("playlist", null, false), CarArtworkKeys.parseKey("icon-playlist"))
        assertEquals(ArtworkKey.Icon("playlist", "22C55E", false), CarArtworkKeys.parseKey("icon-playlist-22C55E"))

        listOf(
            "icon-",
            "icon-launcher",
            "icon-loved-22C55E",
            "icon-uploads-8B5CF6",
            "icon-playlist-light",
            "icon-playlist-22C55",
            "icon-playlist-22C55EE",
            "icon-playlist-GGGGGG",
            "icon-../loved",
            "icon-car_icon_loved",
            "icon-Loved",
            "icon-upload",
        ).forEach { bad ->
            assertNull("Expected icon key '$bad' to be rejected", CarArtworkKeys.parseKey(bad))
        }

        assertEquals("icon-loved", CarArtworkKeys.iconKey("loved", "#FF0000"))
        assertEquals("icon-loved-light", CarArtworkKeys.iconKey("loved", "#FF0000", isLight = true))
        assertEquals("icon-playlist-22C55E", CarArtworkKeys.iconKey("playlist", "#22c55e"))
        assertEquals("icon-playlist", CarArtworkKeys.iconKey("playlist", "not-hex"))
        assertNull(CarArtworkKeys.iconKey("launcher", null))
    }

    @Test
    fun surahUrlServesDarkPngAndLightPngFromSnapshotBaseWithStrictHttpsValidation() {
        assertEquals(
            "https://cdn.fork.example/surah/18.png",
            CarArtworkKeys.surahUrl("https://cdn.fork.example/surah/", 18, isLight = false),
        )
        assertEquals(
            "https://cdn.fork.example/surah/18-light.png",
            CarArtworkKeys.surahUrl("https://cdn.fork.example/surah/", 18, isLight = true),
        )
        val fallbackDark = "${CarArtworkKeys.DEFAULT_SURAH_BASE}18.png"
        val fallbackLight = "${CarArtworkKeys.DEFAULT_SURAH_BASE}18-light.png"
        listOf(
            null,
            "",
            "http://cdn.fork.example/surah/",
            "https://cdn.fork.example/surah",
            "https://cdn.fork.example/surah/?x=1",
            "https://cdn.fork.example/a b/",
            "https://cdn.fork.example/../x/",
            "file:///data/",
            "https:///",
        ).forEach { badBase ->
            assertEquals("Dark fallback for '$badBase'", fallbackDark, CarArtworkKeys.surahUrl(badBase, 18, isLight = false))
            assertEquals("Light fallback for '$badBase'", fallbackLight, CarArtworkKeys.surahUrl(badBase, 18, isLight = true))
        }
    }

    // ── 2. Provider Read-Only, Caching, Dark/Light Surah PNG & SSRF Defense ─

    @Test
    fun providerIsStrictlyReadOnly() {
        val validUri = Uri.parse("content://$authority/icon-loved")
        assertEquals("image/png", provider.getType(validUri))
        assertNull(provider.openFile(validUri, "w"))
        assertNull(provider.openFile(validUri, "rw"))
        assertNull(provider.openFile(validUri, "wa"))
        assertNull(provider.query(validUri, null, null, null, null))
        assertNull(provider.insert(validUri, null))
        assertEquals(0, provider.delete(validUri, null, null))
        assertEquals(0, provider.update(validUri, null, null, null))
    }

    @Test
    fun providerServesAndCachesDarkAndLightSurahPngsDistinctly() {
        val requestedUrls = mutableListOf<String>()
        val darkPng = makeTestPngBytes(width = 512, height = 512, color = Color.rgb(12, 34, 56))
        val lightPng = makeTestPngBytes(width = 512, height = 512, color = Color.rgb(240, 236, 224))

        CarArtworkProvider.setFetcherForTest { url ->
            requestedUrls += url
            when {
                url.endsWith("/18.png") -> darkPng
                url.endsWith("/18-light.png") -> lightPng
                else -> null
            }
        }

        val darkUri = CarArtworkProvider.uriFor(FfiCarArtwork.Surah(18u), isLight = false)!!
        val lightUri = CarArtworkProvider.uriFor(FfiCarArtwork.Surah(18u), isLight = true)!!
        assertEquals("content://$authority/surah-18", darkUri.toString())
        assertEquals("content://$authority/surah-18-light", lightUri.toString())

        // First dark request fetches https://cdn.thebayaan.com/assets/car/surah/18.png and caches on disk.
        val darkBmp1 = openAndDecodeBitmap(darkUri)
        assertEquals(CarArtworkKeys.SIZE, darkBmp1.width)
        assertEquals(CarArtworkKeys.SIZE, darkBmp1.height)
        assertEquals(listOf("${CarArtworkKeys.DEFAULT_SURAH_BASE}18.png"), requestedUrls)

        // Second dark request serves directly from local SHA-256 disk cache without hitting fetcher again.
        val darkBmp2 = openAndDecodeBitmap(darkUri)
        assertEquals(CarArtworkKeys.SIZE, darkBmp2.width)
        assertEquals(1, requestedUrls.size)

        // Light variant fetches https://cdn.thebayaan.com/assets/car/surah/18-light.png into a distinct cache file.
        val lightBmp = openAndDecodeBitmap(lightUri)
        assertEquals(CarArtworkKeys.SIZE, lightBmp.width)
        assertEquals(CarArtworkKeys.SIZE, lightBmp.height)
        assertEquals(
            listOf(
                "${CarArtworkKeys.DEFAULT_SURAH_BASE}18.png",
                "${CarArtworkKeys.DEFAULT_SURAH_BASE}18-light.png",
            ),
            requestedUrls,
        )
        assertNotEquals(
            "Dark and light cached surah cards must have distinct colors",
            darkBmp1.getPixel(128, 128),
            lightBmp.getPixel(128, 128),
        )

        val cachedFiles = File(context.cacheDir, CarArtworkProvider.CACHE_SUBDIR)
            .listFiles()
            ?.filter { it.name.endsWith(".png") }
            .orEmpty()
        assertEquals("Expected exactly 2 distinct SHA-256 PNG files on disk", 2, cachedFiles.size)
        cachedFiles.forEach { file ->
            assertTrue(
                "Cache file must be SHA-256 hex: ${file.name}",
                Regex("^[0-9a-f]{64}\\.png$").matches(file.name),
            )
        }
    }

    @Test
    fun providerEnforcesSsrfAllowlistForUrlArtwork() {
        val allowedHttps = "https://cdn.thebayaan.com/reciters/alafasy.png"
        val unallowedHttps = "https://evil.example.com/exfil.png"
        val insecureHttp = "http://cdn.thebayaan.com/reciters/alafasy.png"
        val fetched = mutableListOf<String>()

        CarArtworkProvider.setFetcherForTest { url ->
            fetched += url
            makeTestPngBytes(300, 300, Color.rgb(30, 120, 90))
        }

        // Write a disk snapshot containing ONLY allowedHttps + insecureHttp.
        val snapDir = CarSnapshotStore.snapshotDirectory(context).apply { mkdirs() }
        File(snapDir, CarSnapshotStore.SNAPSHOT_FILENAME).writeText(
            """
            {
              "version": 1,
              "surahArtworkBase": "https://cdn.thebayaan.com/assets/car/surah/",
              "home": { "sections": [] },
              "library": [],
              "lists": {},
              "reciters": [
                { "id": "r1", "name": "Reciter", "isFavorite": false, "artwork": { "kind": "url", "url": "$allowedHttps" }, "rewayat": [] },
                { "id": "r2", "name": "Bad", "isFavorite": false, "artwork": { "kind": "url", "url": "$insecureHttp" }, "rewayat": [] }
              ],
              "surahs": [],
              "juz": [],
              "downloadedKeys": []
            }
            """.trimIndent(),
        )

        // Unallowed external HTTPS URL is blocked before reaching fetcher.
        val evilUri = CarArtworkProvider.uriFor(FfiCarArtwork.Url(unallowedHttps))!!
        assertNull(provider.openFile(evilUri, "r"))
        assertTrue("Fetcher must NOT be called for non-allowlisted URL", fetched.isEmpty())

        // Insecure HTTP URL is blocked even when present in snapshot.
        val httpUri = CarArtworkProvider.uriFor(FfiCarArtwork.Url(insecureHttp))!!
        assertNull(provider.openFile(httpUri, "r"))
        assertTrue("Fetcher must NOT be called for HTTP URL", fetched.isEmpty())

        // Allowlisted HTTPS URL downloads and decodes to 256×256 PNG.
        val okUri = CarArtworkProvider.uriFor(FfiCarArtwork.Url(allowedHttps))!!
        val bmp = openAndDecodeBitmap(okUri)
        assertEquals(CarArtworkKeys.SIZE, bmp.width)
        assertEquals(CarArtworkKeys.SIZE, bmp.height)
        assertEquals(listOf(allowedHttps), fetched)
    }

    @Test
    fun providerStreamsCrisp256x256PngForAllIconsAndMonogramTiles() {
        val allIcons = listOf(
            FfiCarIconName.LOVED,
            FfiCarIconName.PLAYLISTS,
            FfiCarIconName.DOWNLOADS,
            FfiCarIconName.UPLOADS,
            FfiCarIconName.RECITERS,
            FfiCarIconName.RANDOM,
        )
        for (icon in allIcons) {
            val darkUri = CarArtworkProvider.uriFor(FfiCarArtwork.Icon(icon, null), isLight = false)!!
            val lightUri = CarArtworkProvider.uriFor(FfiCarArtwork.Icon(icon, null), isLight = true)!!
            val darkBmp = openAndDecodeBitmap(darkUri)
            val lightBmp = openAndDecodeBitmap(lightUri)
            assertEquals("Width mismatch for $darkUri", CarArtworkKeys.SIZE, darkBmp.width)
            assertEquals("Height mismatch for $darkUri", CarArtworkKeys.SIZE, darkBmp.height)
            assertEquals("Width mismatch for $lightUri", CarArtworkKeys.SIZE, lightBmp.width)
            assertEquals("Height mismatch for $lightUri", CarArtworkKeys.SIZE, lightBmp.height)
            // Outer corner (2, 2) must be transparent due to exact 12/46 rounded tile clip (radius = 67px).
            assertEquals("Expected transparent rounded corner for $darkUri", 0, Color.alpha(darkBmp.getPixel(2, 2)))
            assertEquals("Expected transparent rounded corner for $lightUri", 0, Color.alpha(lightBmp.getPixel(2, 2)))
            // Dark vs light tiles must have distinct inner background colors (#1C1C1F vs #F4F4F6).
            assertNotEquals(
                "Expected distinct dark vs light backgrounds for $icon",
                darkBmp.getPixel(40, 40),
                lightBmp.getPixel(40, 40),
            )
        }

        val tintedPlaylistUri = CarArtworkProvider.uriFor(FfiCarArtwork.Icon(FfiCarIconName.PLAYLIST, "#22C55E"), isLight = false)!!
        val playlistBmp = openAndDecodeBitmap(tintedPlaylistUri)
        assertEquals(CarArtworkKeys.SIZE, playlistBmp.width)
        assertEquals(CarArtworkKeys.SIZE, playlistBmp.height)
        assertEquals(0, Color.alpha(playlistBmp.getPixel(2, 2)))

        val monogramUri = CarArtworkProvider.uriFor(FfiCarArtwork.Monogram("MA", "#0F766E"))!!
        val monoBmp = openAndDecodeBitmap(monogramUri)
        assertEquals(CarArtworkKeys.SIZE, monoBmp.width)
        assertEquals(CarArtworkKeys.SIZE, monoBmp.height)
    }

    // ── 3. Pure Decode Safety, Grapheme Truncation, Allowlist & LRU Math ────

    @Test
    fun pureArtworkHelpersMatchContract() {
        val hash18 = CarArtworkKeys.fileNameFor("surah-18")
        assertTrue(Regex("^[0-9a-f]{64}\\.png$").matches(hash18))
        assertEquals(hash18, CarArtworkKeys.fileNameFor("surah-18"))
        assertNotEquals(hash18, CarArtworkKeys.fileNameFor("surah-19"))

        assertEquals(4, CarArtworkKeys.sampleSize(1200, 1200))
        assertEquals(1, CarArtworkKeys.sampleSize(256, 256))
        assertEquals(2, CarArtworkKeys.sampleSize(600, 2000))
        assertEquals(1, CarArtworkKeys.sampleSize(0, 0))

        assertEquals(Triple(100, 0, 200), CarArtworkKeys.centerSquare(400, 200))
        assertEquals(Triple(0, 50, 100), CarArtworkKeys.centerSquare(100, 200))

        assertEquals("", CarArtworkKeys.tileText(""))
        assertEquals("", CarArtworkKeys.tileText("   "))
        assertEquals("abc", CarArtworkKeys.tileText("abcdef"))
        assertEquals("e\u0301ab", CarArtworkKeys.tileText("e\u0301abc"))

        assertEquals("a|b" to "#112233", CarArtworkKeys.parseTile("a|b|#112233"))
        assertEquals("ab" to "#333333", CarArtworkKeys.parseTile("ab|notacolor"))
        assertEquals("ab" to "#333333", CarArtworkKeys.parseTile("ab"))

        assertTrue(CarArtworkKeys.isDecodable(1200, 1200))
        assertTrue(CarArtworkKeys.isDecodable(400, 100))
        assertFalse(CarArtworkKeys.isDecodable(401, 100))
        assertFalse(CarArtworkKeys.isDecodable(20_000, 20_000))
        assertFalse(CarArtworkKeys.isDecodable(0, 10))

        val files = listOf("a" to (3L to 10L), "b" to (1L to 10L), "c" to (2L to 10L))
        assertEquals(listOf("b"), CarArtworkKeys.evictionOrder(files, maxFiles = 2, maxBytes = 1000))
        assertEquals(listOf("b", "c"), CarArtworkKeys.evictionOrder(files, maxFiles = 10, maxBytes = 10))
        assertEquals(emptyList<String>(), CarArtworkKeys.evictionOrder(files, maxFiles = 3, maxBytes = 30))

        assertTrue(CarArtworkKeys.isHttps("https://a.com/x.png"))
        assertFalse(CarArtworkKeys.isHttps("http://a.com/x.png"))
        assertFalse(CarArtworkKeys.isHttps("file:///etc/passwd"))

        // Allowed URLs from typed FfiCarSnapshot + nowPlayingArtwork
        fun browseItem(id: String, artwork: FfiCarArtwork) = FfiCarItem(
            id = id,
            title = "t",
            subtitle = null,
            artwork = artwork,
            progress = null,
            duration = null,
            completionStatus = FfiCarCompletionStatus.NOT_PLAYED,
            isDownloaded = false,
            action = FfiCarItemAction.Browse(FfiCarBrowseTarget.List("x")),
        )
        val snap = FfiCarSnapshot(
            generatedAtMs = 1L,
            localYmd = "2026-12-12",
            tabs = listOf(FfiCarTabKind.HOME, FfiCarTabKind.LIBRARY, FfiCarTabKind.RECITERS, FfiCarTabKind.SURAHS),
            searchTabEnabled = true,
            surahOfTheDay = 18u,
            situationalSurah = null,
            adhkarTimeWindow = AdhkarTimeWindow.MORNING,
            situationalAdhkarSuperId = null,
            recents = emptyList(),
            favoriteReciters = emptyList(),
            favoriteSurahs = emptyList(),
            userPlaylists = emptyList(),
            systemPlaylists = emptyList(),
            featuredReciters = emptyList(),
            surahsCount = 114u,
            homeSections = listOf(
                FfiCarSection(
                    id = "s",
                    title = "S",
                    style = FfiCarSectionStyle.CARDS,
                    items = listOf(
                        browseItem("1", FfiCarArtwork.Url("https://a.com/1.png")),
                        browseItem("2", FfiCarArtwork.Url("http://insecure.com/2.png")),
                    ),
                ),
            ),
            libraryItems = listOf(browseItem("3", FfiCarArtwork.Asset("https://a.com/3.png"))),
            lists = listOf(FfiCarList("l", "L", listOf(browseItem("4", FfiCarArtwork.Url("https://a.com/4.png"))))),
            reciters = listOf(FfiCarReciter("r", "R", FfiCarArtwork.Url("https://a.com/r.png"), false, emptyList())),
        )
        val allowed = CarArtworkKeys.allowedUrls(snap, FfiCarArtwork.Url("https://a.com/np.png"))
        assertEquals(
            setOf(
                "https://a.com/1.png",
                "https://a.com/3.png",
                "https://a.com/4.png",
                "https://a.com/r.png",
                "https://a.com/np.png",
            ),
            allowed,
        )
    }

    private fun openAndDecodeBitmap(uri: Uri): Bitmap {
        val pfd = provider.openFile(uri, "r")
        assertNotNull("Expected readable ParcelFileDescriptor for $uri", pfd)
        return ParcelFileDescriptor.AutoCloseInputStream(pfd!!).use { stream ->
            val decoded = BitmapFactory.decodeStream(stream)
            assertNotNull("Expected valid PNG bitmap for $uri", decoded)
            decoded!!
        }
    }

    private fun makeTestPngBytes(width: Int, height: Int, color: Int): ByteArray {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        Canvas(bmp).drawColor(color)
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        return out.toByteArray()
    }

    // @ai-start
    private fun emptySnapshot() = FfiCarSnapshot(
        generatedAtMs = 1L,
        localYmd = "2026-12-12",
        tabs = listOf(FfiCarTabKind.HOME, FfiCarTabKind.LIBRARY, FfiCarTabKind.RECITERS, FfiCarTabKind.SURAHS),
        searchTabEnabled = true,
        surahOfTheDay = 18u,
        situationalSurah = null,
        adhkarTimeWindow = AdhkarTimeWindow.MORNING,
        situationalAdhkarSuperId = null,
        recents = emptyList(),
        favoriteReciters = emptyList(),
        favoriteSurahs = emptyList(),
        userPlaylists = emptyList(),
        systemPlaylists = emptyList(),
        featuredReciters = emptyList(),
        surahsCount = 114u,
    )

    @Test
    fun reciterKeysAcceptOnlyPlainSlugs() {
        assertEquals("reciter-mishary-alafasi", CarArtworkKeys.reciterKey("mishary-alafasi"))
        assertEquals(ArtworkKey.Reciter("mishary-alafasi"), CarArtworkKeys.parseKey("reciter-mishary-alafasi"))
        assertNotNull(CarArtworkKeys.parseKey("reciter-" + "a".repeat(128)))
        listOf("", "../x", "a/b", "a%2fb", "Mishary", "-a", "a-", "a.png", "a\u0000", "a".repeat(129)).forEach { slug ->
            assertNull("Expected slug '$slug' to be rejected", CarArtworkKeys.reciterKey(slug))
            assertNull("Expected key for '$slug' to be rejected", CarArtworkKeys.parseKey("reciter-$slug"))
        }
    }

    @Test
    fun otherProcessesReadOnlyThePicturesShippedWithTheApp() {
        val data = File(context.filesDir, "bayaan_data")
        val photo = File(data, "reciter-images/Shared Only Here (1).jpeg").apply { parentFile!!.mkdirs() }
        val secret = File(context.filesDir, "bayaan_user.db")
        val link = File(data, "reciter-images/link.png")
        try {
            photo.writeText("the picture as it is")
            secret.writeText("private")
            val uri = RemoteCapabilitiesMapper.sanitizeArtworkUri(photo.toURI().toString().replace("file:/", "file:///"))!!
            assertEquals("content", uri.scheme)
            assertTrue(CarArtworkProvider.isSharedFileUri(uri))
            assertEquals("image/jpeg", provider.getType(uri))
            val read = ParcelFileDescriptor.AutoCloseInputStream(provider.openFile(uri, "r")!!).use { it.readBytes() }
            assertEquals("the picture as it is", read.decodeToString())
            assertNull(provider.openFile(uri, "rw"))

            assertNull(CarArtworkProvider.sharedUriFor(secret))
            assertNull(CarArtworkProvider.sharedUriFor(File(data, "data/quran.db")))
            for (path in listOf(
                "../bayaan_user.db", "reciter-images/../../bayaan_user.db", "reciter-images/..png/../x.png",
                "data/quran.db", "reciter-images/a.db", "uploads/a.png", "/etc/hosts.png", "reciter-images/",
            )) {
                assertNull(path, CarArtworkKeys.sharedFileKey(path))
                assertNull(path, CarArtworkKeys.parseKey("file-" + CarArtworkKeys.encodeBase64Url(path)))
            }
            Files.createSymbolicLink(link.toPath(), secret.toPath())
            assertNull(provider.openFile(CarArtworkProvider.sharedUriFor(link)!!, "r"))
        } finally {
            listOf(photo, secret, link).forEach { it.delete() }
        }
    }

    @Test
    fun recitersWithABundledPortraitShowItAndOthersKeepTheInitialsTile() {
        val portraits = File(context.filesDir, "bayaan_data/reciter-images").apply { mkdirs() }
        try {
            File(portraits, "Portrait-Only-Here.png").writeBytes(makeTestPngBytes(300, 400, Color.RED))
            val monogram = FfiCarArtwork.Monogram("PO", "#0F766E")
            fun reciter(name: String, artwork: FfiCarArtwork = monogram) =
                FfiCarReciter("id-$name", name, artwork, false, emptyList())
            val remote = FfiCarArtwork.Url("https://a.com/r.png")
            val snapshot = emptySnapshot().copy(
                reciters = listOf(
                    reciter("Portrait Only Here"),
                    reciter("Nobody Has This Name"),
                    reciter("Portrait Only Here", remote),
                ),
            )

            val (withPortrait, withoutPortrait, withRemoteImage) =
                CarBrowseTree.children(CarBrowseTree.TAB_RECITERS, snapshot).map { it.mediaMetadata.artworkUri!! }

            assertEquals("reciter-portrait-only-here", withPortrait.lastPathSegment)
            assertEquals(CarArtworkProvider.uriFor(monogram), withoutPortrait)
            assertEquals(CarArtworkProvider.uriFor(remote), withRemoteImage)
            val bitmap = openAndDecodeBitmap(withPortrait)
            assertEquals(CarArtworkKeys.SIZE, bitmap.width)
            assertEquals(CarArtworkKeys.SIZE, bitmap.height)
            assertTrue(Color.red(bitmap.getPixel(128, 128)) > 200)
            assertNull(provider.openFile(Uri.parse("content://$authority/reciter-nobody-has-this-name"), "r"))
        } finally {
            portraits.deleteRecursively()
        }
    }
    // @ai-end
}
