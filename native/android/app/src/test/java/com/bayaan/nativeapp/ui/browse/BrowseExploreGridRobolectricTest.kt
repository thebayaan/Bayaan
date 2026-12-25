// @ai-generated
package com.bayaan.nativeapp.ui.browse

import android.app.Application
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertHeightIsEqualTo
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.ui.reciters.ReciterUiTestShell
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BrowseExploreGridRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun playlists(shell: ReciterUiTestShell) = shell.engine.listSystemPlaylistsLocalized().map { pl ->
        ExploreBentoPlaylistInput(
            id = pl.id,
            titleEn = pl.titleEn,
            titleAr = pl.titleAr,
            subtitleEn = "",
            subtitleAr = "",
            accentHex = "#1E40AF",
            heightMultiplier = 2,
            isLeftColumn = pl.order.toInt() % 2 == 0,
            order = pl.order.toInt(),
        )
    }

    @Test
    fun aHoistedScrollStateKeepsThePositionWhenTheGridComesBack() =
        ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
            val scrollState = ScrollState(0)
            val inputs = playlists(shell)
            var shown by mutableStateOf(true)
            composeRule.setContent {
                shell.Content {
                    if (shown) {
                        ExploreBentoGrid(
                            playlists = inputs,
                            onOpenBrowseAllReciters = {},
                            onOpenBrowseAllSurahs = {},
                            onOpenSystemPlaylist = {},
                            bottomContentPadding = 0.dp,
                            scrollState = scrollState,
                        )
                    }
                }
            }
            composeRule.onNodeWithTag("explore_tile_${inputs.maxBy { it.order }.id}").performScrollTo()
            composeRule.waitForIdle()
            val position = scrollState.value
            assertTrue("the grid must have scrolled", position > 0)

            composeRule.runOnIdle { shown = false }
            composeRule.waitForIdle()
            composeRule.runOnIdle { shown = true }
            composeRule.waitForIdle()
            assertEquals(position, scrollState.value)
        }

    @Test
    @Config(qualifiers = "w673dp-h841dp-xhdpi")
    fun aTabletPaneBesideTheRailKeepsTheTabletTiles() =
        ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
            val inputs = playlists(shell)
            composeRule.setContent {
                shell.Content {
                    Box(Modifier.width(585.dp)) {
                        ExploreBentoGrid(
                            playlists = inputs,
                            onOpenBrowseAllReciters = {},
                            onOpenBrowseAllSurahs = {},
                            onOpenSystemPlaylist = {},
                            bottomContentPadding = 0.dp,
                        )
                    }
                }
            }
            composeRule.onNodeWithTag("explore_tile_all_reciters").assertHeightIsEqualTo(96.dp)
            composeRule.onNodeWithTag("explore_tile_all_surahs").assertHeightIsEqualTo(96.dp)
        }
}
