// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.share.RustShareCardBridge
import com.bayaan.nativeapp.share.ShareCardContent
import com.bayaan.nativeapp.share.ShareCardRenderer
import com.bayaan.nativeapp.share.ShareCardTypefaces
import com.bayaan.nativeapp.share.ShareTranslation
import com.bayaan.nativeapp.share.StudioShareCardInput
import com.bayaan.nativeapp.share.StudioShareCardOptions
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertNotNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * The reader on each Android the app promises but few tests use: every kind of page is opened and drawn.
 * Classes that Android lacks are not noticed here, see `OldAndroidBytecodeTest`; missing methods are.
 */
abstract class OldAndroidReaderCases {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private class Kind(
        val name: String,
        val script: MushafScript = MushafScript.MADANI_1421,
        val rewayah: RewayahId = RewayahId.HAFS,
        val viewMode: String = "mushaf",
        val scroll: String = "horizontal",
        val showWbw: Boolean = false,
    )

    private fun withSession(block: (StagedRustSession, BayaanLocalizationController) -> Unit) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            block(session, i18n)
        }
    }

    /** Draws the window as the phone would, which composing alone does not. */
    private fun drawWindow() {
        composeRule.waitForIdle()
        composeRule.runOnIdle {
            val view = composeRule.activity.window.decorView
            val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
            view.draw(Canvas(bitmap))
            bitmap.recycle()
        }
    }

    @Test
    fun everyKindOfPageOpensAndIsDrawn() = withSession { session, i18n ->
        val kinds = listOf(
            Kind("Madani 1421"),
            Kind("Madani 1405", script = MushafScript.MADANI_1405),
            Kind("Madani 1440", script = MushafScript.QCF_V2),
            Kind("IndoPak", script = MushafScript.INDO_PAK),
            Kind("Warsh", rewayah = RewayahId.WARSH),
            Kind("Pages below each other", scroll = "vertical"),
            Kind("List with the words", viewMode = "list", showWbw = true),
            Kind("List in one scroll", viewMode = "list", scroll = "vertical"),
        )
        val repository = session.repository
        val catalog = repository.getReadingThemeCatalog()
        fun choose(kind: Kind) = runBlocking {
            repository.updatePreferences { it.copy(mushafScript = kind.script, rewayah = kind.rewayah) }
            repository.updateAppSettings(
                appSettingsPatch().copy(viewMode = kind.viewMode, scrollDirection = kind.scroll, showWbw = kind.showWbw),
            )
            repository.setHighlight(VerseKey(3, 1), "#FFF3B0")
        }
        choose(kinds.first())
        var shown by mutableIntStateOf(0)
        composeRule.setContent {
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                    key(shown) {
                        // Page 50 opens a surah: a title, a basmala and verses. Another verse each time is a new reader.
                        MushafScreen(
                            initialPage = 50,
                            initialHighlightedVerse = VerseKey(3, 1 + shown),
                            repository = repository,
                            playerBridge = InMemoryPlayerBridge(),
                            onNavigateBack = {},
                        )
                    }
                }
            }
        }
        for ((index, kind) in kinds.withIndex()) {
            if (index > 0) {
                choose(kind)
                shown = index
            }
            drawWindow()
            val tag = if (kind.viewMode == "list") "reading_list_row_3:${1 + index}" else "mushaf_paper_sheet_50"
            composeRule.waitUntil("${kind.name} opens", 20_000L) {
                composeRule.onAllNodesWithTag(tag).fetchSemanticsNodes().isNotEmpty()
            }
            drawWindow()
        }
        composeRule.onNodeWithContentDescription("Mushaf settings").performClick()
        drawWindow()
    }

    @Test
    fun theVerseSheetOpens() = withSession { session, i18n ->
        val catalog = session.repository.getReadingThemeCatalog()
        composeRule.setContent {
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                    VerseActionsSheet(
                        verseKey = VerseKey(2, 255),
                        pageNumber = 42,
                        isBookmarked = false,
                        activeHighlight = null,
                        repository = session.repository,
                        onPlayVerse = {},
                        onJumpToVerse = {},
                        onDismiss = {},
                        readingTheme = catalog.defaultLight,
                    )
                }
            }
        }
        composeRule.waitForIdle()
        composeRule.mainClock.advanceTimeBy(1_000L)
        drawWindow()
    }

    @Test
    fun theShareCardIsDrawn() = withSession { session, _ ->
        val context = ApplicationProvider.getApplicationContext<Context>()
        ShareCardTypefaces.clearCache()
        val engine = session.nativeEngine.engine
        val verse = VerseKey(3, 1)
        val content = ShareCardContent(
            surahNumber = verse.surah,
            surahName = "Aal-i-Imraan",
            ayahStart = verse.ayah,
            ayahEnd = 2,
            arabicText = runBlocking {
                session.repository.getMushafPage(50, MushafScript.MADANI_1421, RewayahId.HAFS).lines
                    .flatMap { it.words }.take(10).joinToString(" ") { it.text }
            },
            translations = listOf(ShareTranslation(text = "Alif, Lam, Meem.", label = "Saheeh International")),
            basmallahText = runBlocking { session.repository.getRewayahBasmalaText(RewayahId.HAFS, null) },
        )
        val card = ShareCardRenderer(RustShareCardBridge).renderStudioPlanAndBitmap(
            input = StudioShareCardInput.fromContent(content, rewayah = RewayahId.HAFS),
            options = StudioShareCardOptions(
                canvasWidthPx = 540f,
                isDarkMode = false,
                showBasmallah = true,
                showWatermark = true,
                watermarkText = "made with Bayaan",
                typefaces = ShareCardTypefaces.load(context = context, rewayah = RewayahId.HAFS, engine = engine),
                engine = engine,
            ),
        )
        assertNotNull(card)
    }
}

/** Without native graphics, which Robolectric has from Android 8 on: calls are checked, not pixels. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.LEGACY)
@Config(sdk = [24], application = Application::class, qualifiers = "w411dp-h915dp-xhdpi")
class Android7ReaderTest : OldAndroidReaderCases()

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [26, 28, 29, 30, 31], application = Application::class, qualifiers = "w411dp-h915dp-xhdpi")
class OldAndroidReaderTest : OldAndroidReaderCases()
