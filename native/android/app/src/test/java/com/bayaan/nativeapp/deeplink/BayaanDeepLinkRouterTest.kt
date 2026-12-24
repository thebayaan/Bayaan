package com.bayaan.nativeapp.deeplink

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiDeepLinkPatternKind
import com.bayaan.core.ffi.FfiDeepLinkThemeHint
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Adhkar
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.AdhkarPlaying
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Collection
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.CollectionSection
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Home
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Mushaf
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Player
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Quran
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Reciter
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Search
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Settings
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.ShareExtensionHandoff
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Surahs
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.Unknown
import com.bayaan.nativeapp.deeplink.DeepLinkDestination.WidgetAction
import org.junit.AfterClass
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.BeforeClass
import org.junit.Test

/**
 * Live host-JNI tests verifying [BayaanDeepLinkRouter] delegates 100% of canonical `origin/develop`
 * custom-scheme (`bayaan://`), Universal Link (`https://app.thebayaan.com`), warm intent rewrite,
 * bounds validation, forbidden-route rejection (`hifz`/`khatmah`), ShareExtension handoff, widget
 * action URIs, and canonical URL building strictly to Rust `BayaanEngine`.
 */
class BayaanDeepLinkRouterTest {

    private fun parse(raw: String?, isInitial: Boolean = true): DeepLinkDestination =
        BayaanDeepLinkRouter.parseWithEngine(raw = raw, engine = engine, isInitial = isInitial)

    // ---- quran -------------------------------------------------------

    @Test fun quranSurahOnly() = assertEquals(Quran(18, null), parse("bayaan://quran/18"))

    @Test fun quranSurahAndAyah() = assertEquals(Quran(2, 255), parse("bayaan://quran/2/255"))

    @Test fun quranQueryAyahAndV() {
        assertEquals(Quran(18, 10), parse("bayaan://quran/18?ayah=10"))
        assertEquals(Quran(18, 10), parse("bayaan://quran/18?v=10"))
    }

    @Test fun quranPathAyahBeatsQuery() = assertEquals(Quran(18, 3), parse("bayaan://quran/18/3?ayah=10"))

    @Test fun quranTrailingSlash() = assertEquals(Quran(36, null), parse("bayaan://quran/36/"))

    // @ai-start
    @Test fun quranLinksDropTheSendersRewayahAndAnchorWord() {
        assertEquals(
            Quran(surah = 2, ayah = 255, themeHint = FfiDeepLinkThemeHint.DARK),
            parse("bayaan://quran/2/255?rewayah=warsh&word=4&theme=dark"),
        )
        assertEquals(Quran(2, 255), parse("https://app.thebayaan.com/quran/2/255?rewayah=warsh"))
        assertEquals(Quran(1, 7), parse("https://app.thebayaan.com/quran/1/7?rewayah=warsh&word=5"))
        assertEquals(Quran(18, 10), parse("bayaan://quran/18?ayah=10&rewayah=warsh"))
    }

    @Test fun mushafVerseQueryKeepsItsRewayahColdAndWarm() {
        val expected = Quran(1, 7, RewayahId.WARSH)
        assertEquals(expected, parse("bayaan://mushaf?surah=1&ayah=7&rewayah=warsh"))
        assertEquals(expected, parse("bayaan://mushaf?surah=1&ayah=7&rewayah=warsh", isInitial = false))
    }
    // @ai-end

    @Test fun quranBoundsAccepted() {
        assertEquals(Quran(1, 1), parse("bayaan://quran/1/1"))
        assertEquals(Quran(1, 7), parse("bayaan://quran/1/7"))
        assertEquals(Quran(2, 286), parse("bayaan://quran/2/286"))
        assertEquals(Quran(114, 6), parse("bayaan://quran/114/6"))
    }

    @Test fun quranOutOfBoundsOrMalformedIsUnknown() {
        assertTrue(parse("bayaan://quran/0") is Unknown)
        assertTrue(parse("bayaan://quran/115") is Unknown)
        assertTrue(parse("bayaan://quran/-3") is Unknown)
        assertTrue(parse("bayaan://quran/abc") is Unknown)
        assertTrue(parse("bayaan://quran") is Unknown)
        assertTrue(parse("bayaan://quran/+5") is Unknown)
        assertTrue(parse("bayaan://quran/99999999999999999999") is Unknown)
        assertTrue(parse("bayaan://quran/2147483648") is Unknown)
        assertTrue(parse("bayaan://quran/2/0") is Unknown)
        assertTrue(parse("bayaan://quran/2/287") is Unknown)
        assertTrue(parse("bayaan://quran/1/8") is Unknown)
        assertTrue(parse("bayaan://quran/2/-1") is Unknown)
        assertTrue(parse("bayaan://quran/2/x") is Unknown)
    }

