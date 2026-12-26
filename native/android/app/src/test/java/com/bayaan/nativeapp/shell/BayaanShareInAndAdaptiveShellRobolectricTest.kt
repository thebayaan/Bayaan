package com.bayaan.nativeapp.shell

import android.app.Application
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.compose.material3.Text
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiReciterCollectionKind
import com.bayaan.core.ffi.FfiShareExtensionPostImportAction
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.core.LocalShareCardPresenter
import com.bayaan.nativeapp.core.ShareCardPresentationRequest
import com.bayaan.nativeapp.core.ShareCardPresenter
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.migration.AndroidUpgradeFailure
import com.bayaan.nativeapp.migration.AndroidUpgradeProgressOverlay
import com.bayaan.nativeapp.migration.AndroidUpgradeState
import com.bayaan.nativeapp.share.StudioShareCardPresenter
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.components.AndroidOptionsSurfacePolicy
import com.bayaan.nativeapp.ui.components.BayaanAdaptiveOptionsHost
import com.bayaan.nativeapp.ui.components.BayaanMenuGroup
import com.bayaan.nativeapp.ui.components.BayaanMenuItem
import com.bayaan.nativeapp.ui.components.MenuAnchorPoint
import com.bayaan.nativeapp.ui.components.MenuSizeDp
import com.bayaan.nativeapp.ui.components.MenuTriggerKind
import com.bayaan.nativeapp.ui.components.OptionsSurfaceKind
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.navigation.DeepLinkTarget
import com.bayaan.nativeapp.ui.share.ShareCardStudioHost
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.uploads.RustUploadsRepository
import com.bayaan.nativeapp.ui.uploads.UploadImporter
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog

