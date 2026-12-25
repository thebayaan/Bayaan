package com.bayaan.nativeapp.share

import android.app.Application
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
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
import com.bayaan.nativeapp.ui.share.ShareCardStudioMode
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi + Robolectric Native Graphics visual snapshot suite for Share Card Studio
 * using real staged `Manrope`, `IBMPlexSansArabic`, `DigitalKhattFont`, `quran-common`, and
 * `surah-name-qcf` fonts plus live Rust `bayaan-i18n` & `planStudioShareCard` / `planShareCard`:
 *
 * 1. `share_card_studio_inline_light.png`
 * 2. `share_card_studio_inline_dark.png`
 * 3. `share_card_studio_square_parchment.png`
 * 4. `share_card_studio_rtl_ar.png`
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class ShareCardVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotFilePath(name: String): String = "build/outputs/roborazzi/$name"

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

    private fun withHydratedHarness(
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
    private fun SnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(
                    readingTheme = themeSpec,
                    language = language,
                    themeCatalog = catalog,
                ) {
                    val sheetShape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(sheetShape)
                            .background(Bayaan.colors.background, sheetShape)
                            .sheetTopAndSideBorder(Bayaan.colors.text(0.08f))
                            .padding(horizontal = 20.dp, vertical = 12.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Box(
                            modifier = Modifier
                                .padding(bottom = 12.dp)
                                .width(40.dp)
                                .height(2.5.dp)
                                .clip(RoundedCornerShape(2.dp))
                                .background(Bayaan.colors.text(0.30f)),
                        )
                        content()
                    }
                }
            }
        }
    }

    @Test
    fun shareCardStudioInlineLight() {
        withHydratedHarness("snap_share_inline_light") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val rendered = AtomicBoolean(false)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    InlineShareCardStudio(
                        content = sampleContent(),
                        onClose = {},
                        initialTheme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
                        initialMode = ShareCardStudioMode.INLINE,
                        engine = session.nativeEngine.engine,
                        onBitmapRendered = { rendered.set(true) },
                        renderDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitUntil(timeoutMillis = 10_000L) { rendered.get() }
            composeRule.waitForIdle()
            assertEquals(0, composeRule.onAllNodesWithText("{{", substring = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("Share as Image").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("share_card_studio_inline_light.png"))
        }
    }

    @Test
    fun shareCardStudioInlineDark() {
        withHydratedHarness("snap_share_inline_dark") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            val rendered = AtomicBoolean(false)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    InlineShareCardStudio(
                        content = sampleContent(),
                        onClose = {},
                        initialTheme = ShareCardTheme.Classic(ShareThemeMode.DARK),
                        initialMode = ShareCardStudioMode.INLINE,
                        rewayah = RewayahId.WARSH,
                        engine = session.nativeEngine.engine,
                        onBitmapRendered = { rendered.set(true) },
                        renderDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitUntil(timeoutMillis = 10_000L) { rendered.get() }
            composeRule.waitForIdle()
            assertEquals(0, composeRule.onAllNodesWithText("{{", substring = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("Al-Baqarah 2:253\u2013254").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("share_card_studio_inline_dark.png"))
        }
    }

    @Test
    fun shareCardStudioSquareReadingTheme() {
        withHydratedHarness("snap_share_square_parchment") { session, i18n, fontProvider ->
            val catalog = session.repository.getReadingThemeCatalog()
            val theme = catalog.byId("parchment") ?: catalog.defaultLight
            val rendered = AtomicBoolean(false)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    InlineShareCardStudio(
                        content = sampleContent(),
                        onClose = {},
                        initialAspect = ShareAspect.SQUARE,
                        initialTheme = ShareCardTheme.Reading("parchment"),
                        initialMode = ShareCardStudioMode.SQUARE,
                        engine = session.nativeEngine.engine,
                        onBitmapRendered = { rendered.set(true) },
                        renderDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitUntil(timeoutMillis = 10_000L) { rendered.get() }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Parchment").assertIsDisplayed()
            composeRule.onNodeWithText("Share Link").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("share_card_studio_square_parchment.png"))
        }
    }

    @Test
    fun shareCardStudioRtlArabic() {
        withHydratedHarness("snap_share_rtl_ar", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val rendered = AtomicBoolean(false)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, language = LanguageCode.AR) {
                    InlineShareCardStudio(
                        content = sampleContent(arabicUi = true),
                        onClose = {},
                        initialTheme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
                        initialMode = ShareCardStudioMode.INLINE,
                        engine = session.nativeEngine.engine,
                        onBitmapRendered = { rendered.set(true) },
                        renderDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitUntil(timeoutMillis = 10_000L) { rendered.get() }
            composeRule.waitForIdle()
            assertEquals(0, composeRule.onAllNodesWithText("{{", substring = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("فاتح").assertIsDisplayed()
            composeRule.onNodeWithText("داكن").assertIsDisplayed()
            composeRule.onNodeWithText("تلقائي").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("share_card_studio_rtl_ar.png"))
        }
    }

    private fun Modifier.sheetTopAndSideBorder(
        color: Color,
        cornerRadius: Dp = 20.dp,
        strokeWidth: Dp = 1.dp,
    ): Modifier = drawWithContent {
        drawContent()
        val strokePx = strokeWidth.toPx()
        val halfStroke = strokePx / 2f
        val r = cornerRadius.toPx().coerceAtMost(size.width / 2f)
        val path = Path().apply {
            moveTo(halfStroke, size.height)
            lineTo(halfStroke, r)
            arcTo(
                rect = Rect(halfStroke, halfStroke, r * 2f - halfStroke, r * 2f - halfStroke),
                startAngleDegrees = 180f,
                sweepAngleDegrees = 90f,
                forceMoveTo = false,
            )
            lineTo(size.width - r, halfStroke)
            arcTo(
                rect = Rect(size.width - r * 2f + halfStroke, halfStroke, size.width - halfStroke, r * 2f - halfStroke),
                startAngleDegrees = 270f,
                sweepAngleDegrees = 90f,
                forceMoveTo = false,
            )
            lineTo(size.width - halfStroke, size.height)
        }
        drawPath(path = path, color = color, style = Stroke(width = strokePx))
    }
}
