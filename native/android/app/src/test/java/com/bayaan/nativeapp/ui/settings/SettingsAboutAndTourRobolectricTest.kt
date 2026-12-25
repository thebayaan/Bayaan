// @ai-generated
package com.bayaan.nativeapp.ui.settings

import android.app.Application
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.UploadFile
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.resilience.ExternalLinkLaunchResult
import com.bayaan.nativeapp.ui.resilience.PlayReviewHelper
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** About, credits, what's new and the first tour. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SettingsAboutAndTourRobolectricTest : SettingsRobolectricTestBase() {

    @Test
    fun creditsWhatsNewAndPlayReviewHelperHydrateStrictlyFromRust() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        openFastEngine("meta_credits_review").use { nativeEngine ->
            val engine = nativeEngine.engine

            // 1. Credits: exact 6 categories & 26 items, preserving Latin digits in Arabic.
            val sections = engine.settingsCreditsSections()
            assertEquals("Credits must have exact 6 categories", 6, sections.size)
            assertEquals("Credits must have exact 26 items", 26, sections.sumOf { it.items.size })
            val preserveDigitItems = sections.flatMap { it.items }.filter { it.preserveLatinDigits }
            assertTrue("License/version credit items must mark preserveLatinDigits=true", preserveDigitItems.isNotEmpty())
            engine.setLanguage(FfiLanguageCode.AR)
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val licenseItem = preserveDigitItems.first { it.descriptionI18nKey.contains("wikipediaNames") }
            val resolvedDesc = resolveCreditDescription(
                item = licenseItem,
                engine = engine,
                strings = i18nAr.strings.value,
                appName = "Bayaan",
                supportUrl = "https://bayaan.app/support",
            )
            assertTrue(
                "CC BY-SA 4.0 must keep Latin digits in Arabic (got: $resolvedDesc)",
                resolvedDesc.contains("4.0"),
            )

            // 2. WhatsNew: 5 changelog releases, 3 user-facing display sections (zero technical), 21 onboarding pages.
            val releases = engine.settingsChangelogReleases()
            assertEquals("Changelog must contain 5 releases", 5, releases.size)
            val displaySections = engine.settingsChangelogDisplaySections()
            assertEquals(listOf("features", "improvements", "fixes"), displaySections.map { it.key })
            assertEquals("WhatsNew onboarding must contain 21 pages", 21, engine.settingsWhatsNewAllPages().size)

            // 3. PlayReviewHelper: primary market:// launch + HTTPS fallback + @Bayaan:hasRated persisted in Rust.
            assertFalse(PlayReviewHelper.hasUserRated(engine))
            val launchedUris = mutableListOf<String>()
            val primaryRes = PlayReviewHelper.openPlayStoreReview(
                context = context,
                engine = engine,
                intentLauncher = { intent: Intent -> launchedUris.add(intent.dataString.orEmpty()) },
            )
            assertTrue(primaryRes is ExternalLinkLaunchResult.OpenedPrimary)
            assertTrue(
                "Primary review URI must use market://details?id=com.bayaan.app",
                launchedUris.single().startsWith("market://details?id=com.bayaan.app"),
            )
            assertTrue(
                "@Bayaan:hasRated must persist in Rust UserDb",
                PlayReviewHelper.hasUserRated(engine),
            )

            // Simulate Play Store missing -> ActivityNotFoundException triggers HTTPS Play Store fallback.
            val fallbackUris = mutableListOf<String>()
            val fallbackRes = PlayReviewHelper.openPlayStoreReview(
                context = context,
                engine = engine,
                intentLauncher = { intent: Intent ->
                    val uri = intent.dataString.orEmpty()
                    fallbackUris.add(uri)
                    if (uri.startsWith("market://")) throw ActivityNotFoundException("No Play Store")
                },
            )
            assertTrue(fallbackRes is ExternalLinkLaunchResult.OpenedFallback)
            assertEquals(2, fallbackUris.size)
            assertTrue(fallbackUris[1].startsWith("https://play.google.com/store/apps/details?id=com.bayaan.app"))
        }
    }

    @Test
    fun aboutPageRendersLauncherIconWithoutUntranslatedDebugOrCoreLeaksInArabic() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("about_ar_rtl"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val catalog = session.repository.getReadingThemeCatalog()

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18nAr) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                        AboutPage(onBack = {}, engine = engine)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("about_app_icon").assertIsDisplayed()
            // @ai-start
            composeRule.onNodeWithTag("about_app_icon")
                .assertContentDescriptionEquals(engine.settingsAboutMetadata().appName)
            // @ai-end
            assertTrue(composeRule.onAllNodesWithText("Debug", substring = true).fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithText("Core", substring = true).fetchSemanticsNodes().isEmpty())
        }
    }

    @Test
    fun whatsNewModalRendersAll21PagesAndDismissesOnSkip() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("whats_new_modal_ui"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val catalog = session.repository.getReadingThemeCatalog()
            val pages = WhatsNewController.allPages(engine)
            assertEquals(21, pages.size)
            var dismissed = false

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        WhatsNewModalContent(pages = pages, appName = "Bayaan", onDismiss = { dismissed = true })
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("whats_new_modal").assertIsDisplayed()
            composeRule.onNodeWithTag("whats_new_dot_indicator").assertIsDisplayed()
            // @ai-start
            composeRule.onNodeWithTag("whats_new_app_icon").assertIsDisplayed()
            // @ai-end
            composeRule.onNodeWithTag("whats_new_cta_button").assertIsDisplayed()
            composeRule.onNodeWithTag("whats_new_skip_button").performClick()
            composeRule.waitForIdle()
            assertTrue("Tapping Skip must invoke onDismiss", dismissed)
        }
    }

    @Test
    fun whatsNewPageRenders5Releases3NonTechnicalSectionsAndLocalizedUtcDates() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("whats_new_page_ui"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.EN)
            val catalog = session.repository.getReadingThemeCatalog()
            val releases = engine.settingsChangelogReleases()
            assertEquals(5, releases.size)

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        WhatsNewPage(onBack = {}, engine = engine)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_whats_new_page").assertIsDisplayed()
            composeRule.onNodeWithTag("whats_new_release_pills").assertIsDisplayed()
            releases.forEach { rel ->
                composeRule.onNodeWithTag("whats_new_release_${rel.version}").assertExists()
            }
            composeRule.onNodeWithTag("whats_new_section_technical").assertDoesNotExist()
            val enDate = formatUtcReleaseDate(releases.first().releaseDate, LanguageCode.EN, engine)
            val arDate = formatUtcReleaseDate(releases.first().releaseDate, LanguageCode.AR, engine)
            assertTrue("EN UTC date must be non-blank", enDate.isNotBlank())
            assertTrue("AR UTC date must contain Arabic-Indic digits (got: $arDate)", arDate.any { it in '\u0660'..'\u0669' })
        }
    }

    @Test
    fun creditsPageRendersAll6SectionsAndPreservesLatinDigitsInArabic() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("credits_page_ui"),
            ioDispatcher = Dispatchers.Unconfined,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val i18nAr = BayaanLocalizationController(UniFfiRustI18nBridge { engine }, LanguageCode.AR)
            val catalog = session.repository.getReadingThemeCatalog()
            val sections = engine.settingsCreditsSections()
            assertEquals(6, sections.size)

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18nAr) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = LanguageCode.AR, themeCatalog = catalog) {
                        CreditsPage(onBack = {}, engine = engine)
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("settings_credits_page").assertIsDisplayed()
            sections.forEach { section ->
                composeRule.onNodeWithTag("credits_section_${section.id}").performScrollTo().assertIsDisplayed()
            }
            assertTrue(
                "CreditsPage must preserve Latin '4.0' license digits in Arabic UI",
                composeRule.onAllNodesWithText("4.0", substring = true).fetchSemanticsNodes().isNotEmpty(),
            )
        }
    }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    @Config(sdk = [34], application = Application::class, qualifiers = "w360dp-h480dp-xhdpi")
    fun aLongTourPageScrollsToItsLastLine() = withSettingsHarness("tour_scroll") {
        val longest = engine.settingsWhatsNewAllPages()
            .maxByOrNull { text(it.descriptionI18nKey).length }!!
        show {
            CompositionLocalProvider(
                LocalDensity provides Density(LocalDensity.current.density, fontScale = 2f),
            ) {
                WhatsNewModalContent(pages = listOf(longest), appName = "Bayaan", onDismiss = {})
            }
        }
        val description = composeRule.onNodeWithTag("whats_new_page_description_0")
        fun bottom() = description.getUnclippedBoundsInRoot().bottom
        val dotsTop = composeRule.onNodeWithTag("whats_new_dot_indicator").getUnclippedBoundsInRoot().top
        assertTrue("The page must be too long for this window", bottom() > dotsTop)

        composeRule.onNode(
            SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange) and
                hasAnyDescendant(hasTestTag("whats_new_page_description_0")),
        ).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 100_000f) }
        composeRule.waitForIdle()

        description.assertIsDisplayed()
        assertTrue(bottom() <= dotsTop)
    }

    @Test
    fun everyTourAndChangelogIconHasItsOwnDrawing() = withSettingsHarness("tour_icons") {
        val pages = engine.settingsWhatsNewAllPages().filter { it.icon != "app-icon" }
            .map { it.icon to it.customIconName }
        val highlights = engine.settingsChangelogReleases()
            .flatMap { release -> release.highlights.map { it.icon to null } }
        (pages + highlights).forEach { (icon, custom) ->
            assertNotEquals("$icon / $custom", Icons.Outlined.AutoAwesome, resolveWhatsNewIcon(icon, custom))
        }
        assertEquals(Icons.Outlined.UploadFile, resolveWhatsNewIcon("cloud-upload-outline", null))
        assertEquals(Icons.Outlined.BookmarkBorder, resolveWhatsNewIcon("bookmark-outline", null))
        assertEquals(
            BayaanMushafIcons.StackedVolumes,
            resolveWhatsNewIcon("language-outline", "StackedVolumesIcon"),
        )
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w360dp-h640dp-xhdpi")
    fun theTourIsACardOverTheDimmedAppAndItsButtonsStayOnIt() = withSettingsHarness("tour_card") {
        val pages = engine.settingsWhatsNewAllPages()
        show { WhatsNewModalContent(pages = pages, appName = "Bayaan", onDismiss = {}) }

        val window = composeRule.onNodeWithTag("whats_new_modal").getUnclippedBoundsInRoot()
        val card = composeRule.onNodeWithTag("whats_new_card").getUnclippedBoundsInRoot()
        assertTrue("narrower than the window: $card in $window", card.width < window.width - 40.dp)
        assertTrue("no taller than 72% of it: $card", card.bottom - card.top <= (window.bottom - window.top) * 0.72f + 1.dp)
        assertTrue("centred: $card", card.left > window.left && card.top > window.top && card.bottom < window.bottom)
        listOf("whats_new_skip_button", "whats_new_dot_indicator", "whats_new_cta_button").forEach { tag ->
            val part = composeRule.onNodeWithTag(tag).assertIsDisplayed().getUnclippedBoundsInRoot()
            assertTrue(
                "$tag is on the card: $part in $card",
                part.left >= card.left && part.right <= card.right && part.top >= card.top && part.bottom <= card.bottom,
            )
        }

        composeRule.onNodeWithTag("whats_new_page_title_0").assertIsDisplayed()
        composeRule.onNodeWithTag("whats_new_cta_button").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("whats_new_page_title_1").assertIsDisplayed()
        composeRule.onNodeWithTag("whats_new_page_title_0").assertIsNotDisplayed()
    }

    @Test
    fun theTourCardAndItsDotsFitTheWindow() {
        assertEquals(312.dp, whatsNewCardSize(360.dp, 640.dp, 1f).width)
        assertEquals(420.dp, whatsNewCardSize(900.dp, 1200.dp, 1f).width)
        assertEquals(461f, whatsNewCardSize(360.dp, 640.dp, 1f).height.value, 1f)
        assertEquals(1f, whatsNewDotFit(5, 240.dp), 0f)
        // 20 gaps of 8 + 6 and the wide dot: 300dp for 21 pages.
        assertEquals(0.8f, whatsNewDotFit(21, 240.dp), 0.001f)
    }

    @Test
    fun theTourDialogDimsOnlyOnceAndSettles() = withSettingsHarness("tour_dialog") {
        val pages = engine.settingsWhatsNewAllPages()
        show { WhatsNewModal(pages = pages, appName = "Bayaan", onDismiss = {}) }

        composeRule.onNodeWithTag("whats_new_card").assertIsDisplayed()
        val window = org.robolectric.shadows.ShadowDialog.getLatestDialog().window!!
        assertEquals("the content draws the scrim", 0f, window.attributes.dimAmount, 0f)
        val bars = androidx.core.view.WindowCompat.getInsetsController(window, window.decorView)
        assertFalse("light icons over the scrim", bars.isAppearanceLightStatusBars)
    }

    @Test
    fun theAboutPageShowsTheVersionWithoutTheBuildNumber() = withSettingsHarness("about_version") {
        show { AboutPage(onBack = {}, engine = engine) }
        val label = i18n.strings.value.format(
            "settings:version.label",
            mapOf("version" to com.bayaan.nativeapp.BuildConfig.VERSION_NAME),
        )
        composeRule.onNodeWithText(label).assertExists()
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h4000dp-xhdpi")
    fun theReleaseStripSaysWhichReleaseIsShownAndArabicDatesStartWithTheDay() =
        withSettingsHarness("release_pills") {
            val releases = engine.settingsChangelogReleases()
            show { WhatsNewPage(onBack = {}, engine = engine) }
            fun pill(index: Int) = composeRule.onNodeWithTag("whats_new_release_${releases[index].version}")
            pill(0).assertIsSelected()
            pill(1).assertIsNotSelected().performClick()
            composeRule.waitForIdle()
            pill(1).assertIsSelected()
            pill(0).assertIsNotSelected()

            assertEquals("October 18, 2026", formatUtcReleaseDate("2026-10-18", LanguageCode.EN, null))
            assertEquals(
                "\u0661\u0668 \u0623\u0643\u062a\u0648\u0628\u0631 \u0662\u0660\u0662\u0666",
                formatUtcReleaseDate("2026-10-18", LanguageCode.AR, engine),
            )
        }
}