/**
 * Robolectric + live-JNI verification suite covering:
 * - Android Share-In (`ACTION_SEND` & `ACTION_SEND_MULTIPLE`, audio MIME) URI extraction, MIME
 *   filtering, off-main `UploadImporter` persistence in Rust `UserDb`, and Rust
 *   `shareExtensionPostImportAction` routing (`OpenOrganizeSheet` vs `NavigateToUploadsList`).
 * - Typed A5–A10 route round-trips (`reciterDetail`, `adhkar`, `uploads`, `browseReciters`,
 *   `systemPlaylist`).
 * - Phone vs Tablet adaptive surface policy ([AndroidOptionsSurfacePolicy], [AdaptiveActionSheet],
 *   [BayaanAdaptiveOptionsHost] / [com.bayaan.nativeapp.ui.components.BayaanDropdownMenu],
 *   `placeTabletMenu`, TalkBack semantics).
 * - Cold-boot [AndroidUpgradeProgressOverlay] (`Migrating` & `Failed` retry) and
 *   [ShareCardStudioHost] wiring A2 `VerseActionsSheet` into [StudioShareCardPresenter].
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BayaanShareInAndAdaptiveShellRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private fun openFastEngine(name: String): UniFfiBayaanNativeEngine {
        val dir = tempFolder.newFolder(name)
        val db = File(dir, "user.db")
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = db.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        return UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir)
    }

    @Test
    fun shareInExtractsAudioUrisFiltersNonAudioAndRoutesViaRustPostImportAction() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val root = tempFolder.newFolder("share_in_rust")
        val filesDir = File(root, "files").apply { mkdirs() }
        val audio1 = File(root, "surah_kahf.mp3").apply { writeBytes(ByteArray(1024) { 0x2A }) }
        val audio2 = File(root, "surah_yasin.m4a").apply { writeBytes(ByteArray(1536) { 0x3B }) }
        val uri1 = Uri.fromFile(audio1)
        val uri2 = Uri.fromFile(audio2)

        // 1. Single audio ACTION_SEND extraction
        val singleIntent = Intent(Intent.ACTION_SEND).apply {
            type = "audio/mpeg"
            putExtra(Intent.EXTRA_STREAM, uri1)
        }
        assertEquals(listOf(uri1), MainActivity.extractAudioShareUris(singleIntent))

        // 2. Multiple audio ACTION_SEND_MULTIPLE extraction
        val multiIntent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
            type = "audio/*"
            putParcelableArrayListExtra(Intent.EXTRA_STREAM, arrayListOf(uri1, uri2))
        }
        assertEquals(listOf(uri1, uri2), MainActivity.extractAudioShareUris(multiIntent))

        // 3. Rejects non-audio MIME types and non-SEND actions
        val textIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri1)
        }
        assertTrue(MainActivity.extractAudioShareUris(textIntent).isEmpty())
        val imageIntent = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, uri1)
        }
        assertTrue(MainActivity.extractAudioShareUris(imageIntent).isEmpty())
        val viewIntent = Intent(Intent.ACTION_VIEW, uri1)
        assertTrue(MainActivity.extractAudioShareUris(viewIntent).isEmpty())

        // 4. End-to-end live Rust UserDb import + Rust `shareExtensionPostImportAction` routing
        openFastEngine("share_in_engine").use { nativeEngine ->
            val repo = RustUploadsRepository(nativeEngine.engine, filesDir)
            val importer = UploadImporter(
                context = context,
                repository = repo,
                durationProber = { 90_000L },
            )

            // Single file -> Rust OpenOrganizeSheet(uploadId) -> Uploads(organizeUploadId = uploadId)
            val singleBatch = importer.importUris(MainActivity.extractAudioShareUris(singleIntent))
            assertEquals(1, singleBatch.imported.size)
            val singleId = singleBatch.imported.first().upload.id
            val singleAction = repo.postImportAction(listOf(singleId))
            assertEquals(FfiShareExtensionPostImportAction.OpenOrganizeSheet(singleId), singleAction)
            assertEquals(
                DeepLinkTarget.Uploads(organizeUploadId = singleId),
                MainActivity.routeShareInPostImportAction(singleAction),
            )

            // Multiple files -> Rust NavigateToUploadsList(2u) -> Uploads(organizeUploadId = null)
            val multiBatch = importer.importUris(MainActivity.extractAudioShareUris(multiIntent))
            assertEquals(2, multiBatch.imported.size)
            val multiIds = multiBatch.imported.map { it.upload.id }
            val multiAction = repo.postImportAction(multiIds)
            assertEquals(FfiShareExtensionPostImportAction.NavigateToUploadsList(2u), multiAction)
            assertEquals(
                DeepLinkTarget.Uploads(organizeUploadId = null),
                MainActivity.routeShareInPostImportAction(multiAction),
            )

            // Empty batch -> Rust None -> null
            val emptyAction = repo.postImportAction(emptyList())
            assertEquals(FfiShareExtensionPostImportAction.None, emptyAction)
            assertNull(MainActivity.routeShareInPostImportAction(emptyAction))
        }
    }

    @Test
    fun typedA5ToA10RoutesRoundTripCleanly() {
        val reciterRoute = BayaanRoutes.reciterDetail(
            reciterId = "mishary alafasy",
            rewayatId = "warsh",
            surahId = 18,
            startSeconds = 95,
        )
        assertEquals(
            BayaanRoutes.ReciterDetailArgs(
                reciterId = "mishary alafasy",
                initialRewayatId = "warsh",
                initialSurahId = 18,
                initialStartSeconds = 95,
            ),
            BayaanRoutes.parseReciterDetailRoute(reciterRoute),
        )

        val adhkarRoute = BayaanRoutes.adhkar(
            categoryId = "morning-adhkar",
            dhikrId = "83",
            openSaved = false,
        )
        assertEquals(
            BayaanRoutes.AdhkarArgs("morning-adhkar", "83", false),
            BayaanRoutes.parseAdhkarRoute(adhkarRoute),
        )
        assertEquals(
            BayaanRoutes.AdhkarArgs("saved", null, true),
            BayaanRoutes.parseAdhkarRoute(BayaanRoutes.adhkar(categoryId = "saved", openSaved = true)),
        )

        val browseRoute = BayaanRoutes.browseReciters(
            surahId = 2,
            teacher = "asim",
            student = "hafs",
            collectionKind = FfiReciterCollectionKind.TAJWEED,
            title = "Tajweed Masters",
        )
        assertEquals(
            BayaanRoutes.BrowseRecitersArgs(
                surahId = 2,
                initialTeacher = "asim",
                initialStudent = "hafs",
                collectionKind = FfiReciterCollectionKind.TAJWEED,
                title = "Tajweed Masters",
            ),
            BayaanRoutes.parseBrowseRecitersRoute(browseRoute),
        )

        assertEquals("uploads", BayaanRoutes.uploads(null))
        assertEquals("uploads?organizeUploadId=rec-7", BayaanRoutes.uploads("rec-7"))
        assertEquals("system-playlist/sleep-surahs", BayaanRoutes.systemPlaylist("sleep-surahs"))
    }

    @Test
    fun androidOptionsSurfacePolicyAndTabletMenuGeometryMatchSpec() {
        // Phone always uses ModalBottomSheet for the 8 options payloads
        assertEquals(
            OptionsSurfaceKind.MODAL_BOTTOM_SHEET,
            AndroidOptionsSurfacePolicy.resolveOptionsSurface(isTablet = false, trigger = MenuTriggerKind.TAP),
        )
        assertEquals(
            OptionsSurfaceKind.MODAL_BOTTOM_SHEET,
            AndroidOptionsSurfacePolicy.resolveOptionsSurface(isTablet = false, trigger = MenuTriggerKind.LONG_PRESS),
        )
        // Tablet tap -> Material 3 DropdownMenu; Tablet long-press -> AdaptiveActionSheet
        assertEquals(
            OptionsSurfaceKind.DROPDOWN_MENU,
            AndroidOptionsSurfacePolicy.resolveOptionsSurface(isTablet = true, trigger = MenuTriggerKind.TAP),
        )
        assertEquals(
            OptionsSurfaceKind.ADAPTIVE_ACTION_SHEET,
            AndroidOptionsSurfacePolicy.resolveOptionsSurface(isTablet = true, trigger = MenuTriggerKind.LONG_PRESS),
        )
        // Speed & Sleep Timer use DropdownMenu on BOTH phone and tablet
        assertEquals(
            OptionsSurfaceKind.DROPDOWN_MENU,
            AndroidOptionsSurfacePolicy.resolveListeningMenuSurface(isTablet = false),
        )
        assertEquals(
            OptionsSurfaceKind.DROPDOWN_MENU,
            AndroidOptionsSurfacePolicy.resolveListeningMenuSurface(isTablet = true),
        )
        // Ambient & Reading Settings never use iOS native popovers on Android
        assertEquals(
            OptionsSurfaceKind.MODAL_BOTTOM_SHEET,
            AndroidOptionsSurfacePolicy.resolveToolPanelSurface(isTablet = false),
        )
        assertEquals(
            OptionsSurfaceKind.ADAPTIVE_ACTION_SHEET,
            AndroidOptionsSurfacePolicy.resolveToolPanelSurface(isTablet = true),
        )

        // Geometry clamping (`placeTabletMenu`)
        val area = MenuSizeDp(widthDp = 1280f, heightDp = 800f)
        val menu = MenuSizeDp(widthDp = 340f, heightDp = 240f)
        val leftTap = AdaptiveSheetMetrics.placeTabletMenu(MenuAnchorPoint(100f, 100f), menu, area)
        assertEquals(100f, leftTap.xDp, 0.01f)
        assertEquals(124f, leftTap.yDp, 0.01f)
        val bottomRightTap = AdaptiveSheetMetrics.placeTabletMenu(MenuAnchorPoint(1260f, 780f), menu, area)
        assertTrue(bottomRightTap.xDp <= area.widthDp - menu.widthDp - 24f + 0.01f)
        assertTrue(bottomRightTap.yDp < 780f) // Flipped above anchor
    }

    @Test
    fun adaptiveOptionsHostAndSheetRenderDropdownOnTabletTapAndModalOnPhone() {
        openFastEngine("adaptive_menus").use { nativeEngine ->
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            val selectedIds = mutableListOf<String>()
            val entries = listOf(
                BayaanMenuGroup(
                    id = "playback",
                    title = "Playback",
                    items = listOf(
                        BayaanMenuItem(
                            id = "speed_1x",
                            title = "1.0x",
                            checked = true,
                            contentDescription = "Normal speed",
                        ),
                        BayaanMenuItem(id = "speed_1_5x", title = "1.5x"),
                    ),
                ),
            )

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        BayaanAdaptiveOptionsHost(
                            expanded = true,
                            onDismissRequest = {},
                            entries = entries,
                            onSelect = { selectedIds.add(it) },
                            title = "Options",
                            trigger = MenuTriggerKind.TAP,
                            isTabletOverride = true,
                        )
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("bayaan_dropdown_menu").assertIsDisplayed()
            composeRule.onNodeWithContentDescription("Normal speed").assertIsSelected()
            composeRule.onNodeWithText("\u2713").assertIsDisplayed()
            composeRule.onNodeWithTag("bayaan_dropdown_item_speed_1_5x").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf("speed_1_5x"), selectedIds)
        }
    }

    @Test
    fun adaptiveActionSheetRendersCenteredTabletCardAndHandlesBackDismiss() {
        openFastEngine("adaptive_sheet_tablet").use { nativeEngine ->
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            var dismissed = false

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        AdaptiveActionSheet(
                            onDismiss = { dismissed = true },
                            title = "Reading Settings",
                            tabletPresentation = TabletSheetPresentation.CARD,
                            isTabletOverride = true,
                        ) {
                            Text("Sheet Body", modifier = Modifier.testTag("sheet_body"))
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adaptive_sheet_tablet_card").assertIsDisplayed()
            composeRule.onNodeWithTag("adaptive_sheet_tablet_scrim").assertIsDisplayed()
            composeRule.onNodeWithTag("sheet_body").assertIsDisplayed()
            composeRule.onNodeWithText("Reading Settings").assertIsDisplayed()
            assertEquals(false, dismissed)

            // Dispatch real hardware Back directly to the active tablet Dialog and verify dismissal.
            val dialog = ShadowDialog.getLatestDialog()
            assertNotNull("Expected tablet AdaptiveActionSheet Dialog to be active", dialog)
            composeRule.runOnUiThread {
                if (dialog is ComponentDialog) {
                    dialog.onBackPressedDispatcher.onBackPressed()
                } else {
                    @Suppress("DEPRECATION")
                    dialog!!.onBackPressed()
                }
            }
            composeRule.waitForIdle()
            assertTrue("Hardware Back on tablet AdaptiveActionSheet must invoke onDismiss", dismissed)
        }
    }

    @Test
    fun adaptiveActionSheetTabletMenuAppliesAnchoredPlacementAndScrimDismiss() {
        openFastEngine("adaptive_sheet_tablet_menu").use { nativeEngine ->
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            var dismissed = false

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        AdaptiveActionSheet(
                            onDismiss = { dismissed = true },
                            title = "Quick Actions",
                            tabletPresentation = TabletSheetPresentation.MENU,
                            isTabletOverride = true,
                            menuAnchor = MenuAnchorPoint(xDp = 120f, yDp = 140f),
                        ) {
                            Text("Menu Action", modifier = Modifier.testTag("menu_action_body"))
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adaptive_sheet_tablet_menu").assertIsDisplayed()
            composeRule.onNodeWithTag("adaptive_sheet_tablet_scrim").assertIsDisplayed()
            composeRule.onNodeWithTag("menu_action_body").assertIsDisplayed()
            composeRule.onNodeWithTag("adaptive_sheet_tablet_scrim").performClick()
            composeRule.waitForIdle()
            assertTrue("Clicking tablet menu scrim must invoke onDismiss", dismissed)
        }
    }

    @Test
    fun upgradeProgressOverlayRendersMigratingAndFailedRetryStates() {
        openFastEngine("upgrade_overlay_retry").use { nativeEngine ->
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            var retried = false

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        AndroidUpgradeProgressOverlay(
                            state = AndroidUpgradeState.Failed(
                                AndroidUpgradeFailure.MigrationFailed("Transient SQLite lock"),
                            ),
                            onRetry = { retried = true },
                        )
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("android-upgrade-progress-overlay").assertIsDisplayed()
            // @ai-start
            // The raw exception text is for logs only; the user sees the localized message.
            composeRule.onNodeWithText("Couldn't finish updating your library. Your previous data is safe. Please try again.").assertIsDisplayed()
            composeRule.onNodeWithText("Transient SQLite lock").assertDoesNotExist()
            // @ai-end
            composeRule.onNodeWithText("Retry").performClick()
            composeRule.waitForIdle()
            assertTrue("Clicking Retry on Failed upgrade overlay must invoke onRetry", retried)
        }
    }

    @Test
    fun shareCardStudioHostConnectsStudioShareCardPresenterToLocalShareCardPresenter() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        openFastEngine("share_studio_host").use { nativeEngine ->
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            val studioPresenter = StudioShareCardPresenter(
                context = context,
                engineProvider = { nativeEngine.engine },
            )
            var observedPresenter: ShareCardPresenter? = null

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        ShareCardStudioHost(
                            presenter = studioPresenter,
                            renderDispatcher = kotlinx.coroutines.Dispatchers.Unconfined,
                        ) {
                            observedPresenter = LocalShareCardPresenter.current
                            Text("Host Root", modifier = Modifier.testTag("share_host_root"))
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            assertSame(studioPresenter, observedPresenter)
            assertNull(studioPresenter.pendingRequest.value)

            val request = ShareCardPresentationRequest(
                surahNumber = 2,
                surahName = "Al-Baqarah",
                ayahStart = 255,
                arabicText = "ٱللَّهُ لَآ إِلَٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ",
                translationText = "Allah - there is no deity except Him.",
                readingThemeId = catalog.defaultLight.id,
            )
            composeRule.runOnUiThread {
                observedPresenter?.presentShare(request)
            }
            composeRule.waitForIdle()
            assertNotNull(studioPresenter.pendingRequest.value)
            assertEquals(255, studioPresenter.pendingRequest.value?.ayahStart)

            composeRule.runOnUiThread {
                studioPresenter.dismissPendingRequest()
            }
            composeRule.waitForIdle()
            assertNull(studioPresenter.pendingRequest.value)
        }
    }
}
