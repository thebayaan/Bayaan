// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextReplacement
import java.util.concurrent.CopyOnWriteArrayList
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Picking a reciter for a surah in Browse Reciters. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class RecitersBrowseUiRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createComposeRule()

    private val abdulbasitId = "2821b3d7-ef99-49b2-9f45-bac57f8c3235"

    private fun pickAbdulbasit(
        shell: ReciterUiTestShell,
        initialTeacher: String? = null,
    ): List<Pair<String, String>> {
        val reciter = shell.engine.getReciter(abdulbasitId)!!
        val picks = CopyOnWriteArrayList<Pair<String, String>>()
        composeRule.setContent {
            shell.Content {
                RecitersScreen(
                    repository = shell.session.repository,
                    onOpenReciter = {},
                    surahId = 1,
                    initialTeacher = initialTeacher,
                    onPickReciterForSurah = { picked, stream -> picks += picked.id to stream.id },
                    engine = shell.engine,
                )
            }
        }
        composeRule.onNodeWithTag("reciters_search_input").performTextReplacement(reciter.name)
        val card = hasText(reciter.name, substring = true) and !hasSetTextAction()
        composeRule.waitUntil(10_000L) { composeRule.onAllNodes(card).fetchSemanticsNodes().size == 1 }
        composeRule.onNode(card).performClick()
        composeRule.waitUntil(5_000L) {
            // The pick arrives on the main looper, outside composition.
            composeRule.waitForIdle()
            picks.isNotEmpty()
        }
        return picks
    }

    @Test
    fun theSavedRewayahIsPicked() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val hafs = shell.engine.getReciter(abdulbasitId)!!.rewayat
            .first { it.rawName.contains("Hafs") && it.rawStyle == "murattal" }
        saveRewayatIdForReciter(shell.engine, abdulbasitId, hafs.id)

        assertEquals(listOf(abdulbasitId to hafs.id), pickAbdulbasit(shell))
    }

    @Test
    fun aTeacherFilterWinsAndIsSaved() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val streams = shell.engine.getReciter(abdulbasitId)!!.rewayat
        val warsh = streams.first { it.rawName.contains("Warsh") }
        saveRewayatIdForReciter(shell.engine, abdulbasitId, streams.first { it.rawName.contains("Hafs") }.id)
        val teacher = shell.engine.resolveRewayatTeacherStudent(warsh.rawName)!!.teacher

        assertEquals(listOf(abdulbasitId to warsh.id), pickAbdulbasit(shell, initialTeacher = teacher))
        assertEquals(warsh.id, savedRewayatIdForReciter(shell.engine, abdulbasitId))
    }
}
