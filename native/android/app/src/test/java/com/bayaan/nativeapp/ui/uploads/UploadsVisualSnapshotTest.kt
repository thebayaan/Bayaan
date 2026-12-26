package com.bayaan.nativeapp.ui.uploads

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
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi + Robolectric Native Graphics visual snapshot suite for Uploads &
 * OrganizeRecitationSheet using real staged `Manrope` and `IBMPlexSansArabic` fonts, live Rust
 * `bayaan-i18n` en/ar locales, and real Rust WAL `UserDb` rows:
 *
 * 1. `uploads_empty_light.png`
 * 2. `uploads_populated_light.png`
 * 3. `uploads_populated_dark.png`
 * 4. `uploads_populated_rtl_ar.png`
 * 5. `uploads_organize_sheet_light.png`
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class UploadsVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotFilePath(name: String): String = "build/outputs/roborazzi/$name"

    private fun withHydratedHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (StagedRustSession, RustUploadsRepository, BayaanLocalizationController, LocaleFontProvider) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        val testRoot = tempFolder.newFolder(testName)
        val filesDir = File(testRoot, "files").apply { mkdirs() }
        StagedRustTestHarness.openHydratedSession(
            tempRoot = File(testRoot, "rust").apply { mkdirs() },
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            if (language != LanguageCode.EN) {
                runBlocking {
                    session.repository.updatePreferences { it.copy(language = language) }
                }
            }
            val uploadsRepo = RustUploadsRepository(session.nativeEngine.engine, filesDir)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            block(session, uploadsRepo, i18n, fontProvider)
        }
    }

    private fun seedSampleUploads(repo: RustUploadsRepository): List<UserUpload> {
        val uploadsDir = userRecitationsDir(repo.filesDir).apply { mkdirs() }
        val custom = repo.createCustomReciter(name = "Imam Abdurrahman", nowMs = 1_700_000_000_000L)

        val entries = listOf(
            UserUpload(
                id = "upload-01",
                localPath = "upload-01.mp3",
                originalFilename = "baqarah_taraweeh.mp3",
                customReciterId = custom.id,
                surahNumber = 2,
                startVerse = 255,
                endVerse = 257,
                durationMs = 245_000L,
                uploadType = UploadType.SURAH,
                rewayah = DEFAULT_UPLOAD_REWAYAH,
                style = DEFAULT_UPLOAD_STYLE,
                recordingType = UploadRecordingType.SALAH,
                createdAtMs = 1_700_000_001_000L,
                updatedAtMs = 1_700_000_001_000L,
            ),
            UserUpload(
                id = "upload-02",
                localPath = "upload-02.m4a",
                originalFilename = "qunoot_ramadan.m4a",
                title = "Ramadan Qunoot Du'a",
                customReciterId = custom.id,
                durationMs = 182_000L,
                uploadType = UploadType.OTHER,
                category = UploadCategory.DUA,
                recordingType = UploadRecordingType.STUDIO,
                createdAtMs = 1_700_000_002_000L,
                updatedAtMs = 1_700_000_002_000L,
            ),
            UserUpload(
                id = "upload-03",
                localPath = "upload-03.mp3",
                originalFilename = "voice_memo_004.mp3",
                durationMs = 96_000L,
                createdAtMs = 1_700_000_003_000L,
                updatedAtMs = 1_700_000_003_000L,
            ),
        )
        for (item in entries) {
            File(uploadsDir, item.localPath).writeBytes(ByteArray(128) { 0x1A })
            repo.upsertUpload(item)
        }
        return repo.listUploads()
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
                    content()
                }
            }
        }
    }

    @Test
    fun uploadsEmptyLight() {
        withHydratedHarness("snap_uploads_empty_light") { session, repo, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    UploadsScreen(
                        playerBridge = InMemoryPlayerBridge(),
                        onBack = {},
                        repository = repo,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("No uploads yet").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("uploads_empty_light.png"))
        }
    }

    @Test
    fun uploadsPopulatedLight() {
        withHydratedHarness("snap_uploads_populated_light") { session, repo, i18n, fontProvider ->
            seedSampleUploads(repo)
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    UploadsScreen(
                        playerBridge = InMemoryPlayerBridge(),
                        onBack = {},
                        repository = repo,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("2. Al-Baqarah").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("uploads_populated_light.png"))
        }
    }

    @Test
    fun uploadsPopulatedDark() {
        withHydratedHarness("snap_uploads_populated_dark") { session, repo, i18n, fontProvider ->
            seedSampleUploads(repo)
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    UploadsScreen(
                        playerBridge = InMemoryPlayerBridge(),
                        onBack = {},
                        repository = repo,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("2. Al-Baqarah").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("uploads_populated_dark.png"))
        }
    }

    @Test
    fun uploadsPopulatedRtlArabic() {
        withHydratedHarness("snap_uploads_populated_rtl_ar", language = LanguageCode.AR) { session, repo, i18n, fontProvider ->
            seedSampleUploads(repo)
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, language = LanguageCode.AR) {
                    UploadsScreen(
                        playerBridge = InMemoryPlayerBridge(),
                        onBack = {},
                        repository = repo,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()
            assertTrue(
                "Arabic Uploads screen must render localized recitations count",
                composeRule.onAllNodesWithText("تلاوة", substring = true).fetchSemanticsNodes().isNotEmpty(),
            )
            composeRule.onRoot().captureRoboImage(snapshotFilePath("uploads_populated_rtl_ar.png"))
        }
    }

    @Test
    fun organizeRecitationSheetLight() {
        withHydratedHarness("snap_uploads_organize_light") { session, repo, i18n, fontProvider ->
            val seeded = seedSampleUploads(repo).first { it.surahNumber == 2 }
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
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
                        OrganizeRecitationContent(
                            upload = seeded,
                            repository = repo,
                            onCancel = {},
                            onSave = {},
                            onDelete = {},
                            initialMoreOptionsExpanded = true,
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Other").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("uploads_organize_sheet_light.png"))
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
