package com.bayaan.nativeapp.ui.uploads

import android.app.Application
import android.content.Context
import android.content.res.Configuration
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUploadTypePatch
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.reciters.LocalPlaylistPickerDispatcher
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.File
import kotlin.coroutines.CoroutineContext
import kotlin.math.abs
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Runnable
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
    val composeRule = createMainThreadComposeRule()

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
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            // Compose tests resume background work on its own thread.
            LocalPlaylistPickerDispatcher provides Dispatchers.Unconfined,
        ) {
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
            // @ai-start
            // Loved and Add to Collection need a catalogue reciter besides the surah.
            val reciterId = repo.listCatalogReciters(arabic = false).first().id
            val upload = seedUpload(repo).copy(reciterId = reciterId).also(repo::upsertUpload)
            // @ai-end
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
            // @ai-start
            // The shared picker reads and writes on the IO dispatcher.
            waitForText("My Uploads")
            composeRule.onNodeWithText("My Uploads").performScrollTo().performClick()
            waitForPickerToClose()
            // @ai-end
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

    // @ai-start
    private fun showUploads(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        repository: UploadsRepository,
        playerBridge: PlayerBridge = InMemoryPlayerBridge(),
    ) {
        composeRule.setContent {
            TestShell(session, i18n, fontProvider) {
                UploadsScreen(
                    playerBridge = playerBridge,
                    onBack = {},
                    repository = repository,
                    ioDispatcher = Dispatchers.Unconfined,
                )
            }
        }
        composeRule.waitForIdle()
    }

    private fun clickText(text: String) {
        composeRule.onNodeWithText(text).performClick()
        composeRule.waitForIdle()
    }

    private fun openOptions(rowIndex: Int = 0) {
        composeRule.onAllNodesWithContentDescription("More options")[rowIndex].performClick()
        composeRule.waitForIdle()
    }

    // @ai-start
    // The picker writes its state after an IO hop; under Robolectric the main looper can miss that
    // write, so the waits flush it.
    private fun waitForText(text: String) = composeRule.waitUntil(10_000L) {
        Snapshot.sendApplyNotifications()
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
    }

    private fun waitForPickerToClose() {
        composeRule.waitUntil(10_000L) {
            Snapshot.sendApplyNotifications()
            composeRule.onAllNodesWithTag("playlist_picker_loved").fetchSemanticsNodes().isEmpty()
        }
        composeRule.waitForIdle()
    }

    @Test
    fun addToCollectionOffersLovedAndKeepsAMigratedPlaylistRowSingle() {
        withHarness("ui_collection_loved") { session, repo, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val reciterId = repo.listCatalogReciters(arabic = false).first().id
            val upload = seedUpload(repo).copy(reciterId = reciterId).also(repo::upsertUpload)
            val playlist = repo.createPlaylist("My Uploads")!!
            // A playlist row as imported from the React Native app: an upload has no rewayah.
            engine.addPlaylistTrackDedup(
                FfiPlaylistTrack(
                    id = "rn-item",
                    playlistId = playlist.id,
                    surahNumber = 2.toUShort(),
                    reciterId = reciterId,
                    rewayatId = null,
                    userRecitationId = upload.id,
                    orderIndex = 0u,
                    addedAtMs = 1L,
                ),
                1L,
            )
            showUploads(session, i18n, fontProvider, repo)

            openOptions()
            clickText("Add to Collection")
            waitForText("My Uploads")
            composeRule.onNodeWithTag("playlist_picker_loved").assertIsOff().performClick()
            composeRule.waitUntil(20_000L) {
                runCatching { composeRule.onNodeWithTag("playlist_picker_loved").assertIsOn() }.isSuccess
            }
            assertTrue(repo.isLovedUpload(upload))

            composeRule.onNodeWithText("My Uploads").performScrollTo().performClick()
            waitForPickerToClose()
            assertEquals(1, engine.listPlaylistTracks(playlist.id).size)

            // The list is reloaded on close, so the row menu knows the upload is loved now.
            openOptions()
            assertPresent("Remove from Loved")
        }
    }
    // @ai-end

    private fun assertAbsent(text: String) {
        assertEquals(text, 0, composeRule.onAllNodesWithText(text).fetchSemanticsNodes().size)
    }

    private fun assertPresent(text: String) {
        assertTrue(text, composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty())
    }

    private fun trackFor(id: String) = AudioTrack(
        id = id,
        source = AudioSourceKind.MAIN,
        title = id,
        subtitle = "",
        artist = "",
        url = "file:///$id.mp3",
    )

    @Test
    fun failedSaveKeepsTheSheetOpenWithAnErrorAndCanBeRetried() {
        withHarness("ui_save_fails") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo)
            var failing = true
            val flaky = object : UploadsRepository by repo {
                override fun organizeUpload(uploadId: String, draft: UploadOrganizeDraft, nowMs: Long): UserUpload? {
                    check(!failing) { "disk full" }
                    return repo.organizeUpload(uploadId, draft, nowMs)
                }
            }
            showUploads(session, i18n, fontProvider, flaky)
            openOptions()
            clickText("Edit Details")
            composeRule.onNodeWithText("Studio").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Save").performScrollTo().performClick()
            composeRule.waitForIdle()

            assertPresent("Edit Details")
            assertPresent("An unexpected error occurred. Please try again.")
            assertEquals(UploadRecordingType.SALAH, repo.getUpload(upload.id)!!.recordingType)

            failing = false
            composeRule.onNodeWithText("Save").performScrollTo().performClick()
            composeRule.waitForIdle()
            assertAbsent("Edit Details")
            assertEquals(UploadRecordingType.STUDIO, repo.getUpload(upload.id)!!.recordingType)
        }
    }

    @Test
    fun failedDeleteAndLoveDoNotCrashAndCloseTheDialog() {
        withHarness("ui_delete_fails") { session, repo, i18n, fontProvider ->
            val reciterId = repo.listCatalogReciters(arabic = false).first().id
            repo.upsertUpload(seedUpload(repo).copy(reciterId = reciterId))
            val broken = object : UploadsRepository by repo {
                override fun toggleLovedUpload(upload: UserUpload, nowMs: Long): Boolean = error("locked")
                override fun deleteUploadsCascade(uploadIds: List<String>): UploadDeletionReport = error("locked")
            }
            val bridge = InMemoryPlayerBridge()
            bridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(trackFor("upload-upl-01")),
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            showUploads(session, i18n, fontProvider, broken, bridge)
            openOptions()
            clickText("Add to Loved")
            assertPresent("An unexpected error occurred. Please try again.")

            openOptions()
            clickText("Delete")
            assertPresent("Delete Recitation")
            clickText("Delete")
            assertAbsent("Delete Recitation")
            composeRule.onNodeWithText("2. Al-Baqarah").assertIsDisplayed()
            assertEquals("A failed delete keeps the queue", listOf("upload-upl-01"), bridge.uiState.value.queue.map { it.id })
        }
    }

    @Test
    fun uploadsWithoutSurahOrCatalogueReciterCannotBeCollected() {
        withHarness("ui_cannot_collect") { session, repo, i18n, fontProvider ->
            val untagged = seedUpload(repo, id = "upl-untagged").copy(
                surahNumber = null,
                startVerse = null,
                endVerse = null,
                uploadType = null,
            )
            repo.upsertUpload(untagged)
            val custom = repo.createCustomReciter("Local Imam")
            repo.upsertUpload(
                seedUpload(repo, id = "upl-custom").copy(customReciterId = custom.id, createdAtMs = 1L),
            )
            showUploads(session, i18n, fontProvider, repo)
            for (row in 0..1) {
                openOptions(row)
                assertPresent("Add to Queue")
                assertAbsent("Add to Loved")
                assertAbsent("Add to Collection")
                clickText("Add to Queue")
            }
        }
    }

    @Test
    fun uploadLovedByAnEarlierVersionCanStillBeRemovedFromLoved() {
        withHarness("ui_unlove") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo)
            repo.toggleLovedUpload(upload)
            showUploads(session, i18n, fontProvider, repo)
            openOptions()
            assertAbsent("Add to Collection")
            clickText("Remove from Loved")
            assertFalse(repo.isLovedUpload(upload))
        }
    }

    // @ai-start
    @Test
    fun whatThePlayerChangesShowsInTheList() {
        withHarness("ui_player_changes") { session, repo, i18n, fontProvider ->
            val reciterId = repo.listCatalogReciters(arabic = false).first().id
            val upload = seedUpload(repo).copy(reciterId = reciterId).also(repo::upsertUpload)
            showUploads(session, i18n, fontProvider, repo)
            assertPresent("2. Al-Baqarah")

            // The full player opens above the page, which stays as it is under it.
            repo.toggleLovedUpload(upload)
            repo.organizeUpload(
                upload.id,
                UploadOrganizeDraft(uploadType = UploadType.SURAH, surahNumber = 36, reciterId = reciterId),
            )
            waitForText("36. Ya-Sin")
            openOptions()
            assertPresent("Remove from Loved")
        }
    }
    // @ai-end

    @Test
    fun deletingUploadsRemovesThemFromTheQueueAndMovesOn() {
        withHarness("ui_queue_cleanup") { session, repo, i18n, fontProvider ->
            val ids = listOf("a", "b", "c")
            ids.forEachIndexed { index, id ->
                repo.upsertUpload(seedUpload(repo, id = id).copy(surahNumber = 112 + index, startVerse = null, endVerse = null))
            }
            val bridge = InMemoryPlayerBridge()
            bridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    // "b" was started from Home, which uses the legacy id.
                    tracks = listOf(trackFor("upload-a"), trackFor("upload:b"), trackFor("upload-c")),
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
            showUploads(session, i18n, fontProvider, repo, bridge)

            fun delete(id: String) {
                openOptions(repo.listUploads().indexOfFirst { it.id == id })
                clickText("Delete")
                clickText("Delete")
                assertNull(repo.getUpload(id))
            }

            delete("c")
            assertEquals(listOf("upload-a", "upload:b"), bridge.uiState.value.queue.map { it.id })
            assertEquals("upload-a", bridge.uiState.value.currentTrack?.id)

            delete("a")
            assertEquals(listOf("upload:b"), bridge.uiState.value.queue.map { it.id })
            assertEquals("upload:b", bridge.uiState.value.currentTrack?.id)
            assertTrue(bridge.uiState.value.isActivelyPlaying)

            delete("b")
            assertTrue(bridge.uiState.value.queue.isEmpty())
            assertNull(bridge.uiState.value.currentTrack)
        }
    }

    @Test
    fun deletingAnUploadLeavesTheQueueOfAnotherSourceAlone() {
        withHarness("ui_other_source") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo)
            val bridge = InMemoryPlayerBridge()
            bridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.ADHKAR,
                    tracks = listOf(trackFor("dhikr-1"), trackFor("dhikr-2")),
                    startIndex = 1,
                    autoPlay = true,
                ),
            )
            val before = bridge.uiState.value
            showUploads(session, i18n, fontProvider, repo, bridge)
            openOptions()
            clickText("Delete")
            clickText("Delete")
            assertNull(repo.getUpload(upload.id))
            assertEquals(before, bridge.uiState.value)
        }
    }

    @Test
    fun confirmedDeletionFinishesAfterLeavingTheScreenAndSendsOneQueueCommand() {
        withHarness("ui_delete_and_leave") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo)
            val held = ArrayDeque<Runnable>()
            var holding = false
            val dispatcher = object : CoroutineDispatcher() {
                override fun dispatch(context: CoroutineContext, block: Runnable) {
                    if (holding) held.add(block) else block.run()
                }
            }
            val commands = mutableListOf<AudioCommand>()
            val player = InMemoryPlayerBridge()
            val recording = object : PlayerBridge by player {
                override fun dispatch(command: AudioCommand) {
                    commands += command
                }
            }
            var showScreen by mutableStateOf(true)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    if (showScreen) {
                        UploadsScreen(
                            playerBridge = recording,
                            onBack = {},
                            repository = repo,
                            ioDispatcher = dispatcher,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            openOptions()
            clickText("Delete")
            holding = true
            clickText("Delete")
            assertNotNull("The delete is still pending", repo.getUpload(upload.id))
            assertTrue("The queue is only touched after the delete", commands.isEmpty())

            showScreen = false
            composeRule.waitForIdle()
            holding = false
            composeRule.runOnIdle { while (held.isNotEmpty()) held.removeFirst().run() }
            composeRule.waitForIdle()

            assertNull(repo.getUpload(upload.id))
            assertEquals(listOf<AudioCommand>(AudioCommand.RemoveUploadsFromQueue(setOf(upload.id))), commands)
        }
    }

    @Test
    fun addToQueueOnAnEmptyQueuePlaysTheUpload() {
        withHarness("ui_queue_empty") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo)
            val bridge = InMemoryPlayerBridge()
            showUploads(session, i18n, fontProvider, repo, bridge)
            openOptions()
            clickText("Add to Queue")

            assertEquals(UserUpload.trackIdFor(upload.id), bridge.uiState.value.currentTrack?.id)
        }
    }

    // @ai-start
    @Test
    fun aPlayedUploadCarriesTheCatalogueIdOfItsRewayah() {
        withHarness("ui_play_rewayah") { session, repo, i18n, fontProvider ->
            val (reciter, stream) = session.nativeEngine.engine.searchReciters(null, null, null, false).firstNotNullOf { reciter ->
                reciter.rewayat.firstOrNull { it.rawName == DEFAULT_UPLOAD_REWAYAH && it.rawStyle == DEFAULT_UPLOAD_STYLE }
                    ?.let { reciter to it }
            }
            repo.upsertUpload(seedUpload(repo).copy(reciterId = reciter.id))
            val bridge = InMemoryPlayerBridge()
            showUploads(session, i18n, fontProvider, repo, bridge)
            openOptions()
            clickText("Add to Queue")

            // Verse timings are looked up by it.
            assertEquals(stream.id, bridge.uiState.value.currentTrack?.rewayahId)
        }
    }
    // @ai-end

    private fun showSheet(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        repository: UploadsRepository,
        upload: UserUpload,
        onSave: (UploadOrganizeDraft) -> Unit,
    ) {
        composeRule.setContent {
            TestShell(session, i18n, fontProvider) {
                OrganizeRecitationContent(
                    upload = upload,
                    repository = repository,
                    onCancel = {},
                    onSave = onSave,
                    ioDispatcher = Dispatchers.Unconfined,
                )
            }
        }
        composeRule.waitForIdle()
    }

    // @ai-start
    @Test
    fun aSearchMovesToTheTopSoThatItsResultsShowAboveTheKeyboard() {
        withHarness("ui_search_room") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo).copy(reciterId = null, customReciterId = null)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    // What the keyboard leaves of a phone.
                    Box(Modifier.height(320.dp)) {
                        OrganizeRecitationContent(
                            upload = upload,
                            repository = repo,
                            onCancel = {},
                            onSave = {},
                            ioDispatcher = Dispatchers.Unconfined,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onAllNodes(hasSetTextAction()).onLast().performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onAllNodes(hasSetTextAction()).onLast().performTextInput("Walk Imam")
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Create \"Walk Imam\"").assertIsDisplayed()
        }
    }
    // @ai-end

    private fun clickScrolled(text: String, index: Int = 0) {
        composeRule.onAllNodesWithText(text)[index].performScrollTo().performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun untaggedUploadCanBeSavedWithPartialTags() {
        withHarness("ui_partial_tags") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo).copy(
                surahNumber = null,
                startVerse = null,
                endVerse = null,
                uploadType = null,
                rewayah = null,
                style = null,
                recordingType = null,
            )
            repo.upsertUpload(upload)
            var saved: UploadOrganizeDraft? = null
            showSheet(session, i18n, fontProvider, repo, upload) { saved = it }

            // No type chosen: no reciter section, and nothing to save yet.
            assertAbsent("RECITER")
            assertAbsent("Studio")
            clickScrolled("Save")
            assertNull(saved)

            // "Surah" is both the chip and, once chosen, the section label.
            clickScrolled("Surah")
            assertPresent("RECITER")
            clickScrolled("Studio")
            clickScrolled("Save")
            assertEquals(UploadType.SURAH, saved!!.uploadType)
            assertNull(saved!!.surahNumber)
            assertEquals(UploadRecordingType.STUDIO, saved!!.recordingType)
        }
    }

    @Test
    fun tappingTheSelectedTypeReturnsTheUploadToUntagged() {
        withHarness("ui_untag") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo)
            var saved: UploadOrganizeDraft? = null
            showSheet(session, i18n, fontProvider, repo, upload) { saved = it }

            clickScrolled("Surah")
            assertAbsent("Verse range (optional)")
            clickScrolled("Save")
            assertNull(saved!!.uploadType)
            assertEquals(FfiUploadTypePatch.Clear, saved!!.toFfiUpdate().uploadType)
        }
    }

    @Test
    fun otherUploadNeedsNeitherTitleNorCategory() {
        withHarness("ui_other_category") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo).copy(
                surahNumber = null,
                startVerse = null,
                endVerse = null,
                uploadType = null,
            )
            repo.upsertUpload(upload)
            var saved: UploadOrganizeDraft? = null
            showSheet(session, i18n, fontProvider, repo, upload) { saved = it }

            clickScrolled("Other")
            // As in React Native, only a surah has a recording type.
            assertAbsent("Studio")
            // Nothing is preselected and the empty title does not block saving.
            clickScrolled("Save")
            assertEquals(UploadType.OTHER, saved!!.uploadType)
            assertEquals("", saved!!.title)
            assertNull(saved!!.category)

            composeRule.onAllNodes(hasSetTextAction())[0].performTextInput("Talk")
            composeRule.waitForIdle()
            clickScrolled("Lecture")
            clickScrolled("Save")
            assertEquals("Talk", saved!!.title)
            assertEquals(UploadCategory.LECTURE, saved!!.category)

            clickScrolled("Lecture")
            clickScrolled("Save")
            assertNull(saved!!.category)
        }
    }

    @Test
    fun rowsWithoutAReciterShowUntaggedOnlyWhenTheyHaveNoType() {
        withHarness("ui_subtitles") { session, repo, i18n, fontProvider ->
            seedUpload(repo)
            showUploads(session, i18n, fontProvider, repo)
            assertPresent("baqarah_fajr")
            assertAbsent("Untagged")
        }
    }

    @Test
    fun learnAboutSurahIsOfferedOnlyWithASurahAndOpensTheSheet() {
        withHarness("ui_surah_info") { session, repo, i18n, fontProvider ->
            repo.upsertUpload(
                seedUpload(repo, id = "upl-none").copy(surahNumber = null, startVerse = null, endVerse = null, uploadType = null),
            )
            repo.upsertUpload(seedUpload(repo, id = "upl-two").copy(createdAtMs = 1L))
            showUploads(session, i18n, fontProvider, repo)
            val rows = repo.listUploads().map { it.id }

            openOptions(rows.indexOf("upl-none"))
            assertAbsent("Learn About Surah")
            clickText("Add to Queue")

            openOptions(rows.indexOf("upl-two"))
            clickText("Learn About Surah")
            assertPresent("About Al-Baqarah")
        }
    }

    @Test
    fun sheetOfASharedFileIsNotShownAgainOnReturn() {
        withHarness("ui_share_once") { session, repo, i18n, fontProvider ->
            val first = seedUpload(repo, id = "upl-first")
            val second = seedUpload(repo, id = "upl-second")
            var shown by mutableStateOf(true)
            var organizeId by mutableStateOf(first.id)
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    // What the navigation host does for a destination that is left and returned to.
                    val saved = rememberSaveableStateHolder()
                    if (shown) {
                        saved.SaveableStateProvider("uploads") {
                            UploadsScreen(
                                playerBridge = InMemoryPlayerBridge(),
                                onBack = {},
                                repository = repo,
                                initialOrganizeUploadId = organizeId,
                                ioDispatcher = Dispatchers.Unconfined,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            assertPresent("Edit Details")
            clickText("Cancel")
            assertAbsent("Edit Details")

            shown = false
            composeRule.waitForIdle()
            shown = true
            composeRule.waitForIdle()
            assertPresent("2. Al-Baqarah")
            assertAbsent("Edit Details")

            organizeId = second.id
            composeRule.waitForIdle()
            assertPresent("Edit Details")
        }
    }

    // @ai-start
    @Test
    fun recitersCanBeSearchedWhenTheStoredOneNoLongerResolves() {
        withHarness("ui_stale_reciter") { session, repo, i18n, fontProvider ->
            repo.createCustomReciter("Mishary Local")
            val upload = seedUpload(repo).copy(reciterId = "not-in-catalog").also(repo::upsertUpload)
            showSheet(session, i18n, fontProvider, repo, upload) {}

            // The reciter search is the last text field, below the verse range.
            composeRule.onAllNodes(hasSetTextAction()).onLast().performScrollTo().performTextInput("Mishary")
            composeRule.waitForIdle()

            assertPresent("Mishary Local")
        }
    }

    @Test
    fun chipsTellWhichOneIsSelected() {
        withHarness("ui_chip_selection") { session, repo, i18n, fontProvider ->
            showSheet(session, i18n, fontProvider, repo, seedUpload(repo)) {}
            composeRule.onNodeWithText("Salah").assertIsSelected()
            composeRule.onNodeWithText("Studio").assertIsNotSelected()
            composeRule.onNodeWithText("Other").assertIsNotSelected()
        }
    }

    @Test
    fun otherUploadWithAReciterOffersMoreOptionsAndKeepsItsRewayah() {
        withHarness("ui_other_more_options") { session, repo, i18n, fontProvider ->
            val custom = repo.createCustomReciter("Local Imam")
            val upload = seedUpload(repo).copy(
                surahNumber = null,
                startVerse = null,
                endVerse = null,
                uploadType = UploadType.OTHER,
                title = "Talk",
                customReciterId = custom.id,
                rewayah = "Warsh A'n Nafi'",
                style = "mojawwad",
            ).also(repo::upsertUpload)
            var saved: UploadOrganizeDraft? = null
            showSheet(session, i18n, fontProvider, repo, upload) { saved = it }

            assertPresent("More Options")
            clickScrolled("Lecture")
            clickScrolled("Save")
            assertEquals("Warsh A'n Nafi'", saved!!.rewayah)
            assertEquals("mojawwad", saved!!.style)

            composeRule.onNodeWithContentDescription("Clear").performScrollTo().performClick()
            composeRule.waitForIdle()
            clickScrolled("Save")
            assertNull(saved!!.customReciterId)
            assertNull(saved!!.rewayah)
            assertNull(saved!!.style)
        }
    }

    @Test
    fun emptyStateWaitsForTheListToBeRead() {
        withHarness("ui_loading") { session, repo, i18n, fontProvider ->
            seedUpload(repo)
            val held = ArrayDeque<Runnable>()
            var holding = true
            val dispatcher = object : CoroutineDispatcher() {
                override fun dispatch(context: CoroutineContext, block: Runnable) {
                    if (holding) held.add(block) else block.run()
                }
            }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    UploadsScreen(
                        playerBridge = InMemoryPlayerBridge(),
                        onBack = {},
                        repository = repo,
                        ioDispatcher = dispatcher,
                    )
                }
            }
            composeRule.waitForIdle()
            assertAbsent("No uploads yet")

            holding = false
            composeRule.runOnIdle { while (held.isNotEmpty()) held.removeFirst().run() }
            composeRule.waitForIdle()
            assertPresent("2. Al-Baqarah")
        }
    }

    @Test
    fun thePlayingRowIsMarkedAndKeepsItsOptions() {
        withHarness("ui_now_playing") { session, repo, i18n, fontProvider ->
            listOf("a", "b").forEachIndexed { index, id ->
                repo.upsertUpload(
                    seedUpload(repo, id = id).copy(surahNumber = 112 + index, startVerse = null, endVerse = null),
                )
            }
            showUploads(session, i18n, fontProvider, repo)

            clickText("112. Al-Ikhlas")

            composeRule.onNodeWithText("112. Al-Ikhlas").assertIsSelected()
            composeRule.onNodeWithText("113. Al-Falaq")
                .assert(SemanticsMatcher.keyNotDefined(SemanticsProperties.Selected))
            composeRule.onNodeWithTag("collection_now_playing", useUnmergedTree = true).assertExists()
            openOptions(repo.listUploads().indexOfFirst { it.id == "a" })
            assertPresent("Edit Details")
        }
    }
    // @ai-end

    @Test
    fun secondTapOnSaveWhileSavingIsIgnored() {
        withHarness("ui_save_twice") { session, repo, i18n, fontProvider ->
            seedUpload(repo)
            val held = ArrayDeque<Runnable>()
            var holding = false
            val dispatcher = object : CoroutineDispatcher() {
                override fun dispatch(context: CoroutineContext, block: Runnable) {
                    if (holding) held.add(block) else block.run()
                }
            }
            var saves = 0
            val counting = object : UploadsRepository by repo {
                override fun organizeUpload(uploadId: String, draft: UploadOrganizeDraft, nowMs: Long): UserUpload? {
                    saves += 1
                    return repo.organizeUpload(uploadId, draft, nowMs)
                }
            }
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    UploadsScreen(
                        playerBridge = InMemoryPlayerBridge(),
                        onBack = {},
                        repository = counting,
                        ioDispatcher = dispatcher,
                    )
                }
            }
            composeRule.waitForIdle()
            openOptions()
            clickText("Edit Details")
            composeRule.onNodeWithText("Studio").performScrollTo().performClick()
            composeRule.waitForIdle()
            holding = true
            repeat(2) {
                composeRule.onNodeWithText("Save").performScrollTo().performClick()
                composeRule.waitForIdle()
            }
            holding = false
            assertEquals("The sheet stays open while saving", 0, saves)
            assertPresent("Edit Details")
            composeRule.runOnIdle { while (held.isNotEmpty()) held.removeFirst().run() }
            composeRule.waitForIdle()
            assertEquals(1, saves)
            assertAbsent("Edit Details")
        }
    }

    @Test
    fun detailsBeingEditedStayWhenAFoldableIsUnfolded() {
        withHarness("ui_edit_unfold") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo)
            val folded = Configuration().apply { screenWidthDp = 380; screenHeightDp = 800 }
            val unfolded = Configuration().apply { screenWidthDp = 720; screenHeightDp = 800 }
            var configuration by mutableStateOf(folded)
            var saved: UploadOrganizeDraft? = null
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    CompositionLocalProvider(LocalConfiguration provides configuration) {
                        OrganizeRecitationSheet(upload, repo, onDismiss = {}, onSave = { saved = it })
                    }
                }
            }
            composeRule.onNodeWithText("Studio").performScrollTo().performClick()
            composeRule.waitForIdle()
            configuration = unfolded
            composeRule.waitForIdle()
            clickText("Save")
            assertEquals(UploadRecordingType.STUDIO, saved?.recordingType)
        }
    }

    /** The sheet of the reciter page and the player. It closed before it saved once, and what was typed was gone. */
    @Test
    fun detailsThatCannotBeSavedStayOpenWithTheError() {
        withHarness("ui_edit_fails") { session, repo, i18n, fontProvider ->
            val upload = seedUpload(repo)
            var isFull = true
            val failing = object : UploadsRepository by repo {
                override fun organizeUpload(uploadId: String, draft: UploadOrganizeDraft, nowMs: Long): UserUpload? {
                    check(!isFull) { "disk full" }
                    return repo.organizeUpload(uploadId, draft, nowMs)
                }
            }
            var saves = 0
            composeRule.setContent {
                TestShell(session, i18n, fontProvider) {
                    if (saves == 0) {
                        EditUploadDetails(upload = upload, repository = failing, onSaved = { saves += 1 }, onDismiss = {})
                    }
                }
            }
            composeRule.onNodeWithText("Studio").performScrollTo().performClick()
            clickText("Save")
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("An unexpected error occurred. Please try again.")
                    .fetchSemanticsNodes().isNotEmpty()
            }
            assertEquals(0, saves)

            isFull = false
            clickText("Save")
            composeRule.waitUntil(timeoutMillis = 10_000L) { saves == 1 }
            assertEquals(UploadRecordingType.STUDIO, repo.getUpload(upload.id)?.recordingType)
        }
    }

    @Test
    fun aSavedReciterIsFoundWithoutItsHamza() {
        withHarness("ui_custom_reciter_search") { session, repo, i18n, fontProvider ->
            val custom = repo.createCustomReciter("\u0623\u062d\u0645\u062f")
            val upload = seedUpload(repo).copy(reciterId = null, customReciterId = null)
            repo.upsertUpload(upload)
            var saved: UploadOrganizeDraft? = null
            showSheet(session, i18n, fontProvider, repo, upload) { saved = it }

            composeRule.onAllNodes(hasSetTextAction()).onLast().performScrollTo()
                .performTextInput("\u0627\u062d\u0645\u062f")
            composeRule.waitForIdle()
            clickScrolled(custom.name)
            clickScrolled("Save")

            assertEquals(custom.id, saved!!.customReciterId)
        }
    }
    // @ai-end
}