    // ---- mushaf ------------------------------------------------------

    @Test fun mushafPageAndBounds() {
        assertEquals(Mushaf(1), parse("bayaan://mushaf/1"))
        assertEquals(Mushaf(123), parse("bayaan://mushaf/123"))
        assertEquals(Mushaf(604), parse("bayaan://mushaf/604"))
        assertEquals(Mushaf(null), parse("bayaan://mushaf"))
    }

    @Test fun mushafPageOutOfRangeIsUnknown() {
        assertTrue(parse("bayaan://mushaf/0") is Unknown)
        assertTrue(parse("bayaan://mushaf/605") is Unknown)
        assertTrue(parse("bayaan://mushaf/-1") is Unknown)
        assertTrue(parse("bayaan://mushaf/99999999999999999999") is Unknown)
        assertTrue(parse("bayaan://mushaf/x") is Unknown)
    }

    @Test fun mushafQueryPageRewayahAndTheme() {
        assertEquals(Mushaf(77), parse("bayaan://mushaf?page=77"))
        assertEquals(
            Mushaf(page = 5, rewayah = RewayahId.WARSH, themeHint = FfiDeepLinkThemeHint.LIGHT),
            parse("bayaan://mushaf?page=5&rewayah=warsh&theme=light"),
        )
    }

    @Test fun mushafQuerySurahAndAnchorResolveToQuran() {
        assertEquals(Quran(18, null), parse("bayaan://mushaf?surah=18"))
        assertEquals(Quran(18, 10), parse("bayaan://mushaf?surah=18&ayah=10"))
        assertEquals(Quran(2, 255), parse("bayaan://mushaf?anchor=2:255"))
        assertTrue(parse("bayaan://mushaf?surah=500") is Unknown)
    }

    @Test fun warmNativeIntentRewritesReuseSingleMushafInstance() {
        val cold = BayaanDeepLinkRouter.resolveWithEngine(
            raw = "bayaan://mushaf?page=42",
            engine = engine,
            isInitial = true,
        )
        assertEquals(Mushaf(42), cold.destination)
        assertEquals(FfiDeepLinkPatternKind.MUSHAF_QUERY, cold.parsed?.pattern)
        assertTrue(cold.reusesSingleMushafInstance)
        assertTrue(cold.cancelsColdMushafRestore)

        val warmPage = BayaanDeepLinkRouter.resolveWithEngine(
            raw = "bayaan://mushaf?page=42",
            engine = engine,
            isInitial = false,
        )
        assertEquals(Mushaf(42), warmPage.destination)
        assertEquals(FfiDeepLinkPatternKind.MUSHAF_PAGE, warmPage.parsed?.pattern)
        assertTrue(warmPage.reusesSingleMushafInstance)
        assertTrue(warmPage.cancelsColdMushafRestore)

        val warmSurah = BayaanDeepLinkRouter.resolveWithEngine(
            raw = "bayaan://mushaf?surah=18&ayah=10",
            engine = engine,
            isInitial = false,
        )
        assertEquals(Quran(18, 10), warmSurah.destination)
        assertEquals(FfiDeepLinkPatternKind.QURAN_SURAH, warmSurah.parsed?.pattern)
        assertTrue(warmSurah.reusesSingleMushafInstance)
    }

    // ---- reciter -----------------------------------------------------

    @Test fun reciterSlugSurahRewayahAndStartSeconds() {
        assertEquals(Reciter("mishary-alafasy"), parse("bayaan://reciter/mishary-alafasy"))
        assertEquals(Reciter("mishary-alafasy", 18), parse("bayaan://reciter/mishary-alafasy/18"))
        assertEquals(Reciter("abc", 2, "warsh"), parse("bayaan://reciter/abc/2?rewayah=warsh"))
        assertEquals(Reciter("abc", 18, "hafs", 90), parse("bayaan://reciter/abc/18?rewayah=hafs&t=90"))
    }

    @Test fun reciterMalformedOrInvalidIsUnknown() {
        assertTrue(parse("bayaan://reciter") is Unknown)
        assertTrue(parse("bayaan://reciter/abc/115") is Unknown)
        assertTrue(parse("bayaan://reciter/abc/zero") is Unknown)
        assertTrue(parse("bayaan://reciter/%3Cscript%3E") is Unknown)
        assertTrue(parse("bayaan://reciter/../secret") is Unknown)
    }

    // ---- adhkar ------------------------------------------------------

