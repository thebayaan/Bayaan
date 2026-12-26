// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeRight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The page inside a scrolling parent, and its size on the windows a reader has. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class MushafPageFrameRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private fun withRepository(block: (BayaanRepository, ReadingThemeSpec) -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { block(it.repository, it.repository.getReadingThemeCatalog().defaultLight) }
    }

    // ── Gestures ─────────────────────────────────────────────────────────────

    private var taps = 0
    private var longPresses = 0

    private fun Modifier.countGestures() = mushafAndroidGestures(
        gestureKey = "page",
        onSingleTap = { taps += 1 },
        onLongPressAt = { longPresses += 1 },
    )

    /** Moves the finger [step] every 50 ms for 600 ms, longer than a long press takes. */
    private fun dragSlowly(tag: String, step: Offset) {
        composeRule.onNodeWithTag(tag).performTouchInput {
            down(center)
            repeat(12) {
                advanceEventTime(50L)
                moveBy(step)
            }
            up()
        }
        composeRule.waitForIdle()
    }

    @Test
    fun aSlowDragOfThePagerIsNeitherTapNorLongPress() {
        composeRule.setContent {
            HorizontalPager(rememberPagerState { 3 }, Modifier.fillMaxSize().testTag("pager")) {
                Box(Modifier.fillMaxSize().countGestures())
            }
        }
        dragSlowly("pager", Offset(-10f, 0f))
        assertEquals("taps", 0, taps)
        assertEquals("long presses", 0, longPresses)
    }

    @Test
    fun aSlowScrollOfTheListIsNeitherTapNorLongPress() {
        var firstOffset = 0
        composeRule.setContent {
            val state = rememberLazyListState()
            firstOffset = state.firstVisibleItemScrollOffset
            LazyColumn(state = state, modifier = Modifier.fillMaxSize().testTag("list")) {
                items(3) { Box(Modifier.fillMaxWidth().height(900.dp).countGestures()) }
            }
        }
        dragSlowly("list", Offset(0f, -10f))
        assertTrue("the list scrolled", firstOffset > 0)
        assertEquals("taps", 0, taps)
        assertEquals("long presses", 0, longPresses)
    }

    // ── Facing pages ─────────────────────────────────────────────────────────

    @Test
    @Config(qualifiers = "w1280dp-h800dp-land-mdpi")
    fun aSpreadKeepsTheEvenPageTheReaderIsOn() = withRepository { repository, theme ->
        val reported = mutableListOf<Int>()
        var currentPage by mutableIntStateOf(312)
        composeRule.setContent { Spread(currentPage, repository, theme) { reported += it } }
        composeRule.waitForIdle()
        assertEquals("opening on 312", emptyList<Int>(), reported)

        currentPage = 4
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("mushaf_paper_sheet_4").assertExists()
        assertEquals("jump to 4", emptyList<Int>(), reported)

        // Right to left: a swipe to the right turns to the next spread.
        composeRule.onNodeWithTag("spread").performTouchInput { swipeRight() }
        composeRule.waitForIdle()
        assertEquals(listOf(5), reported)
    }

    @Test
    @Config(qualifiers = "w1600dp-h1000dp-land-mdpi")
    fun facingPagesStayCentredAndNarrow() = withRepository { repository, theme ->
        composeRule.setContent { Spread(1, repository, theme) {} }
        val right = composeRule.onNodeWithTag("mushaf_paper_sheet_1").getUnclippedBoundsInRoot()
        val left = composeRule.onNodeWithTag("mushaf_paper_sheet_2").getUnclippedBoundsInRoot()
        assertTrue("right ${right.right - right.left}", right.right - right.left <= 640.dp)
        assertEquals("centred", left.left.value, (1600.dp - right.right).value, 1.5f)
        // The outer margin of a book page is 12dp.
        assertEquals((1600f - 2 * 640f - 12f) / 2f + 12f, left.left.value, 1.5f)
    }

    // ── One page ─────────────────────────────────────────────────────────────

    @Test
    @Config(qualifiers = "w915dp-h411dp-land-mdpi")
    fun aPhoneHeldSidewaysScrollsThePage() = withRepository { repository, theme ->
        composeRule.setContent { Page(repository, theme) }
        composeRule.onNodeWithTag("mushaf_page_scroll_3").assert(hasScrollAction())
        val sheet = composeRule.onNodeWithTag("mushaf_paper_sheet_3").getUnclippedBoundsInRoot()
        assertTrue("height ${sheet.bottom - sheet.top}", sheet.bottom - sheet.top > (15 * 915 * 0.1).dp)
    }

    @Test
    fun aPageOfTheVerticalScrollHasNoGutters() = withRepository { repository, theme ->
        var paged by mutableStateOf(true)
        composeRule.setContent {
            LazyColumn(Modifier.fillMaxSize()) {
                item { Page(repository, theme, continuous = !paged, modifier = if (paged) Modifier.height(915.dp) else Modifier) }
            }
        }
        fun height(): Dp = composeRule.onNodeWithTag("mushaf_paper_sheet_3").getUnclippedBoundsInRoot()
            .let { it.bottom - it.top }
        assertTrue(height() > 900.dp)
        paged = false
        composeRule.waitForIdle()
        assertEquals(15 * 39.5f, height().value, 1f)
        assertFalse(height() > 600.dp)
    }

    // @ai-start
    /** The jump back found the pager still on the old spread, only moved, and left it between the two. */
    @Test
    @Config(qualifiers = "w1280dp-h800dp-land-mdpi")
    fun aQuickJumpBackEndsOnWholePages() = withRepository { repository, theme ->
        var page by mutableIntStateOf(3)
        composeRule.setContent { Spread(page, repository, theme) {} }
        composeRule.waitForIdle()
        fun rightEdge() = composeRule.onNodeWithTag("mushaf_paper_sheet_3").getUnclippedBoundsInRoot().right
        val atRest = rightEdge()

        composeRule.mainClock.autoAdvance = false
        composeRule.runOnUiThread { page = 5 }
        // Until the turn has just begun: the pager still counts the old spread as the current one.
        var frames = 0
        while (rightEdge() == atRest && frames < 60) {
            composeRule.mainClock.advanceTimeByFrame()
            composeRule.waitForIdle()
            frames += 1
        }
        assertNotEquals("the turn has not begun", atRest, rightEdge())
        composeRule.runOnUiThread { page = 3 }
        composeRule.mainClock.autoAdvance = true
        composeRule.waitForIdle()

        assertEquals(atRest, rightEdge())
    }
    // @ai-end

    @Composable
    private fun Spread(currentPage: Int, repository: BayaanRepository, theme: ReadingThemeSpec, onSettled: (Int) -> Unit) {
        MushafSpreadView(
            currentPage = currentPage,
            pages = MushafPageDataMap(),
            repository = repository,
            renderer = MushafRenderer.DK_V2,
            rewayah = RewayahId.HAFS,
            pageDesign = MushafPageDesign.BOOK,
            themeSpec = theme,
            tajweedEnabled = false,
            showRewayahDiffs = false,
            allahNameHighlightEnabled = false,
            allahNameColor = null,
            activePlayingVerses = emptySet(),
            userAnnotations = MushafUserAnnotations(),
            searchHighlightedVerse = null,
            arabicTextWeight = MushafTextWeight.NORMAL,
            onViewportMeasured = { _, _ -> },
            onSpreadSettled = onSettled,
            onToggleImmersive = {},
            onLongPressDk = { _, _ -> },
            onLongPressQcf = { _, _, _, _ -> },
            onLongPressNotReady = {},
            modifier = Modifier.testTag("spread"),
        )
    }

    @Composable
    private fun Page(
        repository: BayaanRepository,
        theme: ReadingThemeSpec,
        modifier: Modifier = Modifier,
        continuous: Boolean = false,
    ) {
        MushafPageFrame(
            pageNumber = 3,
            pageData = null,
            repository = repository,
            renderer = MushafRenderer.DK_V2,
            rewayah = RewayahId.HAFS,
            pageDesign = MushafPageDesign.FULLSCREEN,
            themeSpec = theme,
            tajweedEnabled = false,
            showRewayahDiffs = false,
            allahNameHighlightEnabled = false,
            allahNameColor = null,
            activePlayingVerses = emptySet(),
            userAnnotations = MushafUserAnnotations(),
            searchHighlightedVerse = null,
            arabicTextWeight = MushafTextWeight.NORMAL,
            onViewportMeasured = { _, _ -> },
            onToggleImmersive = {},
            onLongPressDk = {},
            onLongPressQcf = { _, _, _ -> },
            onLongPressNotReady = {},
            modifier = modifier,
            continuous = continuous,
        )
    }
}
