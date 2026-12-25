// @ai-generated
package com.bayaan.nativeapp.ui.browse

import android.app.Application
import androidx.compose.ui.test.onAllNodesWithText
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiFavoriteReciter
import com.bayaan.core.ffi.FfiReciterCollectionKind
import com.bayaan.core.ffi.NoHandle
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.ui.reciters.ReciterUiTestShell
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** An open "See More" collection page follows the catalogue. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BrowseAllCollectionRefreshTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun waitForText(text: String) = composeRule.waitUntil(10_000L) {
        composeRule.waitForIdle()
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
    }

    @Test
    fun aDownloadedCatalogueReloadsTheOpenCollection() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val (before, after) = shell.engine.listRecitersSortedByName(false)
            .distinctBy { reciterLocalizedName(it, false) }
            .take(2)
        var catalogue = listOf(before)
        val engine = object : BayaanEngine(NoHandle) {
            override fun getReciterCollections(
                kind: FfiReciterCollectionKind,
                limit: UInt?,
            ): List<FfiCatalogReciter> = catalogue

            override fun listFavoriteReciters(): List<FfiFavoriteReciter> = emptyList()
        }
        composeRule.setContent {
            shell.Content {
                BrowseAllScreen(
                    repository = shell.session.repository,
                    onBack = {},
                    onOpenReciter = {},
                    collectionKind = FfiReciterCollectionKind.FEATURED,
                    engine = engine,
                )
            }
        }
        waitForText(reciterLocalizedName(before, false))

        catalogue = listOf(after)
        shell.session.nativeEngine.dispatchEngineEvent(FfiEngineEvent.CatalogUpdated("api"))

        waitForText(reciterLocalizedName(after, false))
    }
}