    @Test fun adhkarRootCategoryDhikrAndSaved() {
        assertEquals(Adhkar(null, null, openSaved = false), parse("bayaan://adhkar"))
        assertEquals(Adhkar("morning-adhkar", null, openSaved = false), parse("bayaan://adhkar/morning-adhkar"))
        assertEquals(Adhkar("morning-adhkar", "83", focusOnly = true), parse("bayaan://adhkar/morning-adhkar?dhikr=83"))
        assertEquals(Adhkar("morning-adhkar", "83", openSaved = false), parse("bayaan://adhkar/morning-adhkar/83"))
        assertEquals(Adhkar("saved", null, openSaved = true), parse("bayaan://adhkar/saved"))
        assertEquals(AdhkarPlaying, parse("bayaan://adhkar-playing"))
    }

    // ---- tab roots & collection sections -----------------------------

    @Test fun fiveTabRootsAndCollectionSections() {
        assertEquals(Home, parse("bayaan://"))
        assertEquals(Home, parse("bayaan:///"))
        assertEquals(Home, parse("bayaan://home"))
        assertEquals(Surahs, parse("bayaan://surahs"))
        assertEquals(Search, parse("bayaan://search"))
        assertEquals(Collection, parse("bayaan://collection"))
        assertEquals(Settings, parse("bayaan://settings"))
        assertEquals(Player, parse("bayaan://player"))

        for (section in BayaanDeepLinkRouter.COLLECTION_SECTIONS) {
            assertEquals(CollectionSection(section), parse("bayaan://collection/$section"))
        }
        assertTrue(parse("bayaan://collection/unknown-section") is Unknown)
    }

    @Test fun forbiddenNonOriginDevelopRoutesAreBlocked() {
        listOf(
            "bayaan://hifz",
            "bayaan://hifz/goals",
            "bayaan://hifz/mistakes",
            "bayaan://khatmah",
            "bayaan://khatma",
            "bayaan://onboarding",
            "bayaan://reminders",
            "bayaan://recitation-spike",
            "https://app.thebayaan.com/hifz",
            "https://app.thebayaan.com/khatmah",
        ).forEach { url ->
            assertTrue("Expected forbidden route '$url' to map to Unknown", parse(url) is Unknown)
        }
    }

    // ---- https app links ---------------------------------------------

    @Test fun httpsCanonicalFamiliesAndCaseInsensitivity() {
        assertEquals(Reciter("slug"), parse("https://app.thebayaan.com/reciter/slug"))
        assertEquals(Reciter("slug", 5, null, 30), parse("https://app.thebayaan.com/reciter/slug/5?t=30"))
        assertEquals(Quran(18, null), parse("https://app.thebayaan.com/quran/18"))
        assertEquals(Quran(18, 10), parse("https://app.thebayaan.com/quran/18/10"))
        assertEquals(Mushaf(42), parse("https://app.thebayaan.com/mushaf/42"))
        assertEquals(Adhkar("morning-adhkar", null), parse("https://app.thebayaan.com/adhkar/morning-adhkar"))
        assertEquals(Adhkar("morning-adhkar", "7"), parse("https://app.thebayaan.com/adhkar/morning-adhkar/7"))
        assertEquals(Home, parse("https://app.thebayaan.com"))
        assertEquals(Home, parse("https://app.thebayaan.com/"))
        assertEquals(Quran(18, null), parse("HTTPS://App.TheBayaan.com/quran/18/"))
        assertEquals(Quran(18, 4), parse("https://app.thebayaan.com/quran/18?ayah=4#top"))
        assertEquals(Quran(18, null), parse("https://app.thebayaan.com/QURAN/18"))
    }

    @Test fun httpsUntrustedHostsPortsUserinfoAndPlainHttpAreRejected() {
        assertTrue(parse("https://app.thebayaan.com:443/quran/1") is Unknown)
        assertTrue(parse("https://app.thebayaan.com@evil.example/quran/1") is Unknown)
        assertTrue(parse("https://evil.example/quran/1") is Unknown)
        assertTrue(parse("https://app.thebayaan.com.evil.example/quran/1") is Unknown)
        assertTrue(parse("http://app.thebayaan.com/quran/1") is Unknown)
    }

    // ---- share handoff & widget actions ------------------------------

    @Test fun shareExtensionHandoffAndWidgetActionUrisParseViaRust() {
        assertEquals(
            ShareExtensionHandoff(
                defaultsKey = "bayaanShareKey",
                nonce = "abc-123",
                redirectType = "media",
            ),
            parse("bayaan://dataUrl=bayaanShareKey?nonce=abc-123#media"),
        )
        assertEquals(
            WidgetAction(FfiWidgetCommand.SetPlayback(playing = true)),
            parse("bayaan://widget/setPlayback?playing=true"),
        )
    }

