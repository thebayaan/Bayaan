package com.bayaan.nativeapp.share

import android.app.Application
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Build
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.core.ShareCardPresentationRequest
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.RewayahId
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Authentic live-JNI + Robolectric Native Graphics test suite verifying:
 * - Pure Rust Share Card planning (`planShareCard`, `planStudioShareCard`, `planStudioShareCardForRewayah`),
 *   14 reading themes (`listShareReadingThemes`), inline studio colors (`#f4f3ec` / `#050b10`),
 *   starburst SVG path, citation/text-message formatting, and `https://app.thebayaan.com` URLs.
 * - Crisp `1080px` Android `Canvas` PNG generation with real bundled Bayaan fonts (`DigitalKhattFont`,
 *   `quran-common`, `surah-name-qcf`, `Manrope`, `IBMPlexSansArabic`) producing non-blank pixels
 *   across inline light/dark, Classic, Reading, Gradient themes, and `1:1` / `9:16` / `16:9` aspects.
 * - `FileProvider` (`${applicationId}.shareprovider`) URI resolution for both `share_cards/` and
 *   cache root `bayaan-share.png`, `ACTION_SEND` intents, and [StudioShareCardPresenter].
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class)
class ShareCardRustAndCanvasTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private fun sampleAyatAlKursiContent(): ShareCardContent = ShareCardContent(
        surahNumber = 2,
        surahName = "Al-Baqarah",
        ayahStart = 255,
        ayahEnd = 255,
        arabicText = "ٱللَّهُ لَآ إِلَٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُۚ لَا تَأْخُذُهُۥ سِنَةٌ وَلَا نَوْمٌ",
        translations = listOf(
            ShareTranslation(
                text = "Allah - there is no deity except Him, the Ever-Living, the Self-Sustaining.",
                label = "Saheeh International",
            ),
        ),
        basmallahText = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
    )

    private fun countNonBackgroundPixels(bitmap: Bitmap, backgroundArgb: Int): Int {
        val bgR = Color.red(backgroundArgb)
        val bgG = Color.green(backgroundArgb)
        val bgB = Color.blue(backgroundArgb)
        var nonBg = 0
        val step = 4
        var y = 0
        while (y < bitmap.height) {
            var x = 0
            while (x < bitmap.width) {
                val px = bitmap.getPixel(x, y)
                val dr = kotlin.math.abs(Color.red(px) - bgR)
                val dg = kotlin.math.abs(Color.green(px) - bgG)
                val db = kotlin.math.abs(Color.blue(px) - bgB)
                if (dr + dg + db > 24) {
                    nonBg += 1
                }
                x += step
            }
            y += step
        }
        return nonBg
    }

    private fun encodePngAndVerifyHeader(bitmap: Bitmap): ByteArray {
        val out = ByteArrayOutputStream()
        assertTrue("Bitmap must compress cleanly as PNG", bitmap.compress(Bitmap.CompressFormat.PNG, 100, out))
        val bytes = out.toByteArray()
        assertTrue("Encoded PNG must be non-trivial", bytes.size > 512)
        // PNG magic header: 0x89 'P' 'N' 'G'
        assertEquals(0x89.toByte(), bytes[0])
        assertEquals('P'.code.toByte(), bytes[1])
        assertEquals('N'.code.toByte(), bytes[2])
        assertEquals('G'.code.toByte(), bytes[3])
        return bytes
    }

    @Test
    fun rustThemesStudioColorsUrlsAndTextFormattingMatchContract() {
        val readingThemes = RustShareCardBridge.listReadingThemes()
        assertEquals("Rust must expose all 14 canonical reading themes", 14, readingThemes.size)
        assertTrue(readingThemes.any { it.id == "default" })
        assertTrue(readingThemes.any { it.id == "parchment" })
        assertTrue(readingThemes.any { it.id == "dark-default" })

        val lightStudio = RustShareCardBridge.studioColors(isDarkMode = false)
        val darkStudio = RustShareCardBridge.studioColors(isDarkMode = true)
        assertEquals("#f4f3ec", lightStudio.backgroundHex.lowercase())
        assertEquals("#050b10", darkStudio.backgroundHex.lowercase())
        assertEquals(0xFFF4F3EC.toInt(), lightStudio.background)
        assertEquals(0xFF050B10.toInt(), darkStudio.background)

        val starburst = RustShareCardBridge.starburstPathData()
        assertTrue("Rust starburst SVG path must be populated", starburst.length > 20)

        val formattedWarsh = RustShareCardBridge.formatAsTextMessage(
            verseTexts = listOf("ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ"),
            translation = "All praise is due to Allah, Lord of the worlds.",
            verseRef = "Al-Fatihah 1:2",
            rewayahSlug = "warsh",
            rewayahShortLabel = "Warsh",
        )
        assertTrue(formattedWarsh.contains("ٱلْحَمْدُ لِلَّهِ"))
        assertTrue(formattedWarsh.contains("Al-Fatihah 1:2"))
        assertTrue(formattedWarsh.contains("Warsh"))

        val verseUrl = RustShareCardBridge.verseUrl(
            surah = 2,
            ayah = 255,
            isLightTheme = true,
            rewayahSlug = "warsh",
        )
        assertTrue(verseUrl.startsWith("https://app.thebayaan.com/"))
        assertTrue(verseUrl.contains("2"))
        assertTrue(verseUrl.contains("255"))

        val anchorUrl = RustShareCardBridge.anchorUrl(
            anchorKey = "2:255",
            isLightTheme = false,
            rewayahSlug = null,
        )
        assertNotNull(anchorUrl)
        assertTrue(anchorUrl!!.startsWith("https://app.thebayaan.com/"))
    }

    @Test
    fun renders1080pxInlineStudioPngAcrossLightDarkAndRewayahWithRealFonts() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        ShareCardTypefaces.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("share_studio_1080"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val engine = session.nativeEngine.engine
            val renderer = ShareCardRenderer(RustShareCardBridge)
            val content = sampleAyatAlKursiContent()

            val hafsFaces = ShareCardTypefaces.load(context = context, rewayah = RewayahId.HAFS, engine = engine)
            assertNotNull("quran-common.ttf must load from staged fonts", hafsFaces.quranCommon)
            assertNotNull("surah-name-qcf.ttf must load from staged fonts", hafsFaces.surahNameQcf)
            assertFalse("Arabic typeface must not fall back to system_serif", hafsFaces.resolvedArabicFontName == "system_serif")

            // 1. Light Inline Studio Card (`#f4f3ec`) with Basmallah & Watermark at 1080px
            val lightInput = StudioShareCardInput.fromContent(content, rewayah = RewayahId.HAFS)
            val lightPair = renderer.renderStudioPlanAndBitmap(
                input = lightInput,
                options = StudioShareCardOptions(
                    canvasWidthPx = ShareCardMetrics.STUDIO_EXPORT_WIDTH_PX,
                    isDarkMode = false,
                    showBasmallah = true,
                    showWatermark = true,
                    watermarkText = "made with Bayaan",
                    typefaces = hafsFaces,
                    engine = engine,
                ),
            )
            assertNotNull("Light 1080px Studio card must render", lightPair)
            val (lightPlan, lightBmp) = lightPair!!
            try {
                assertEquals(1080, lightBmp.width)
                assertTrue("Studio card height must be dynamic and > 300px", lightBmp.height > 300)
                assertNotNull("Surah 2 with showBasmallah=true must plan Basmallah", lightPlan.sections.first().basmallah)
                assertNotNull("Watermark must be planned", lightPlan.watermark)
                assertEquals(0xFFF4F3EC.toInt(), lightBmp.getPixel(4, 4))
                val lightFgPixels = countNonBackgroundPixels(lightBmp, lightPlan.colors.background)
                assertTrue("Light 1080px Studio PNG must have substantial non-blank pixels (got $lightFgPixels)", lightFgPixels > 250)
                encodePngAndVerifyHeader(lightBmp)
            } finally {
                lightBmp.recycle()
            }

            // 2. Dark Inline Studio Card (`#050b10`) for Warsh non-Hafs rewayah disclosure at 1080px
            val warshInput = StudioShareCardInput.fromContent(
                content = content,
                rewayah = RewayahId.WARSH,
                rewayahShortLabel = "Warsh",
            )
            val darkPair = renderer.renderStudioPlanAndBitmap(
                input = warshInput,
                options = StudioShareCardOptions(
                    canvasWidthPx = ShareCardMetrics.STUDIO_EXPORT_WIDTH_PX,
                    isDarkMode = true,
                    showBasmallah = false,
                    showWatermark = true,
                    watermarkText = "made with Bayaan",
                    typefaces = hafsFaces,
                    engine = engine,
                ),
            )
            assertNotNull("Dark 1080px Studio card must render", darkPair)
            val (darkPlan, darkBmp) = darkPair!!
            try {
                assertEquals(1080, darkBmp.width)
                assertNotNull("Warsh Studio card must plan non-Hafs rewayah disclosure label", darkPlan.rewayahLabel)
                assertEquals("Warsh", darkPlan.rewayahLabel?.text)
                assertEquals(0xFF050B10.toInt(), darkBmp.getPixel(4, 4))
                val darkFgPixels = countNonBackgroundPixels(darkBmp, darkPlan.colors.background)
                assertTrue("Dark 1080px Studio PNG must have substantial non-blank pixels (got $darkFgPixels)", darkFgPixels > 200)
                encodePngAndVerifyHeader(darkBmp)
            } finally {
                darkBmp.recycle()
            }

            // 3. Surah 9 (At-Tawbah) MUST suppress Basmallah even when showBasmallah = true
            val tawbahInput = StudioShareCardInput(
                verses = listOf(
                    StudioVerseEntry(
                        surahNumber = 9,
                        verseKey = "9:1",
                        text = "بَرَآءَةٌ مِّنَ ٱللَّهِ وَرَسُولِهِۦٓ",
                        basmallahText = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
                    ),
                ),
                verseRefText = "At-Tawbah 9:1",
            )
            val tawbahPair = renderer.renderStudioPlanAndBitmap(
                input = tawbahInput,
                options = StudioShareCardOptions(
                    canvasWidthPx = ShareCardMetrics.STUDIO_EXPORT_WIDTH_PX,
                    isDarkMode = false,
                    showBasmallah = true,
                    showWatermark = true,
                    typefaces = hafsFaces,
                    engine = engine,
                ),
            )
            assertNotNull(tawbahPair)
            try {
                assertEquals(null, tawbahPair!!.first.sections.first().basmallah)
            } finally {
                tawbahPair!!.second.recycle()
            }
        }
    }

    @Test
    fun renders1080pxAspectCardsAcrossAllAspectsAndThemeFamilies() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        ShareCardTypefaces.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("share_aspect_1080"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val faces = ShareCardTypefaces.load(context = context, engine = session.nativeEngine.engine)
            val renderer = ShareCardRenderer(RustShareCardBridge)
            val content = sampleAyatAlKursiContent()

            val cases = listOf(
                Triple(ShareAspect.SQUARE, ShareCardTheme.Classic(ShareThemeMode.LIGHT), 1080 to 1080),
                Triple(ShareAspect.STORY, ShareCardTheme.Reading("parchment"), 1080 to 1920),
                Triple(ShareAspect.LANDSCAPE, ShareCardTheme.Reading("dark-default"), 1920 to 1080),
                Triple(ShareAspect.SQUARE, ShareCardMetrics.GRADIENT_PRESETS.first().theme, 1080 to 1080),
            )

            for ((aspect, theme, expectedDims) in cases) {
                val pair = renderer.renderPlanAndBitmap(
                    content = content,
                    options = ShareCardOptions(
                        aspect = aspect,
                        theme = theme,
                        showTranslations = true,
                        showBasmallah = true,
                        showWatermark = true,
                        watermarkText = "made with Bayaan",
                        typefaces = faces,
                        outputScale = 1f,
                    ),
                )
                assertNotNull("Expected bitmap for $aspect + $theme", pair)
                val (plan, bmp) = pair!!
                try {
                    assertEquals(expectedDims.first, bmp.width)
                    assertEquals(expectedDims.second, bmp.height)
                    assertFalse("Ayat al-Kursi must fit without overflow on $aspect", plan.overflow)
                    val cornerBg = bmp.getPixel(2, 2)
                    val nonBg = countNonBackgroundPixels(bmp, cornerBg)
                    assertTrue(
                        "Rendered $aspect / $theme card must contain non-blank pixels (got $nonBg)",
                        nonBg > 300,
                    )
                    encodePngAndVerifyHeader(bmp)
                } finally {
                    bmp.recycle()
                }
            }
        }
    }

    @Test
    fun fileProviderAndActionSendExportWorksForShareCardsAndCacheRootWithoutStoragePermissions() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val exporter = ShareCardExporter(context)
        assertEquals("${context.packageName}.shareprovider", exporter.authority)

        val bmp = Bitmap.createBitmap(128, 128, Bitmap.Config.ARGB_8888).apply {
            eraseColor(0xFFF4F3EC.toInt())
        }
        try {
            // 1. `<cache-path name="share_cards" path="share_cards/" />`
            val shareCardFile = exporter.savePngToCache(bmp, "ayat_al_kursi")
            assertNotNull("PNG must save under cacheDir/share_cards/", shareCardFile)
            assertTrue(shareCardFile!!.isFile && shareCardFile.length() > 64L)
            val shareCardUri = exporter.uriFor(shareCardFile)
            assertNotNull("FileProvider must resolve share_cards/ URI", shareCardUri)
            assertEquals("content", shareCardUri!!.scheme)
            assertEquals(exporter.authority, shareCardUri.authority)

            // 2. `<cache-path name="share_root" path="." />` (`bayaan-share.png`)
            val studioFile = exporter.saveStudioPngToCache(bmp)
            assertNotNull("Studio PNG must save as cacheDir/bayaan-share.png", studioFile)
            assertEquals(ShareCardExporter.STUDIO_SHARE_FILENAME, studioFile!!.name)
            val studioUri = exporter.uriFor(studioFile)
            assertNotNull("FileProvider must resolve cache-root bayaan-share.png URI", studioUri)
            assertEquals("content", studioUri!!.scheme)

            // 3. `ACTION_SEND` image chooser intent grants read URI permission & ClipData
            val chooserIntent = exporter.buildShareIntent(shareCardUri, "Share")
            assertEquals(Intent.ACTION_CHOOSER, chooserIntent.action)
            val innerSend = extractExtraIntent(chooserIntent)
            assertNotNull(innerSend)
            assertEquals(Intent.ACTION_SEND, innerSend!!.action)
            assertEquals("image/png", innerSend.type)
            assertTrue((innerSend.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0)
            assertNotNull(innerSend.clipData)

            // 4. `ACTION_SEND` link intent matches Android `shareUtils.ts` (`"$citation\n$url"`)
            val linkChooser = exporter.buildLinkShareIntent(
                url = "https://app.thebayaan.com/quran/2/255?theme=light",
                citation = "Al-Baqarah 2:255",
                chooserTitle = "Share Link",
            )
            val innerLink = extractExtraIntent(linkChooser)!!
            assertEquals("text/plain", innerLink.type)
            assertEquals(
                "Al-Baqarah 2:255\nhttps://app.thebayaan.com/quran/2/255?theme=light",
                innerLink.getStringExtra(Intent.EXTRA_TEXT),
            )
        } finally {
            bmp.recycle()
        }
    }

    @Test
    fun studioShareCardPresenterFulfillsA2ContractUsingRustFormatter() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        var openedRequest: ShareCardPresentationRequest? = null
        val presenter = StudioShareCardPresenter(
            context = context,
            planner = RustShareCardBridge,
            onOpenStudio = { openedRequest = it },
        )
        val request = ShareCardPresentationRequest(
            surahNumber = 1,
            surahName = "Al-Fatihah",
            ayahStart = 1,
            ayahEnd = 1,
            arabicText = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
            translationText = "In the name of Allah, the Entirely Merciful, the Especially Merciful.",
            rewayah = RewayahId.QALUN,
            readingThemeId = "parchment",
        )

        val formatted = presenter.formattedShareText(request)
        assertTrue(formatted.contains("بِسْمِ ٱللَّهِ"))
        assertTrue(formatted.contains("In the name of Allah"))
        assertTrue(formatted.contains("Qalun"))

        presenter.presentShare(request)
        assertEquals(request, openedRequest)
        assertEquals(request, presenter.pendingRequest.value)

        presenter.dismissPendingRequest()
        assertEquals(null, presenter.pendingRequest.value)
    }

    @Test
    fun multiVerseHydrationWarshUnitMappingLocalizedWatermarkAndConcurrentExport() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("share_r2_checks"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            // 1. Multi-verse range hydrates every individual StudioVerseEntry (never collapsed to 1)
            val rangeContent = ShareCardContent(
                surahNumber = 1,
                surahName = "Al-Fatihah",
                ayahStart = 1,
                ayahEnd = 3,
                arabicText = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ",
            )
            val (_, multiInput) = StudioShareCardInput.hydrateOffMain(
                content = rangeContent,
                rewayah = RewayahId.HAFS,
                rewayahShortLabel = null,
                includeBasmallah = false,
                engine = engine,
                planner = RustShareCardBridge,
            )
            assertEquals("Multi-verse hydration must preserve all 3 verse entries", 3, multiInput.verses.size)
            assertEquals(listOf("1:1", "1:2", "1:3"), multiInput.verses.map { it.verseKey })

            // 2. Explicit ShareCardContent.verses are preserved verbatim
            val explicitEntries = listOf(
                StudioVerseEntry(1, "1:1", "بِسْمِ ٱللَّهِ"),
                StudioVerseEntry(1, "1:2", "ٱلْحَمْدُ لِلَّهِ"),
            )
            val explicitInput = StudioShareCardInput.fromContent(
                content = rangeContent.copy(verses = explicitEntries),
                planner = RustShareCardBridge,
            )
            assertEquals(2, explicitInput.verses.size)
            assertEquals("1:1", explicitInput.verses[0].verseKey)
            assertEquals("1:2", explicitInput.verses[1].verseKey)

            // 3. Warsh Hafs 2:255 (Ayat al-Kursi) splits into Warsh units 2:253–254 with authentic Warsh text,
            //    while strictly preserving the Hafs storage anchor `2:255` for `app.thebayaan.com` links (R2-MAJOR-1)
            val (warshContent, warshInput) = StudioShareCardInput.hydrateOffMain(
                content = sampleAyatAlKursiContent(),
                rewayah = RewayahId.WARSH,
                rewayahShortLabel = "Warsh",
                includeBasmallah = false,
                engine = engine,
                planner = RustShareCardBridge,
            )
            assertEquals(253, warshContent.ayahStart)
            assertEquals(254, warshContent.ayahEnd)
            assertTrue(
                "Warsh citation must reflect split units 2:253–254 (got ${warshInput.verseRefText})",
                warshInput.verseRefText.contains("2:253\u2013254"),
            )
            // @ai-start
            // The storage anchor of Warsh 2:253: the first word of a Hafs verse it shares with 2:254.
            assertEquals("2:255:1", warshInput.anchorKey)
            // @ai-end
            assertEquals(255, warshInput.linkAyah)
            assertEquals(
                "Non-Hafs Share Link MUST keep Hafs storage anchor 2:255 in URL path",
                "https://app.thebayaan.com/quran/2/255?rewayah=warsh",
                RustShareCardBridge.anchorUrl(warshInput.anchorKey!!, false, "warsh"),
            )
            assertTrue(
                "Warsh Ayat al-Kursi must contain authentic Warsh medallions ۝٢٥٣ and ۝٢٥٤",
                warshContent.arabicText.contains("\u06DD\u0662\u0665\u0663") &&
                    warshContent.arabicText.contains("\u06DD\u0662\u0665\u0664"),
            )

            // 4. Single-verse Hafs with blank initial `arabicText` hydrates cleanly from Rust without error,
            //    and Arabic mode resolves Arabic Surah name even if caller passes English `Al-Baqarah` (R2-MAJOR-3)
            val (blankHafsContent, blankHafsInput) = StudioShareCardInput.hydrateOffMain(
                content = ShareCardContent(
                    surahNumber = 2,
                    surahName = "Al-Baqarah",
                    ayahStart = 255,
                    ayahEnd = 255,
                    arabicText = "",
                ),
                rewayah = RewayahId.HAFS,
                rewayahShortLabel = null,
                includeBasmallah = false,
                engine = engine,
                planner = RustShareCardBridge,
                preferArabicSurahName = true,
            )
            assertTrue("Blank Hafs arabicText must hydrate from Rust", blankHafsContent.arabicText.isNotBlank())
            assertEquals("البقرة", blankHafsContent.surahName)
            assertTrue(
                "Arabic mode citation must use Arabic Surah name (got ${blankHafsInput.verseRefText})",
                blankHafsInput.verseRefText.startsWith("البقرة"),
            )

            // 5. DigitalKhatt stop-mark normalization & NBSP ayah-medallion glue (A7B-R2-V01, A7B-R2-V02)
            val normalizedStopMark = ShareCardRenderer.normalizeDigitalKhattStopMarks("ٱلْقَيُّومُ ۚ لَا")
            assertEquals("ٱلْقَيُّومُۚ لَا", normalizedStopMark)
            val tokens = ShareCardRenderer.splitWords("ٱلْقَيُّومُ ۚ لَا نَوْمٌ\u00A0\u06DD٢٥٥")
            assertFalse("Stop mark must never become a standalone word token", tokens.contains("ۚ"))
            assertEquals("نَوْمٌ\u00A0\u06DD٢٥٥", tokens.last())

            // 6. StudioShareCardPresenter resolves Arabic watermark from engine i18n
            engine.updateAppSettings(appSettingsPatch(language = FfiLanguageCode.AR))
            val presenter = StudioShareCardPresenter(
                context = context,
                planner = RustShareCardBridge,
                engineProvider = { engine },
            )
            val arWatermark = presenter.resolveWatermarkText()
            assertTrue("Arabic watermark must contain Arabic script (got $arWatermark)", arWatermark.any { it in '\u0600'..'\u06FF' })
            assertTrue("Arabic watermark must include Bayaan (got $arWatermark)", arWatermark.contains("Bayaan"))

            // 7. Concurrent exports write safely without fixed .tmp filename collisions
            val exporter = ShareCardExporter(context)
            val bmp = Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888).apply { eraseColor(0xFFF4F3EC.toInt()) }
            try {
                val results = (1..6).map {
                    async(Dispatchers.IO) { exporter.saveStudioPngToCache(bmp) }
                }.awaitAll()
                assertTrue("All concurrent PNG exports must succeed", results.all { it != null && it.isFile })
            } finally {
                bmp.recycle()
            }
        }
    }

    // @ai-start
    @Test
    fun aSharedLinkIsReportedWithItsKindAndSurah() {
        val shared = mutableListOf<Map<String, Any?>>()
        val exporter = ShareCardExporter(
            ApplicationProvider.getApplicationContext<Context>(),
            BayaanAnalyticsEvents { event, properties -> if (event == "share_created") shared += properties },
        )
        listOf(
            "https://app.thebayaan.com/quran/2/255?theme=light",
            "https://app.thebayaan.com/quran/36",
            "https://app.thebayaan.com/mushaf/42",
            "https://app.thebayaan.com/adhkar/morning/1",
            "https://app.thebayaan.com/reciter/some-reciter/18",
        ).forEach { exporter.shareLink(it) }
        assertEquals(
            listOf(
                mapOf("content_type" to "verse", "surah_id" to 2),
                mapOf("content_type" to "surah", "surah_id" to 36),
                mapOf("content_type" to "mushaf"),
                mapOf("content_type" to "adhkar"),
                mapOf("content_type" to "reciter", "surah_id" to 18),
            ),
            shared,
        )
    }
    // @ai-end

    @Suppress("DEPRECATION")
    private fun extractExtraIntent(chooser: Intent): Intent? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            chooser.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        } else {
            chooser.getParcelableExtra(Intent.EXTRA_INTENT) as? Intent
        }
}
