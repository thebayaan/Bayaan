// @ai-generated
package com.bayaan.nativeapp.hifz

import android.app.Application
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.StringResolver
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationStatus
import com.bayaan.nativeapp.ui.hifz.RecitationMicToolbarButton
import com.bayaan.nativeapp.ui.hifz.RecitationPracticeContent
import com.bayaan.nativeapp.ui.hifz.RecitationSummarySheet
import com.bayaan.nativeapp.ui.hifz.WhichAyahContent
import com.bayaan.nativeapp.ui.hifz.flagPlace
import com.bayaan.nativeapp.ui.hifz.statusLabel
import com.bayaan.nativeapp.ui.hifz.toOverlayState
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h1600dp")
class RecitationSheetsRobolectricTest {

    @get:Rule
    val composeRule = createMainThreadComposeRule()

    /** Shows each string as its key's last part and its values, so that no locale is needed. */
    private val strings = BayaanStrings(
        language = LanguageCode.EN,
        resolver = object : StringResolver {
            override fun translate(key: String) = key.substringAfter(':')
            override fun translateWith(key: String, params: Map<String, String>) =
                (listOf(translate(key)) + params.values).joinToString(" ")
            override fun translatePlural(key: String, count: Long, params: Map<String, String>) = translate(key)
            override fun formatNumber(value: Long) = value.toString()
        },
    )

    private fun show(content: @Composable () -> Unit) {
        composeRule.setContent {
            BayaanTheme(
                readingTheme = ReadingThemeCatalog.Empty.defaultLight,
                themeCatalog = ReadingThemeCatalog.Empty,
            ) {
                CompositionLocalProvider(LocalBayaanStrings provides strings) { Column { content() } }
            }
        }
        composeRule.waitForIdle()
    }

    private fun assertShown(text: String) = composeRule.onNodeWithText(text, substring = true).assertExists()
    private fun assertHidden(text: String) =
        assertTrue(composeRule.onAllNodesWithText(text, substring = true).fetchSemanticsNodes().isEmpty())

    private val identify = mutableStateOf(IdentifyUiState(isLoading = true))
    private val opened = mutableListOf<Pair<HifzVerseRef, Boolean>>()
    private var retries = 0

    private fun showWhichAyah(canPlay: Boolean = true) = show {
        val state by identify
        WhichAyahContent(
            state = state,
            canPlay = canPlay,
            onOpen = { opened += it to false },
            onPlay = { opened += it to true },
            onRetry = { retries += 1 },
            onOpenSettings = {},
            ayahText = { Text("text of ${it.surah}:${it.ayah}") },
        )
    }

    private fun becomes(state: IdentifyUiState) {
        identify.value = state
        composeRule.waitForIdle()
    }

    @Test
    fun whichAyahShowsEachStage() {
        showWhichAyah()
        assertShown("whichAyah.loading")
        becomes(IdentifyUiState(isLoading = true, downloadProgress = 0.42f))
        assertShown("whichAyah.downloading 42")
        becomes(IdentifyUiState(status = IdentifyStatus.LISTENING, isListening = true))
        assertShown("whichAyah.listeningHint")
        becomes(IdentifyUiState(status = IdentifyStatus.LISTENING, isPaused = true))
        assertShown("whichAyah.paused")
        becomes(IdentifyUiState(status = IdentifyStatus.NOT_FOUND))
        assertShown("whichAyah.notFoundHint")
        composeRule.onNodeWithText("actions.tryAgain").performClick()
        assertEquals(1, retries)
        becomes(IdentifyUiState(errorCode = RecitationErrorCode.PERMISSION))
        assertShown("whichAyah.errors.permission")
        assertShown("whichAyah.openSettings")
        becomes(IdentifyUiState(errorCode = RecitationErrorCode.INTERRUPTED))
        assertShown("whichAyah.errors.interrupted")
        assertHidden("whichAyah.openSettings")
        becomes(IdentifyUiState())
        assertShown("whichAyah.stopped")
    }

    @Test
    fun aFoundAyahShowsItsTextThreeTwinsAndTheWaysOn() {
        showWhichAyah()
        becomes(
            IdentifyUiState(
                status = IdentifyStatus.FOUND,
                isListening = true,
                matched = HifzVerseRef(55, 13),
                current = HifzVerseRef(55, 16),
                twins = listOf(13, 18, 21, 23, 25).map { HifzVerseRef(55, it) },
            ),
        )
        assertShown("text of 55:16")
        assertEquals(4, composeRule.onAllNodesWithTag("which_ayah_twin").fetchSemanticsNodes().size)
        assertShown("whichAyah.twinsMore 2")
        assertShown("whichAyah.following")
        composeRule.onNodeWithText("55:18").performClick()
        composeRule.onNodeWithText("whichAyah.openMushaf").performClick()
        composeRule.onNodeWithText("verseActions.playFromHere").performClick()
        assertEquals(
            listOf(
                HifzVerseRef(55, 18) to false,
                HifzVerseRef(55, 16) to false,
                HifzVerseRef(55, 16) to true,
            ),
            opened,
        )
    }