    // ---- junk / robustness -------------------------------------------

    @Test fun emptyGarbageAndOversizedInputsReturnUnknownSafely() {
        assertEquals(Unknown(""), parse(null))
        assertEquals(Unknown(""), parse(""))
        assertEquals(Unknown(""), parse("   "))
        assertTrue(parse("mailto:a@b.c") is Unknown)
        assertTrue(parse("javascript://quran/1") is Unknown)
        assertTrue(parse("not a url") is Unknown)
        assertTrue(parse("://quran/1") is Unknown)
        assertTrue(parse("bayaan://nonsense/1") is Unknown)
        assertEquals(Unknown("bayaan://nope"), parse("  bayaan://nope  "))
        assertEquals(Quran(3, null), parse("BAYAAN://Quran/3"))
        assertTrue(parse("bayaan://quran/" + "9".repeat(100_000)) is Unknown)
    }

    // ---- toUri & toUniversalLinkUrl round trip -----------------------

    @Test fun toUriRoundTripsThroughRust() {
        val destinations = listOf(
            Home,
            Surahs,
            Search,
            Collection,
            CollectionSection("downloads"),
            CollectionSection("playlists"),
            CollectionSection("bookmarks"),
            CollectionSection("uploads"),
            Settings,
            Player,
            AdhkarPlaying,
            Reciter("abc"),
            Reciter("abc", 18, "warsh"),
            Reciter("abc", 18, "hafs", 45),
            Quran(18, null),
            Quran(18, 10),
            Quran(2, 255, themeHint = FfiDeepLinkThemeHint.DARK),
            Mushaf(null),
            Mushaf(99),
            Mushaf(99, RewayahId.WARSH),
            Adhkar(null, null),
            Adhkar("morning-adhkar", null),
            Adhkar("morning-adhkar", "83"),
            Adhkar("morning-adhkar", "83", focusOnly = true),
            Adhkar("saved", null, openSaved = true),
        )
        for (dest in destinations) {
            val uri = BayaanDeepLinkRouter.toUri(dest, engine)
            assertEquals("Round-trip failed for $dest (uri=$uri)", dest, parse(uri))
        }
        assertNull(BayaanDeepLinkRouter.toUri(Unknown("x"), engine))
    }

    @Test fun canonicalWidgetAndUniversalLinkShapesMatchRust() {
        assertEquals("bayaan://quran/2/255", BayaanDeepLinkRouter.toUri(Quran(2, 255), engine))
        assertEquals("bayaan://mushaf/17", BayaanDeepLinkRouter.toUri(Mushaf(17), engine))
        assertEquals("bayaan://adhkar/morning-adhkar", BayaanDeepLinkRouter.toUri(Adhkar("morning-adhkar"), engine))
        assertEquals(
            "https://app.thebayaan.com/quran/2/255",
            BayaanDeepLinkRouter.toUniversalLinkUrl(Quran(2, 255), engine),
        )
        assertEquals(
            "https://app.thebayaan.com/reciter/mishary-alafasy/18?rewayah=hafs&t=90",
            BayaanDeepLinkRouter.toUniversalLinkUrl(Reciter("mishary-alafasy", 18, "hafs", 90), engine),
        )
    }

    @Test fun customForkAssociatedDomainOverridesHttpsHost() {
        assertEquals("app.thebayaan.com", BayaanDeepLinkRouter.activeWebHost(""))
        assertEquals("quran.customfork.org", BayaanDeepLinkRouter.activeWebHost("  Quran.CustomFork.Org  "))
        assertEquals(
            Quran(18, 10),
            BayaanDeepLinkRouter.parseWithEngine(
                raw = "https://quran.customfork.org/quran/18/10",
                engine = engine,
                webHost = "quran.customfork.org",
            ),
        )
        assertTrue(
            BayaanDeepLinkRouter.parseWithEngine(
                raw = "https://app.thebayaan.com/quran/18/10",
                engine = engine,
                webHost = "quran.customfork.org",
            ) is Unknown,
        )
    }

    companion object {
        private lateinit var engine: BayaanEngine

        @BeforeClass
        @JvmStatic
        fun setUpEngine() {
            engine = BayaanEngine.inMemory()
            BayaanDeepLinkRouter.attachEngineProvider { engine }
        }

        @AfterClass
        @JvmStatic
        fun tearDownEngine() {
            BayaanDeepLinkRouter.attachEngineProvider(null)
            runCatching { engine.close() }
        }
    }
}
