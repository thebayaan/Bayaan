// @ai-generated
package com.bayaan.nativeapp.ui.components

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.Density
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.navigation.BayaanNavActions
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.navigation.BayaanShellSidebar
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The phone tab bar at large font sizes and the tablet sidebar's items. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BayaanShellBarsRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private val calls = mutableListOf<String>()

    private val tabs = listOf(
        TabBarItem("home", "Home", BayaanIcon.Home),
        TabBarItem("surahs", "Surahs", BayaanIcon.Quran),
        TabBarItem("search", "Search", BayaanIcon.Search),
        TabBarItem("collection", "Collection", BayaanIcon.Collection),
        TabBarItem("settings", "Settings", BayaanIcon.Settings),
    )

    private fun show(language: LanguageCode = LanguageCode.EN, content: @Composable () -> Unit) {
        val dir = tempFolder.newFolder()
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = File(dir, "user.db").absolutePath,
            initialLanguage = if (language == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir).use { engine ->
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine.engine }, language)
            val catalog = ReadingThemeCatalog.fromFfi(engine.getReadingThemes())
            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, language = language, themeCatalog = catalog) {
                        content()
                    }
                }
            }
            composeRule.waitForIdle()
        }
    }

    private fun barHeight(): Float =
        composeRule.onNodeWithTag("bar").fetchSemanticsNode().size.height.toFloat()

    private fun minimumBarHeight(): Float = with(composeRule.density) { BayaanDimens.TabBarHeight.toPx() }

    // Native graphics: text must have its real height for the bar to have to grow.
    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun theTabBarGrowsSoLargeLabelsAreNotCut() {
        show {
            val density = LocalDensity.current
            CompositionLocalProvider(LocalDensity provides Density(density.density, fontScale = 2f)) {
                BayaanBottomTabBar(
                    items = tabs,
                    selectedKey = "home",
                    onSelect = {},
                    modifier = Modifier.testTag("bar"),
                )
            }
        }
        assertTrue("the bar did not grow", barHeight() > minimumBarHeight() + 1f)
        val bar = composeRule.onNodeWithTag("bar").fetchSemanticsNode()
        val label = composeRule.onNodeWithText("Home", useUnmergedTree = true).fetchSemanticsNode()
        assertTrue(
            "label ends below the bar",
            label.positionInRoot.y + label.size.height <= bar.positionInRoot.y + bar.size.height,
        )
    }

    @Test
    fun theTabBarKeepsItsHeightAtTheNormalFontSize() {
        show {
            BayaanBottomTabBar(items = tabs, selectedKey = "home", onSelect = {}, modifier = Modifier.testTag("bar"))
        }
        assertEquals(minimumBarHeight(), barHeight(), 1f)
        composeRule.onNodeWithText("Home").assertIsSelected()
    }

    @Composable
    private fun Sidebar(labelled: Boolean, route: String = BayaanRoutes.HOME, widthDp: Int = 1280) {
        BayaanShellSidebar(
            items = tabs,
            currentRoute = route,
            ownerTab = "home",
            visibleSection = null,
            requestedSection = CollectionDestination.Hub,
            actions = BayaanNavActions(
                openAdhkarTarget = { _, _, _ -> calls += "adhkar" },
                openCollectionDestination = { calls += "collection:$it" },
                openUploadsWithOrganize = { calls += "uploads" },
            ),
            onTabPress = { calls += "tab:$it" },
            showHomeRoot = {},
            labelled = labelled,
            widthDp = widthDp,
            modifier = Modifier.width(TabletLayout.railWidth(widthDp, labelled)),
        )
    }

    private val sectionKeys = listOf("loved", "downloads", "bookmarks", "notes", "playlists", "reciters", "uploads")

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xhdpi")
    fun theLabelledSidebarListsAdhkarAndCollectionsSections() {
        show { Sidebar(labelled = true, route = BayaanRoutes.ADHKAR_PATTERN) }
        composeRule.onNodeWithText("Bayaan").assertIsDisplayed()
        composeRule.onNodeWithTag("sidebar_collection_header").assertExists()
        composeRule.onNodeWithText("COLLECTION").assertExists()
        composeRule.onNodeWithTag("sidebar_item_collection").assertDoesNotExist()
        composeRule.onNodeWithTag("sidebar_item_adhkar").assertIsSelected()

        composeRule.onNodeWithTag("sidebar_item_adhkar").performClick()
        sectionKeys.forEach { composeRule.onNodeWithTag("sidebar_item_$it").performScrollTo().performClick() }
        composeRule.onNodeWithTag("sidebar_item_settings").assertIsDisplayed()
        composeRule.onNodeWithTag("sidebar_item_settings").performClick()
        composeRule.waitForIdle()

        assertEquals(
            listOf("adhkar") +
                listOf(
                    CollectionDestination.Loved,
                    CollectionDestination.Downloads,
                    CollectionDestination.Bookmarks,
                    CollectionDestination.Notes,
                    CollectionDestination.Playlists,
                    CollectionDestination.FavoriteReciters,
                    CollectionDestination.Hub,
                ).map { "collection:$it" } +
                listOf("uploads", "tab:settings"),
            calls,
        )
    }

    @Test
    @Config(qualifiers = "w800dp-h1280dp-xhdpi")
    fun theRailHasAdhkarAndOneCollectionItem() {
        show { Sidebar(labelled = false, widthDp = 800) }
        composeRule.onNodeWithTag("sidebar_item_adhkar").assertIsDisplayed()
        composeRule.onNodeWithTag("sidebar_item_collection").assertIsDisplayed()
        composeRule.onNodeWithTag("sidebar_item_downloads").assertDoesNotExist()
        composeRule.onNodeWithTag("sidebar_collection_header").assertDoesNotExist()
        composeRule.onNodeWithText("Bayaan").assertDoesNotExist()
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xhdpi")
    fun theSidebarIsLocalized() {
        show(LanguageCode.AR) { Sidebar(labelled = true) }
        composeRule.onNodeWithText("الأذكار").assertExists()
        composeRule.onNodeWithTag("sidebar_collection_header").assertExists()
        composeRule.onNodeWithText("Adhkar").assertDoesNotExist()
        composeRule.onNodeWithText("Loved").assertDoesNotExist()
    }
}
