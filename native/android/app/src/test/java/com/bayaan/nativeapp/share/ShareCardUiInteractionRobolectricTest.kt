package com.bayaan.nativeapp.share

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.nativeapp.core.ShareCardPresentationRequest
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.share.InlineShareCardStudio
import com.bayaan.nativeapp.ui.share.ShareCardStudioHost
import com.bayaan.nativeapp.ui.share.ShareCardStudioMode
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.File
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowLooper

/**
 * Live-JNI Robolectric Compose UI interaction suite covering A7B Share Card Studio:
 * - Format switching (`Auto` / `1:1` / `9:16` / `16:9`), Light/Dark, Reading themes, and toggles
 * - Safe superseded bitmap recycling via `DisposableEffect` across live re-renders
 * - Warsh 2:255 -> 2:254 header citation consistency with card ayah medallion
 * - Complete Arabic RTL localization (`تلقائي`, `فاتح`, `داكن`, `رَقّ`, zero `{{rewayah}}`)
 * - `ShareCardStudioHost` + `StudioShareCardPresenter` interactive host lifecycle
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class ShareCardUiInteractionRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun sampleContent(arabicUi: Boolean = false): ShareCardContent = ShareCardContent(
        surahNumber = 2,
        surahName = if (arabicUi) "البقرة" else "Al-Baqarah",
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

    private fun withHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (StagedRustSession, BayaanLocalizationController, LocaleFontProvider) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        ShareCardTypefaces.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            if (language != LanguageCode.EN) {
                runBlocking {
                    session.repository.updatePreferences { it.copy(language = language) }
                }
            }
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            block(session, i18n, fontProvider)
        }
    }

    @Composable
    private fun TestShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        theme: ReadingThemeSpec = session.repository.getReadingThemeCatalog().defaultLight,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(readingTheme = theme, language = language, themeCatalog = catalog) {
                    content()
                }
            }
        }
    }

    @Test
    fun formatThemeAndToggleInteractionsReRenderAndRecyclePreviousBitmapsSafely() {
        withHarness("ui_share_interactions") { session, i18n, fontProvider ->
            val renderCount = AtomicInteger(0)
            val renderedBitmaps = mutableListOf<Bitmap>()

            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    InlineShareCardStudio(
                        content = sampleContent(),
                        onClose = {},
                        initialTheme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
                        initialMode = ShareCardStudioMode.INLINE,
                        engine = session.nativeEngine.engine,
                        onBitmapRendered = { bmp ->
                            renderedBitmaps.add(bmp)
                            renderCount.incrementAndGet()
                        },
                        renderDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitUntil(timeoutMillis = 10_000L) { renderCount.get() >= 1 }
            composeRule.waitForIdle()
            val firstBitmap = renderedBitmaps.first()

            // Switch Inline theme to Dark -> triggers re-render & recycles superseded first bitmap
            composeRule.onNodeWithText("Light").assertIsSelected()
            composeRule.onNodeWithText("Dark").assertIsDisplayed().assertIsNotSelected().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Dark").assertIsSelected()
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                ShadowLooper.idleMainLooper()
                renderCount.get() >= 2
            }
            composeRule.waitForIdle()
            assertTrue("Superseded preview bitmap must be safely recycled", firstBitmap.isRecycled)

            // Switch format to 1:1 -> exposes Reading Theme chips + Translation toggle
            composeRule.onNodeWithText("1:1").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("1:1").assertIsSelected()
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                ShadowLooper.idleMainLooper()
                renderCount.get() >= 3
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Translation").assertIsDisplayed()

            // Toggle Basmallah & Watermark
            composeRule.onNodeWithText("Show Basmallah").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                ShadowLooper.idleMainLooper()
                renderCount.get() >= 4
            }
            composeRule.waitForIdle()

            assertEquals(0, composeRule.onAllNodesWithText("{{", substring = true).fetchSemanticsNodes().size)
        }
    }

    @Test
    fun arabicRtlLocalizesAllFormatThemeAndActionLabelsWithoutEnglishLeakage() {
        withHarness("ui_share_arabic_rtl", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val renderCount = AtomicInteger(0)

            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = LanguageCode.AR) {
                    InlineShareCardStudio(
                        content = sampleContent(arabicUi = true),
                        onClose = {},
                        initialAspect = ShareAspect.SQUARE,
                        initialTheme = ShareCardTheme.Reading("parchment"),
                        initialMode = ShareCardStudioMode.SQUARE,
                        engine = session.nativeEngine.engine,
                        onBitmapRendered = { renderCount.incrementAndGet() },
                        renderDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitUntil(timeoutMillis = 10_000L) { renderCount.get() >= 1 }
            composeRule.waitForIdle()

            assertEquals(0, composeRule.onAllNodesWithText("{{", substring = true).fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText("Card").fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText("Parchment").fetchSemanticsNodes().size)
            composeRule.onNodeWithText("تلقائي").assertIsDisplayed()
            composeRule.onNodeWithText("رَقّ").assertIsDisplayed()
            composeRule.onNodeWithText("مشاركة كصورة").assertIsDisplayed()
            composeRule.onNodeWithText("مشاركة كنص").assertIsDisplayed()
            composeRule.onNodeWithText("مشاركة الرابط").assertIsDisplayed()
        }
    }

    @Test
    fun shareCardStudioHostPresentsWarshSheetWithMappedHeaderAndDismissesCleanly() {
        withHarness("ui_share_host_warsh") { session, i18n, fontProvider ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val presenter = StudioShareCardPresenter(
                context = context,
                planner = RustShareCardBridge,
                engineProvider = { session.nativeEngine.engine },
                renderDispatcher = Dispatchers.Unconfined,
            )

            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    ShareCardStudioHost(
                        presenter = presenter,
                        renderDispatcher = Dispatchers.Unconfined,
                    ) {}
                }
            }
            composeRule.waitForIdle()

            presenter.presentShare(
                ShareCardPresentationRequest(
                    surahNumber = 2,
                    surahName = "Al-Baqarah",
                    ayahStart = 255,
                    ayahEnd = 255,
                    arabicText = "ٱللَّهُ لَآ إِلَٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ",
                    rewayah = RewayahId.WARSH,
                    readingThemeId = "dark-default",
                ),
            )
            composeRule.waitForIdle()

            // Warsh Hafs 2:255 (Ayat al-Kursi) splits into Warsh units 2:253–254 matching Warsh medallions
            composeRule.onNodeWithText("Al-Baqarah 2:253\u2013254").assertIsDisplayed()
            composeRule.onNodeWithContentDescription("Close").performClick()
            composeRule.waitForIdle()
            assertNull("Closing hosted studio sheet must clear pendingRequest", presenter.pendingRequest.value)
        }
    }

    @Test
    fun routeEntryWithBlankArabicTextEnglishSurahInArabicModeAndNullScriptHydratesCleanly() {
        withHarness("ui_share_route_r2_major_3", language = LanguageCode.AR) { session, i18n, fontProvider ->
            session.nativeEngine.engine.updateAppSettings(
                appSettingsPatch(
                    language = FfiLanguageCode.AR,
                    mushafScript = FfiMushafScript.INDO_PAK,
                ),
            )
            val renderCount = AtomicInteger(0)

            // Simulates `MainActivity` route open on frame 0: blank `arabicText`, English `surahName`, `script = null`
            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = LanguageCode.AR) {
                    InlineShareCardStudio(
                        content = ShareCardContent(
                            surahNumber = 2,
                            surahName = "Al-Baqarah",
                            ayahStart = 255,
                            ayahEnd = 255,
                            arabicText = "",
                        ),
                        onClose = {},
                        initialTheme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
                        initialMode = ShareCardStudioMode.INLINE,
                        rewayah = RewayahId.HAFS,
                        script = null,
                        engine = session.nativeEngine.engine,
                        onBitmapRendered = { renderCount.incrementAndGet() },
                        renderDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitUntil(timeoutMillis = 10_000L) { renderCount.get() >= 1 }
            composeRule.waitForIdle()

            assertEquals(0, composeRule.onAllNodesWithText("Al-Baqarah", substring = true).fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText("Something went wrong").fetchSemanticsNodes().size)
            assertEquals(0, composeRule.onAllNodesWithText("حدث خطأ ما").fetchSemanticsNodes().size)
            composeRule.onNodeWithText("البقرة", substring = true).assertIsDisplayed()
        }
    }
}