    @Test
    fun anotherRewayahCannotPlayTheHafsAyah() {
        showWhichAyah(canPlay = false)
        becomes(
            IdentifyUiState(
                status = IdentifyStatus.FOUND,
                matched = HifzVerseRef(2, 255),
                current = HifzVerseRef(2, 255),
            ),
        )
        assertHidden("verseActions.playFromHere")
        assertShown("whichAyah.listenAgain")
    }

    @Test
    fun theSummaryListsMarksAndFlagsWithTheirActions() {
        val shown = mutableListOf<HifzVerseRef>()
        val retried = mutableListOf<HifzVerseRef>()
        val read = mutableListOf<RecitationShownFlag>()
        val flag = RecitationShownFlag("skippedAyah:2:5:0", "skippedAyah", 2u, 5u, 0u, null)
        show {
            RecitationSummarySheet(
                recitedAyat = listOf(HifzVerseRef(2, 1), HifzVerseRef(2, 4)),
                marks = listOf(
                    mark(3, HifzWordMarkStatus.MISTAKE),
                    mark(4, HifzWordMarkStatus.CORRECTED),
                ),
                flags = listOf(flag),
                onShow = { shown += it },
                onRetry = { retried += it },
                onReadCorrectly = { read += it },
                onDismiss = {},
            )
        }
        assertShown("recitationSummary.rangeOneSurah")
        assertShown("recitationSummary.markKinds.wrong")
        assertShown("recitationSummary.markKinds.corrected")
        assertShown("recitationSummary.kinds.skippedAyah")
        assertHidden("recitationSummary.nothing")
        val flagPlace = flagPlace(strings, 2, 5)
        composeRule.onNodeWithContentDescription("recitationSummary.show, $flagPlace").performClick()
        composeRule.onNodeWithContentDescription("recitationSummary.retry, $flagPlace").performClick()
        composeRule.onNodeWithContentDescription("recitationSummary.readCorrectly, $flagPlace").performClick()
        assertEquals(listOf(HifzVerseRef(2, 5)), shown)
        assertEquals(listOf(HifzVerseRef(2, 5)), retried)
        assertEquals(listOf(flag), read)
    }

    private fun mark(ayah: Int, status: HifzWordMarkStatus) =
        HifzWordMark(2, ayah, 1, totalWords = 6, kind = HifzWordMarkKind.WRONG, status = status, sinceMs = 0L)

    @Test
    fun practiceShowsTheAyahOnRequestAndThenItsVerdict() {
        val practice = mutableStateOf(PracticeUiState(isListening = true))
        show {
            val state by practice
            RecitationPracticeContent(
                verse = HifzVerseRef(2, 5),
                state = state,
                onTryAgain = { retries += 1 },
                onDone = {},
                verseText = { Text("the ayah") },
            )
        }
        assertShown("whichAyah.listening")
        assertHidden("the ayah")
        composeRule.onNodeWithText("practice.showAyah").performClick()
        assertShown("the ayah")

        practice.value = PracticeUiState(
            summary = PracticeSummary(
                outcome = PracticeOutcome.FLAGGED,
                flags = listOf(
                    PracticeCorrectionFlag(
                        kind = PracticeCorrectionKind.POSSIBLE_OMISSION,
                        shownKind = "skippedWord",
                        surah = 2,
                        ayah = 5,
                        word = 1,
                        totalWords = 6,
                        source = PracticeCorrectionSource.WORD,
                        key = "skippedWord:2:5:1",
                    ),
                ),
            ),
        )
        composeRule.waitForIdle()
        assertShown("practice.verdict.flagged")
        assertShown("recitationSummary.kinds.skippedWord")
        composeRule.onNodeWithText("actions.tryAgain").performClick()
        assertEquals(1, retries)
    }

    @Test
    fun theMicButtonNamesItselfWhileBusyAndShowsTheDownload() {
        val state = mutableStateOf(
            MushafRecitationOverlayState(MushafRecitationStatus.DOWNLOADING, downloadProgress = 0.42f),
        )
        show {
            RecitationMicToolbarButton(
                rewayahId = "hafs",
                state = state.value,
                textColor = ReadingThemeCatalog.Empty.defaultLight.text,
                onClick = {},
                recitationAvailable = true,
            )
        }
        composeRule.onNodeWithContentDescription("recitation.followMine").assertExists()
        assertShown("42%")
        state.value = MushafRecitationOverlayState(MushafRecitationStatus.PAUSED)
        composeRule.waitForIdle()
        composeRule.onNodeWithContentDescription("recitation.stopFollowAlong").assertExists()
    }

    @Test
    fun theStatusLineSaysWhetherTheReaderIsFound() {
        fun label(state: HifzUiState) = state.toOverlayState().statusLabel(strings, state.isLocked)
        val listening = HifzUiState(phase = HifzRecitationPhase.LISTENING)
        assertEquals("recitation.gettingReady", label(HifzUiState(phase = HifzRecitationPhase.LOADING_ENGINE)))
        assertEquals("recitation.findingPlace", label(listening))
        val found = label(listening.copy(isLocked = true, currentWord = HifzCurrentWord(36, 4, 0, 3)))
        assertTrue(found, found!!.startsWith("recitation.barLabel") && found.endsWith("36:4"))
        assertEquals("recitation.paused", label(HifzUiState(phase = HifzRecitationPhase.PAUSED)))
        assertNull(label(HifzUiState()))
    }
}
