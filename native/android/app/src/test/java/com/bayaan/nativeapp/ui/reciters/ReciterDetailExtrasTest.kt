// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import android.content.ComponentCallbacks2
import android.content.Context
import android.graphics.Bitmap
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertWidthIsAtLeast
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDisplayed
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiDownloadedSurah
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadCategory
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.analytics.LocalAnalyticsEvents
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.ui.uploads.userRecitationsDir
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import org.junit.Assert.assertEquals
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

/** Reciter page tab bar, upload options, tablet hero, surah info and portrait decoding. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w360dp-h915dp-xxhdpi")
class ReciterDetailExtrasTest {
    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val context: Context get() = ApplicationProvider.getApplicationContext()

    private fun withShell(name: String, language: LanguageCode = LanguageCode.EN, block: ReciterUiTestShell.() -> Unit) {
        ReciterUiTestShell.use(tempFolder.newFolder(name), language) { shell ->
            shell.engine.setPreference("reciterProfileViewMode", "list", 1_000L)
            shell.block()
        }
    }

    @Composable
    private fun ReciterUiTestShell.Page(reciter: FfiCatalogReciter) {
        ReciterDetailScreen(
            repository = session.repository,
            playerBridge = RecordingPlayerBridge(),
            reciterId = reciter.id,
            onBack = {},
            engine = engine,
        )
    }

    private fun waitFor(condition: () -> Boolean) = composeRule.waitUntil(timeoutMillis = 10_000L) {
        composeRule.waitForIdle()
        condition()
    }

    private fun shows(text: String) = composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()

    private fun waitForText(text: String) = waitFor { shows(text) }

    private fun tap(text: String) {
        waitForText(text)
        composeRule.onNodeWithText(text).performClick()
    }

    private fun hasTag(tag: String) = composeRule.onAllNodesWithTag(tag).fetchSemanticsNodes().isNotEmpty()

    private fun ReciterUiTestShell.anyReciter() =
        engine.listRecitersSortedByName(false).first { it.rewayat.isNotEmpty() }

    // ── Rewayah tabs ─────────────────────────────────────────────────────────

    @Test
    fun rewayatTabBarBringsSelectedTabIntoView() = withShell("tabs_centre") {
        val (reciter, streams) = engine.listRecitersSortedByName(false)
            .map { it to engine.sortReciterRewayatForProfile(it.id) }
            .maxBy { it.second.size }
        assertTrue("${reciter.name} has ${streams.size}", streams.size >= 13)
        val last = localizedRewayahTabLabel(streams.last(), engine, strings)
        val myUploads = strings.get("player:reciterProfile.myUploads")
        var selected by mutableIntStateOf(streams.size)
        composeRule.setContent {
            Content {
                RewayatTabBar(rewayat = streams, selectedTabIndex = selected, onSelectTab = {}, engine = engine)
            }
        }
        // The bar scrolls there by itself.
        waitFor {
            composeRule.onAllNodesWithText(last).let { nodes ->
                nodes[nodes.fetchSemanticsNodes().lastIndex].isDisplayed()
            }
        }
        composeRule.onNodeWithText(myUploads).assertIsNotDisplayed()

        selected = 0
        waitFor { composeRule.onNodeWithText(myUploads).isDisplayed() }
    }

    // ── Upload options ───────────────────────────────────────────────────────

    private fun ReciterUiTestShell.seedUpload(reciter: FfiCatalogReciter, id: String, title: String, surah: Int?) {
        val file = File(userRecitationsDir(context.filesDir).apply { mkdirs() }, "$id.mp3")
        file.writeBytes(ByteArray(64) { 1 })
        engine.upsertUserUpload(
            FfiUserUpload(
                id = id,
                localPath = file.name,
                originalFilename = file.name,
                title = title,
                reciterId = reciter.id,
                customReciterId = null,
                surahNumber = surah?.toUShort(),
                startVerse = null,
                endVerse = null,
                durationMs = 95_000uL,
                uploadType = if (surah != null) FfiUserUploadType.SURAH else FfiUserUploadType.OTHER,
                category = if (surah != null) null else FfiUserUploadCategory.OTHER,
                rewayah = null,
                style = null,
                recordingType = null,
                isPersonal = true,
                createdAtMs = 1_000L,
                updatedAtMs = 1_000L,
            ),
        )
    }

    private fun ReciterUiTestShell.openUploads(reciter: FfiCatalogReciter) {
        composeRule.setContent { Content { Page(reciter) } }
        tap(strings.get("player:reciterProfile.myUploads"))
        waitForText(strings.get("player:uploads.addRecitation"))
    }

    private fun openOptions(row: String, marker: String) {
        waitFor { composeRule.onAllNodesWithText(row, substring = true).fetchSemanticsNodes().isNotEmpty() }
        composeRule.onNodeWithText(row, substring = true).performTouchInput { longClick() }
        waitForText(marker)
    }

    @Test
    fun lovingASurahOrAnUploadIsReported() = withShell("love_reported") {
        val reciter = anyReciter()
        seedUpload(reciter, "up-36", "Yasin take", surah = 36)
        val sent = CopyOnWriteArrayList<Pair<String, Map<String, Any?>>>()
        composeRule.setContent {
            CompositionLocalProvider(
                LocalAnalyticsEvents provides BayaanAnalyticsEvents { name, values -> sent += name to values },
            ) {
                Content { Page(reciter) }
            }
        }
        val add = strings.get("sheets:options.addToLoved")
        fun loves() = sent.filter { it.first == "favorite_toggled" }.map { it.second }
        val menus = strings.get("home:surahItem.moreOptions")
        waitFor { composeRule.onAllNodesWithContentDescription(menus).fetchSemanticsNodes().isNotEmpty() }
        composeRule.onAllNodesWithContentDescription(menus).onFirst().performScrollTo().performClick()
        waitForText(add)
        composeRule.onNodeWithText(add).performClick()
        waitFor { loves().size == 1 }
        val surah = engine.listFavoriteSurahs().single().surahNumber.toInt()
        tap(strings.get("player:reciterProfile.myUploads"))
        waitForText(strings.get("player:uploads.addRecitation"))
        openOptions("36. ", add)
        composeRule.onNodeWithText(add).performClick()
        waitFor { loves().size == 2 }
        assertEquals(
            listOf(surah, 36).map { mapOf("surah_id" to it, "reciter_id" to reciter.id, "action" to "add") },
            loves(),
        )
    }

    @Test
    fun anUploadWithASurahCanBeLovedAddedToACollectionAndRead() = withShell("upload_options") {
        val reciter = anyReciter()
        seedUpload(reciter, "up-36", "Yasin take", surah = 36)
        engine.createPlaylist(
            com.bayaan.core.ffi.FfiUserPlaylist(
                id = "pl-1", name = "Mine", description = null, color = "#4F46E5",
                createdAtMs = 1_000L, updatedAtMs = 1_000L, itemCount = 0u,
            ),
        )
        val row = "36. "
        val add = strings.get("sheets:options.addToLoved")
        val remove = strings.get("sheets:options.removeFromLoved")
        fun loved() = engine.listFavoriteSurahs().filter { it.userRecitationId == "up-36" }
        openUploads(reciter)

        openOptions(row, add)
        composeRule.onNodeWithText(add).performClick()
        waitFor { loved().size == 1 }
        assertEquals(reciter.id, loved().single().reciterId)

        openOptions(row, remove)
        composeRule.onNodeWithText(remove).performClick()
        waitFor { loved().isEmpty() }

        openOptions(row, add)
        composeRule.onNodeWithText(strings.get("sheets:options.addToCollection")).performScrollTo().performClick()
        waitForText("Mine")
        composeRule.onNodeWithText("Mine").performScrollTo().performClick()
        waitFor { engine.listPlaylistTracks("pl-1").isNotEmpty() }
        assertEquals("up-36", engine.listPlaylistTracks("pl-1").single().userRecitationId)
        waitFor { !shows("Mine") }

        openOptions(row, add)
        composeRule.onNodeWithText(strings.get("sheets:options.learnAboutSurah")).performScrollTo().performClick()
        waitFor { hasTag("surah_info_sheet") }
    }

    @Test
    fun anUploadWithoutASurahHasNoSurahOptions() = withShell("upload_options_untagged") {
        val reciter = anyReciter()
        seedUpload(reciter, "up-x", "Loose take", surah = null)
        openUploads(reciter)
        openOptions("Loose take", strings.get("common:actions.delete"))
        for (key in listOf("addToLoved", "removeFromLoved", "addToCollection", "learnAboutSurah")) {
            assertTrue(key, !shows(strings.get("sheets:options.$key")))
        }
    }

    @Test
    fun editedDetailsOfAnUploadShowOnThePage() = withShell("upload_edit_details") {
        val reciter = anyReciter()
        seedUpload(reciter, id = "up-1", title = "My recording", surah = null)
        openUploads(reciter)
        openOptions("My recording", strings.get("player:uploadPlaceholder.editDetails"))
        tap(strings.get("player:uploadPlaceholder.editDetails"))
        waitForText(strings.get("common:actions.save"))
        composeRule.onNode(hasSetTextAction() and hasText("My recording")).performTextReplacement("Corrected title")
        tap(strings.get("common:actions.save"))

        waitFor { !shows(strings.get("common:actions.save")) }
        assertEquals("Corrected title", engine.getUserUpload("up-1")?.title)
        waitForText("Corrected title")
    }

    @Test
    fun theButtonsShrinkTheirTextBeforeTheyCutIt() = withShell("small_buttons") {
        val labels = listOf("common:actions.shuffle", "player:reciterProfile.favorite", "common:actions.download").map(strings::get)
        var fontScale by mutableFloatStateOf(1f)
        val reciter = anyReciter()
        composeRule.setContent {
            Content {
                CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
                    Page(reciter)
                }
            }
        }
        fun layoutOf(label: String): TextLayoutResult {
            waitForText(label)
            val results = mutableListOf<TextLayoutResult>()
            composeRule.onNodeWithText(label, useUnmergedTree = true)
                .performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(results) }
            return results.single()
        }
        // Nothing shrinks that fits.
        for (label in labels) assertEquals(label, 13f, layoutOf(label).layoutInput.style.fontSize.value, 0f)

        fontScale = 1.3f
        composeRule.waitForIdle()
        for (label in labels) assertTrue("$label is cut", !layoutOf(label).isLineEllipsized(0))
        assertEquals(13f, layoutOf(labels.first()).layoutInput.style.fontSize.value, 1f)
    }

    // ── Tablet ───────────────────────────────────────────────────────────────

    private fun ReciterUiTestShell.assertHeroDownloadKeepsItsSize() {
        val reciter = anyReciter()
        composeRule.setContent {
            Content {
                val density = LocalDensity.current
                CompositionLocalProvider(LocalDensity provides Density(density.density, fontScale = 1.5f)) {
                    Page(reciter)
                }
            }
        }
        val download = strings.get("common:actions.download")
        waitFor { composeRule.onAllNodesWithContentDescription(download).fetchSemanticsNodes().isNotEmpty() }
        composeRule.onNodeWithContentDescription(download).assertWidthIsAtLeast(44.dp)
        composeRule.onNodeWithContentDescription(download).assertIsDisplayed()
    }

    @Test
    @Config(qualifiers = "w1280dp-h900dp-xhdpi")
    fun tabletHeroButtonsWrapWithLargeText() = withShell("hero_large_text") { assertHeroDownloadKeepsItsSize() }

    @Test
    @Config(qualifiers = "w1280dp-h900dp-xhdpi")
    fun tabletHeroButtonsWrapInArabic() = withShell("hero_arabic", LanguageCode.AR) {
        assertHeroDownloadKeepsItsSize()
    }

    @Test
    @Config(qualifiers = "w800dp-h1280dp-xhdpi")
    fun theTabletDropdownOpensLearnAboutSurah() = withShell("dropdown_learn") {
        val reciter = anyReciter()
        composeRule.setContent { Content { Page(reciter) } }
        val more = strings.get("home:surahItem.moreOptions")
        waitFor { composeRule.onAllNodesWithContentDescription(more).fetchSemanticsNodes().isNotEmpty() }
        composeRule.onAllNodesWithContentDescription(more).onFirst().performClick()
        tap(strings.get("sheets:options.learnAboutSurah"))
        waitFor { hasTag("surah_info_sheet") }
    }

    @Test
    fun theMenuKnowsADownloadOfAnOldAppVersionAndRemovesIt() =
        withShell("old_download") { assertTheMenuRemovesAnOldDownload() }

    @Test
    @Config(qualifiers = "w800dp-h1280dp-xhdpi")
    fun theTabletDropdownKnowsADownloadOfAnOldAppVersionAndRemovesIt() =
        withShell("old_download_tablet") { assertTheMenuRemovesAnOldDownload() }

    private fun ReciterUiTestShell.assertTheMenuRemovesAnOldDownload() {
        val reciter = anyReciter()
        val surah = reciter.rewayat.first().surahList.minOrNull() ?: 1u.toUShort()
        engine.upsertDownloadedSurah(
            FfiDownloadedSurah(reciter.id, "", surah, "downloads/old.mp3", 5uL, 1_700_000_000_000L),
        )
        composeRule.setContent { Content { Page(reciter) } }
        val more = strings.get("home:surahItem.moreOptions")
        waitFor { composeRule.onAllNodesWithContentDescription(more).fetchSemanticsNodes().isNotEmpty() }
        composeRule.onAllNodesWithContentDescription(more).onFirst().performClick()
        tap(strings.get("sheets:downloadOptions.removeTitle"))
        waitForText(strings.get("sheets:downloadOptions.removeMessage"))
        tap(strings.get("common:actions.remove"))
        waitFor { engine.downloadsForReciterSorted(reciter.id).isEmpty() }
    }

    @Test
    fun withoutUploadsTheButtonToAddOneStandsUnderTheText() = withShell("empty_uploads") {
        val reciter = anyReciter()
        composeRule.setContent { Content { Page(reciter) } }
        tap(strings.get("player:reciterProfile.myUploads"))
        waitForText(strings.get("player:uploads.emptySubtitle"))
        fun top(key: String) = composeRule.onNodeWithText(strings.get(key), useUnmergedTree = true)
            .fetchSemanticsNode().positionInRoot.y
        assertTrue(top("player:uploads.addRecitation") > top("player:uploads.emptySubtitle"))
    }

    // ── Portraits ────────────────────────────────────────────────────────────

    @Test
    fun portraitsAreSampledDownToTheShorterSideTheyNeed() {
        assertEquals(1, portraitSampleSize(400, 400))
        assertEquals(1, portraitSampleSize(600, 600))
        assertEquals(2, portraitSampleSize(1024, 1024))
        assertEquals(4, portraitSampleSize(2048, 2048))
        assertEquals(1, portraitSampleSize(4000, 700))
        assertEquals(2, portraitSampleSize(1500, 3000))
        assertEquals(1, portraitSampleSize(-1, -1))
    }

    @Test
    fun aLargePortraitIsDecodedSmallAndCanBeDroppedFromMemory() {
        ReciterPortraitAssets.clearCache()
        val dir = File(context.filesDir, "bayaan_data/reciter-images").apply { mkdirs() }
        val source = Bitmap.createBitmap(2048, 2048, Bitmap.Config.ARGB_8888)
        File(dir, "big-portrait.png").outputStream().use { source.compress(Bitmap.CompressFormat.PNG, 100, it) }
        source.recycle()

        val decoded = ReciterPortraitAssets.loadLocalBitmap(context, "Big Portrait")
        assertNotNull(decoded)
        assertTrue("${decoded!!.width}", decoded.width >= 512 && decoded.width < 2048)
        assertNotNull(ReciterPortraitAssets.cachedLocalBitmap("Big Portrait"))

        ReciterPortraitAssets.memoryCallbacks.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW)
        assertNotNull(ReciterPortraitAssets.cachedLocalBitmap("Big Portrait"))
        ReciterPortraitAssets.memoryCallbacks.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN)
        assertNull(ReciterPortraitAssets.cachedLocalBitmap("Big Portrait"))
        assertNotNull(ReciterPortraitAssets.loadLocalBitmap(context, "Big Portrait"))
        ReciterPortraitAssets.clearCache()
    }

    // @ai-start
    @Test
    @Config(qualifiers = "w1280dp-h900dp-xhdpi")
    fun theTabletStarSaysWhetherTheReciterIsAFavorite() = withShell("hero_favorite") {
        val reciter = anyReciter()
        composeRule.setContent { Content { Page(reciter) } }
        val favorite = strings.get("player:reciterProfile.favorite")
        waitFor { composeRule.onAllNodesWithContentDescription(favorite).fetchSemanticsNodes().isNotEmpty() }

        composeRule.onNodeWithContentDescription(favorite).assertIsNotSelected().performClick()

        waitFor {
            composeRule.onAllNodes(hasContentDescription(favorite) and isSelected())
                .fetchSemanticsNodes().isNotEmpty()
        }
    }
    // @ai-end
}
