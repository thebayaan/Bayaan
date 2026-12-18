package com.bayaan.nativeapp.ui.uploads

import android.app.Application
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.File
import kotlin.math.abs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Live-JNI Robolectric Compose UI interaction suite covering A7B Uploads & OrganizeRecitationSheet:
 * - Off-main-thread Rust hydration (`ioDispatcher`) + Play All -> canonical `UserUpload.trackIdFor`
 * - Row options (`Add to Loved`, `Add to Collection` playlist picker, `Delete` stopping playback)
 * - OrganizeRecitationContent Type toggle (`Surah` / `Other`), More Options accordion, Save & Delete CTA
 * - Arabic RTL localized labels & zero `{{` interpolation leakage
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class UploadsUiInteractionRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createComposeRule()

    private fun withHarness(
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
            val repo = RustUploadsRepository(session.nativeEngine.engine, filesDir)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            block(session, repo, i18n, fontProvider)
        }
    }

    private fun seedUpload(repo: RustUploadsRepository, id: String = "upl-01"): UserUpload {
        val dir = userRecitationsDir(repo.filesDir).apply { mkdirs() }
        File(dir, "$id.mp3").writeBytes(ByteArray(256) { 0x2A })
        val upload = UserUpload(
            id = id,
            localPath = "$id.mp3",
            originalFilename = "baqarah_fajr.mp3",
            surahNumber = 2,
            startVerse = 255,
            endVerse = 257,
            durationMs = 120_000L,
            uploadType = UploadType.SURAH,
            rewayah = DEFAULT_UPLOAD_REWAYAH,
            style = DEFAULT_UPLOAD_STYLE,
            recordingType = UploadRecordingType.SALAH,
            createdAtMs = 1_700_000_001_000L,
            updatedAtMs = 1_700_000_001_000L,
        )
        repo.upsertUpload(upload)
        return upload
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
    fun uploadsScreenPlaysLovesAddsToPlaylistAndDeletesStoppingPlayback() {
        withHarness("ui_uploads_full_lifecycle") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo)
            val playlist = repo.createPlaylist("My Uploads")!!
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    UploadsScreen(
                        playerBridge = playerBridge,
                        onBack = {},
                        repository = repo,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()

            // Verify formatted surah title & plain verse range badge ("255-257", NOT "v255-257")
            composeRule.onNodeWithText("2. Al-Baqarah").assertIsDisplayed()
            composeRule.onNodeWithText("255-257").assertIsDisplayed()

            // Tap Play All -> loads track with canonical `upload-<id>`
            composeRule.onNodeWithContentDescription("Play").performClick()
            composeRule.waitForIdle()
            assertEquals(UserUpload.trackIdFor(upload.id), playerBridge.uiState.value.currentTrack?.id)

            // Open row options -> Add to Loved
            composeRule.onAllNodesWithContentDescription("More options").onFirst().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add to Loved").performClick()
            composeRule.waitForIdle()
            assertTrue("Upload must be persisted as loved in Rust UserDb", repo.isLovedUpload(upload))

            // Open row options -> Add to Collection -> pick seeded playlist
            composeRule.onAllNodesWithContentDescription("More options").onFirst().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Add to Collection").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("My Uploads").performClick()
            composeRule.waitForIdle()
            assertEquals(
                "Upload must be inserted into Rust playlist_items",
                1,
                session.nativeEngine.engine.listPlaylistTracks(playlist.id).size,
            )

            // Open row options -> Delete -> Confirm -> stops playback AND removes file + DB row
            composeRule.onAllNodesWithContentDescription("More options").onFirst().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Delete").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Delete").performClick()
            composeRule.waitForIdle()

            assertNull("Deleting active upload must dispatch AudioCommand.Stop", playerBridge.uiState.value.currentTrack)
            assertTrue("Deleted upload must be removed from Rust UserDb", repo.listUploads().isEmpty())
            assertFalse(
                "Deleted upload audio file must be removed from disk",
                resolveUploadAudioFile(repo.filesDir, upload.localPath).exists(),
            )
        }
    }

    @Test
    fun organizeRecitationSheetTogglesTypeSavesAndTriggersDeleteCta() {
        withHarness("ui_organize_interactions") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo, id = "upl-org-01")
            var savedDraft: UploadOrganizeDraft? = null
            var deleteRequested = false

            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    OrganizeRecitationContent(
                        upload = upload,
                        repository = repo,
                        onCancel = {},
                        onSave = { savedDraft = it },
                        onDelete = { deleteRequested = true },
                        initialMoreOptionsExpanded = false,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()

            // Verify 2nd Type chip is "Other" (NOT "Du'a") and sub-label uses normal case
            composeRule.onNodeWithText("Other").assertIsDisplayed()
            assertEquals(0, composeRule.onAllNodesWithText("Du'a").fetchSemanticsNodes().size)
            composeRule.onNodeWithText("Verse range (optional)").assertIsDisplayed()
            assertEquals(0, composeRule.onAllNodesWithText("VERSE RANGE (OPTIONAL)").fetchSemanticsNodes().size)

            // Untouched existing upload must disable Save until a field changes (`hasChanges` parity)
            composeRule.onNodeWithText("Save").performClick()
            composeRule.waitForIdle()
            assertNull("Unmodified upload must keep Save disabled", savedDraft)

            // Change Recording type from Salah -> Studio, enabling Save
            composeRule.onNodeWithText("Studio").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Save").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertNotNull(savedDraft)
            assertEquals(UploadType.SURAH, savedDraft!!.uploadType)
            assertEquals(2, savedDraft!!.surahNumber)
            assertEquals(255, savedDraft!!.startVerse)
            assertEquals(257, savedDraft!!.endVerse)
            assertEquals(UploadRecordingType.STUDIO, savedDraft!!.recordingType)

            // Tap red Delete Recitation CTA at bottom
            composeRule.onNodeWithText("Delete Recitation").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertTrue("Tapping Delete Recitation must invoke onDelete", deleteRequested)
        }
    }

    @Test
    fun organizeRecitationSheetArabicRtlRendersLocalizedOtherAndDelete() {
        withHarness("ui_organize_ar", language = LanguageCode.AR) { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo, id = "upl-org-ar")

            composeRule.setContent {
                TestShell(session, i18n, fontProvider, language = LanguageCode.AR) {
                    OrganizeRecitationContent(
                        upload = upload,
                        repository = repo,
                        onCancel = {},
                        onSave = {},
                        onDelete = {},
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()

            assertEquals(0, composeRule.onAllNodesWithText("{{", substring = true).fetchSemanticsNodes().size)
            composeRule.onNodeWithText("أخرى").assertIsDisplayed()
            composeRule.onNodeWithText("حذف التلاوة").performScrollTo().assertIsDisplayed()
        }
    }

    @Test
    fun organizeRecitationSheetOtherUploadDisablesSaveUntilEditedAndCentersHeader() {
        withHarness("ui_organize_other_has_changes") { session, repo, i18n, fontProvider ->
            val dir = userRecitationsDir(repo.filesDir).apply { mkdirs() }
            File(dir, "upl-other-01.m4a").writeBytes(ByteArray(256) { 0x1F })
            val otherUpload = UserUpload(
                id = "upl-other-01",
                localPath = "upl-other-01.m4a",
                originalFilename = "qunoot_ramadan.m4a",
                title = "Ramadan Qunoot Du'a",
                durationMs = 182_000L,
                uploadType = UploadType.OTHER,
                category = UploadCategory.DUA,
                recordingType = UploadRecordingType.STUDIO,
                createdAtMs = 1_700_000_002_000L,
                updatedAtMs = 1_700_000_002_000L,
            )
            repo.upsertUpload(otherUpload)
            var savedDraft: UploadOrganizeDraft? = null

            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    OrganizeRecitationContent(
                        upload = otherUpload,
                        repository = repo,
                        onCancel = {},
                        onSave = { savedDraft = it },
                        onDelete = {},
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()

            // A7B-R3-V01: Header title must be dead-centered and Cancel/Save flush to content edges
            val rootBounds = composeRule.onRoot().getUnclippedBoundsInRoot()
            val titleBounds = composeRule.onNodeWithText("Edit Details").getUnclippedBoundsInRoot()
            val cancelBounds = composeRule.onNodeWithText("Cancel").getUnclippedBoundsInRoot()
            val saveBounds = composeRule.onNodeWithText("Save").getUnclippedBoundsInRoot()
            val rootCenterX = (rootBounds.left.value + rootBounds.right.value) / 2f
            val titleCenterX = (titleBounds.left.value + titleBounds.right.value) / 2f
            assertTrue(
                "Edit Details title must be horizontally centered within 1dp (root=$rootCenterX, title=$titleCenterX)",
                abs(titleCenterX - rootCenterX) <= 1.0f,
            )
            assertTrue(
                "Cancel button must align flush with start edge (rootLeft=${rootBounds.left}, cancelLeft=${cancelBounds.left})",
                abs(cancelBounds.left.value - rootBounds.left.value) <= 0.5f,
            )
            assertTrue(
                "Save button must align flush with end edge (rootRight=${rootBounds.right}, saveRight=${saveBounds.right})",
                abs(saveBounds.right.value - rootBounds.right.value) <= 0.5f,
            )

            // R3-MINOR-1: Untouched existing UploadType.OTHER upload must keep Save disabled
            composeRule.onNodeWithText("Save").performClick()
            composeRule.waitForIdle()
            assertNull("Unmodified OTHER upload must keep Save disabled", savedDraft)

            // Changing category from Dua -> Lecture enables Save and keeps rewayah/style null
            composeRule.onNodeWithText("Lecture").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Save").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertNotNull("Modified OTHER upload must invoke onSave", savedDraft)
            assertEquals(UploadType.OTHER, savedDraft!!.uploadType)
            assertEquals("Ramadan Qunoot Du'a", savedDraft!!.title)
            assertEquals(UploadCategory.LECTURE, savedDraft!!.category)
            assertNull("OTHER draft must keep rewayah null", savedDraft!!.rewayah)
            assertNull("OTHER draft must keep style null", savedDraft!!.style)
        }
    }
}
