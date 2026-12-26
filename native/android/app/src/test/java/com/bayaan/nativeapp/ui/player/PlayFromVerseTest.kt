// @ai-generated
package com.bayaan.nativeapp.ui.player

import android.app.Application
import android.content.Context
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToKey
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.ffi.FfiMappedAyahTiming
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiSurahTimingMapping
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.TimingLoadStatus
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.toFfiAllahNameHighlightColor
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.readTransliterationScale
import com.bayaan.nativeapp.ui.settings.translationLevelToScale
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowToast

/** The verse sheet and the display options of the full player, over the staged databases. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xhdpi")
class PlayFromVerseTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val heard = mutableListOf<String>()
    private val actions = PlayerActions(
        onSeekTo = { heard += "seek $it" },
        onSeekToAyah = { heard += "ayah $it" },
        onPlayFromAyah = { heard += "play from $it" },
        onDispatch = { if (it == AudioCommand.Play) heard += "play" },
    )

    private fun withSession(block: (StagedRustSession) -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            block(session)
        }
    }

    private fun show(
        session: StagedRustSession,
        repository: BayaanRepository,
        content: @Composable () -> Unit,
    ) {
        val i18n = BayaanLocalizationController(
            rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
            initialLanguage = LanguageCode.EN,
        )
        val catalog = session.repository.getReadingThemeCatalog()
        composeRule.setContent {
            CompositionLocalProvider(
                LocalBayaanRepository provides repository,
                LocalPlayerEngine provides session.nativeEngine.engine,
            ) {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog, content = content)
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun state(surah: Int, rewayah: String, status: PlaybackStatus, hasTimings: Boolean = true): PlayerUiState {
        val track = AudioTrack(
            id = "r:$rewayah:$surah",
            source = AudioSourceKind.MAIN,
            title = "Track $surah",
            subtitle = "",
            artist = "Reciter",
            url = "https://example.com/$surah.mp3",
            durationMs = 600_000L,
            surah = surah,
            reciterId = "r",
            rewayahId = rewayah,
        )
        return PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            status = status,
            currentTrack = track,
            queue = listOf(track),
            queueIndex = 0,
            durationMs = 600_000L,
            isFollowAlongAvailable = hasTimings,
            timingNumberingMode = if (rewayah == "hafs") FfiTimingNumberingMode.HAFS else FfiTimingNumberingMode.RIWAYAH,
        )
    }

    /** Al-Fatiha timed verse by verse in Warsh; each verse starts at its number in seconds. */
    private fun withWarshTimings(session: StagedRustSession): BayaanRepository =
        object : BayaanRepository by session.repository {
            override suspend fun timingResolveLocalSurahNumbering(
                rewayatId: String,
                surah: Int,
                reciterRewayahName: String?,
                mushafRewayah: RewayahId,
            ) = FfiSurahTimingMapping(
                surah = 1u,
                mode = FfiTimingNumberingMode.RIWAYAH,
                reciterRewayahSlug = "warsh",
                reason = "",
                needsSetClass = false,
                hasBasmalaIntro = false,
                entries = (1..7).map { verse ->
                    val hafs = "1:${(verse + 1).coerceAtMost(7)}"
                    FfiMappedAyahTiming(
                        surah = 1u,
                        entryAyah = verse.toUShort(),
                        timestampFromMs = verse.toULong() * 1_000uL,
                        timestampToMs = verse.toULong() * 1_000uL + 1_000uL,
                        durationMs = 1_000uL,
                        reciterVerseKey = "1:$verse",
                        primaryHafsAyah = hafs.substringAfter(':').toUShort(),
                        primaryHafsKey = hafs,
                        hafsKeys = listOf(hafs),
                        // As in Rust: named in the rewayah that is asked for.
                        unitKeys = listOf(if (mushafRewayah == RewayahId.WARSH) "1:$verse" else hafs),
                        displayLabel = null,
                    )
                },
            )
        }

    private fun openVerse(key: String) {
        composeRule.onNodeWithTag("player_quran_list").performScrollToNode(hasTestTag("player_verse_$key"))
        composeRule.onNodeWithTag("player_verse_$key").performSemanticsAction(SemanticsActions.OnLongClick)
        composeRule.waitForIdle()
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.waitForIdle()
    }

    private fun choose(label: String) {
        composeRule.onNodeWithText(label).performScrollTo().performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun aWarshVerseStartsAtItselfNotAtTheHafsVerseAroundIt() = withSession { session ->
        val repository = withWarshTimings(session)
        show(session, repository) {
            FullPlayerSheet(state(1, "warsh", PlaybackStatus.PLAYING), actions, onDismiss = {})
        }
        openVerse("1:7")
        choose("Play from Here")
        assertEquals(listOf("seek 7000"), heard)
    }

    @Test
    fun aPausedPlayerPlaysFromTheChosenVerse() = withSession { session ->
        show(session, session.repository) {
            FullPlayerSheet(state(112, "hafs", PlaybackStatus.PAUSED), actions, onDismiss = {})
        }
        openVerse("112:2")
        choose("Play from Here")
        // One command: the controller starts the player only if it finds the verse.
        assertEquals(listOf("play from 2"), heard)
    }

    @Test
    fun withoutTimingsTheVerseSheetExplainsItself() = withSession { session ->
        show(session, session.repository) {
            FullPlayerSheet(state(112, "hafs", PlaybackStatus.PLAYING, hasTimings = false), actions, onDismiss = {})
        }
        openVerse("112:2")
        choose("Play from Here")
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.onNodeWithText("Verse-by-verse playback is not supported", substring = true).assertIsDisplayed()
        assertEquals(emptyList<String>(), heard)
    }

    @Test
    fun playFromHereSaysWhyItCannotStartAndLoadsFailedTimingsAgain() = withSession { session ->
        // The recitation of [state], with verse timings.
        session.nativeEngine.engine.replaceRecitersFromApiPages(
            listOf(
                """[{"id":"r","name":"Reciter","rewayat":[{"id":"hafs","name":"Hafs A'n Assem","style":"murattal",""" +
                    """"server":"https://example.com","surah_total":114,"has_timestamps":true}]}]""",
            ),
        )
        var current by mutableStateOf(state(112, "hafs", PlaybackStatus.PLAYING, hasTimings = false))
        show(session, session.repository) { FullPlayerSheet(current, actions, onDismiss = {}) }
        for ((status, reason) in listOf(
            TimingLoadStatus.LOADING to "Preparing verse timing: Try again in a moment.",
            TimingLoadStatus.NOT_COVERED to "Can't start at this verse: This reciter has no verse timing for this surah.",
            TimingLoadStatus.FAILED to "Can't start at this verse: Couldn't load the verse timings. " +
                "Check your internet connection and try again.",
        )) {
            // Follow-along is off: only this one tells.
            current = current.copy(verseTimingStatus = status)
            openVerse("112:2")
            choose("Play from Here")
            assertEquals(reason, ShadowToast.getTextOfLatestToast())
        }
        assertEquals("Only failed timings are asked for again", listOf("ayah 2"), heard)
    }

    @Test
    fun aSurahWithUnknownNumberingSaysItsVersesCannotBeTracked() = withSession { session ->
        var current by mutableStateOf(state(112, "hafs", PlaybackStatus.PLAYING, hasTimings = false))
        show(session, session.repository) { FullPlayerSheet(current, actions, onDismiss = {}) }
        // Timings that are still loading are not a failure.
        composeRule.onNodeWithText("Verse tracking unavailable").assertDoesNotExist()
        current = current.copy(
            timingLoadStatus = TimingLoadStatus.READY,
            timingNumberingMode = FfiTimingNumberingMode.DISABLED,
        )
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Verse tracking unavailable").assertExists()
    }

    @Test
    fun theVerseSheetStaysButDoesNotPlayAVerseOfTheSurahBefore() = withSession { session ->
        var current by mutableStateOf(state(112, "hafs", PlaybackStatus.PLAYING))
        show(session, session.repository) { FullPlayerSheet(current, actions, onDismiss = {}) }
        openVerse("112:2")
        composeRule.onNodeWithText("Play from Here").assertExists()
        current = state(113, "hafs", PlaybackStatus.PLAYING)
        composeRule.waitForIdle()
        // A note may be half written in it.
        choose("Play from Here")
        assertEquals(emptyList<String>(), heard)
        assertEquals("The player is now on another surah.", ShadowToast.getTextOfLatestToast())
    }

    @Test
    fun repeatSettingsKeepTheChosenVerseWhenTheNextSurahBegins() = withSession { session ->
        var current by mutableStateOf(state(112, "hafs", PlaybackStatus.PLAYING))
        show(session, session.repository) { FullPlayerSheet(current, actions, onDismiss = {}) }
        openVerse("112:3")
        choose("Repeat")
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.onNodeWithText("Al-Ikhlas 112:3").assertExists()

        current = state(113, "hafs", PlaybackStatus.PLAYING)
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Al-Ikhlas 112:3").assertExists()
    }

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xhdpi")
    fun aSurahOfTheReciterPaneHasItsOptions() = withSession { session ->
        val reciter = session.nativeEngine.engine.sortedPaneReciter()
        val recording = reciter.rewayat.first { it.surahList.isNotEmpty() }
        val sent = mutableListOf<AudioCommand>()
        show(session, session.repository) {
            TabletReciterPane(
                reciterId = reciter.id,
                playingRewayatId = recording.id,
                state = PlayerUiState(),
                actions = PlayerActions(onDispatch = { sent += it }),
                repository = session.repository,
                contentPadding = PaddingValues(),
            )
        }
        composeRule.waitUntil(10_000L) {
            composeRule.onAllNodesWithContentDescription("More", substring = true).fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onAllNodesWithContentDescription("More", substring = true)[0].performClick()
        composeRule.waitUntil(10_000L) {
            composeRule.onAllNodesWithText("Add to Queue").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithText("Add to Queue").performClick()
        composeRule.waitUntil(10_000L) {
            composeRule.waitForIdle()
            sent.isNotEmpty()
        }
        val track = (sent.single() as AudioCommand.AddToQueue).tracks.single()
        assertEquals(reciter.id to recording.id, track.reciterId to track.rewayahId)
    }

    private fun BayaanEngine.sortedPaneReciter() = searchReciters(null, null, null, false).first { it.rewayat.size == 1 }

    @Test
    fun theNameHighlightComesBackInItsLastColour() = withSession { session ->
        val emerald = requireNotNull("emerald".toFfiAllahNameHighlightColor())
        runBlocking {
            session.repository.updateAppSettings(
                appSettingsPatch(setAllahNameHighlight = true, allahNameHighlightColor = emerald),
            )
        }
        show(session, session.repository) {
            PlayerDisplayOptionsSheet(session.repository, isTablet = false, onDismiss = {})
        }
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.onNodeWithTag("mushaf_settings_list").performScrollToKey("highlights_section")
        composeRule.waitForIdle()
        val color = { session.repository.observeAppSettings().value.allahNameHighlightColor }
        composeRule.onNodeWithText("Highlight Allah / Rabb", substring = true).performScrollTo().performClick()
        composeRule.waitForIdle()
        assertNull(color())
        composeRule.onNodeWithText("Highlight Allah / Rabb", substring = true).performScrollTo().performClick()
        composeRule.waitForIdle()
        assertEquals(emerald, color())
    }

    @Test
    fun aTransliterationSizeChosenInThePlayerReachesTheSettingsPagesUnderIt() = withSession { session ->
        val engine = session.nativeEngine.engine
        engine.updateReadingAidsForLanguage(FfiLanguageCode.EN, FfiReadingAidsPatch(showTransliteration = true))
        val handedOver = mutableListOf<Float>()
        show(session, session.repository) {
            CompositionLocalProvider(
                LocalPlayerShell provides PlayerShell(onSetTransliterationFontScale = { handedOver += it }),
            ) {
                PlayerDisplayOptionsSheet(session.repository, isTablet = false, onDismiss = {})
            }
        }
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.onNodeWithTag("mushaf_settings_list").performScrollToKey("list_translations")
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("mushaf_transliteration_font_size")
            .performSemanticsAction(SemanticsActions.SetProgress) { it(8f) }
        composeRule.waitForIdle()

        assertEquals(listOf(translationLevelToScale(8)), handedOver)
        assertEquals(translationLevelToScale(8), readTransliterationScale(session.repository), 0.001f)
    }
}
