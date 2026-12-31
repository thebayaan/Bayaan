// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioUnitTarget
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiAudioNoticePreset
import com.bayaan.nativeapp.core.MushafPlaybackError
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.media.MushafPlayerPreferences
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Live host-JNI tests of playing from the Mushaf Reader: the recording, the range, repeats and the transport. */
@OptIn(ExperimentalCoroutinesApi::class)
class MushafViewModelPlaybackTest : MushafViewModelTestBase() {

    // @ai-start
    @Test
    fun playWithoutAChosenRecordingAsksForOneFirst() = withPlayback("no_recording", chooseRecording = false) { session, viewModel, bridge ->
        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()
        assertTrue("Nothing may play before a recording is chosen", bridge.commands.isEmpty())
        assertEquals(VerseKey(2, 255), viewModel.uiState.value.pendingPlaybackStart)
        assertNull(viewModel.uiState.value.toast)

        val choice = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.serverUrl.isNotBlank() && it.surahList.size == 114
        }
        viewModel.selectReciter(choice.id)
        viewModel.playSelectedRange(VerseKey(2, 255), VerseKey(2, 286), 1, 1)
        viewModel.clearPendingPlaybackStart()
        advanceUntilIdle()
        val start = bridge.singleStart()
        assertEquals(VerseKey(2, 255), start.start)
        assertEquals(choice.id, start.rewayatId)
        assertNull(viewModel.uiState.value.pendingPlaybackStart)
    }

    // @ai-start
    @Test
    fun optionsOpenedToPlayAVerseOfferToEndWithItsPage() =
        withPlayback("pending_page_end", chooseRecording = false) { _, viewModel, _ ->
            assertEquals(VerseKey(2, 16), viewModel.offeredRangeEnd(VerseKey(2, 10)))
        }
    // @ai-end

    @Test
    fun theVerseChosenInARewayahIsKeptWhileAReciterIsPicked() = withPlayback("no_recording_unit", chooseRecording = false) { _, viewModel, _ ->
        viewModel.setRewayah(RewayahId.WARSH)
        advanceUntilIdle()
        viewModel.playMushafFromVerse(VerseKey(1, 7), "1:7")
        advanceUntilIdle()
        assertEquals(VerseKey(1, 7), viewModel.uiState.value.pendingPlaybackStart)
        assertEquals("1:7", viewModel.uiState.value.pendingPlaybackUnitKey)
        viewModel.clearPendingPlaybackStart()
        assertNull(viewModel.uiState.value.pendingPlaybackUnitKey)
    }

    private fun withPlayback(
        name: String,
        bridge: RecordingPlayerBridge = RecordingPlayerBridge(),
        initialPage: Int = 1,
        chooseRecording: Boolean = true,
        block: suspend kotlinx.coroutines.test.TestScope.(
            com.bayaan.nativeapp.core.StagedRustSession,
            MushafViewModel,
            RecordingPlayerBridge,
        ) -> Unit,
    ) = runTest(testDispatcher, timeout = 120.seconds) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            ioDispatcher = testDispatcher,
            scope = backgroundScope,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            if (chooseRecording) chooseMushafRecording(session)
            val (store, viewModel) = createManagedViewModel(initialPage, null, session, bridge)
            try {
                advanceUntilIdle()
                block(session, viewModel, bridge)
            } finally {
                store.clear()
            }
        }
    }

    @Test
    fun playingFromAVerseStartsRustsMushafPlayerAtThatVerse() = withPlayback("play_verse") { _, viewModel, bridge ->
        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()

        val request = bridge.singleStart()
        assertEquals(VerseKey(2, 255), request.start)
        assertNull("Previous may go back past the start verse", request.rangeStart)
        assertEquals(VerseKey(2, 286), request.rangeEnd)
        assertEquals(1, request.verseRepeat)
        assertEquals(1, request.rangeRepeat)
        assertEquals(viewModel.uiState.value.mushafRewayatId, request.rewayatId)
        assertFalse(request.reciterId.isNullOrBlank())
        assertEquals(1, bridge.commands.size)
    }

    @Test
    fun oneVerseLoopsAsAVerseAndSeveralLoopAsARange() = withPlayback("repeat_counts") { _, viewModel, bridge ->
        viewModel.configureAbRepeat(VerseKey(2, 255))
        advanceUntilIdle()
        val single = bridge.singleStart()
        assertEquals(VerseKey(2, 255) to VerseKey(2, 255), single.range())
        assertEquals(0, single.verseRepeat)
        assertEquals(0, single.rangeRepeat)

        bridge.commands.clear()
        viewModel.configureAbRepeat(VerseKey(2, 255), VerseKey(2, 257))
        advanceUntilIdle()
        val range = bridge.singleStart()
        assertEquals(1, range.verseRepeat)
        assertEquals(0, range.rangeRepeat)
    }

    @Test
    fun aVerseInsideAHafsVersePlaysAndRepeatsAlone() = withPlayback("verse_units") { _, viewModel, bridge ->
        fun unit(ayah: Int) = FfiAudioUnitTarget(
            rewayah = com.bayaan.core.models.RewayahId.WARSH,
            surah = 1u,
            ayah = ayah.toUShort(),
            hafsFirstAyah = 7u,
            hafsLastAyah = 7u,
        )
        // Hafs 1:7 is Warsh 1:6 and 1:7.
        viewModel.setRewayah(RewayahId.WARSH)
        advanceUntilIdle()
        assertEquals(RewayahId.WARSH, viewModel.uiState.value.rewayah)
        viewModel.playMushafFromVerse(VerseKey(1, 7), "1:7")
        advanceUntilIdle()
        val play = bridge.singleStart()
        assertEquals(VerseKey(1, 7), play.start)
        assertEquals(unit(7), play.startUnit)
        assertNull(play.rangeStartUnit)

        bridge.commands.clear()
        viewModel.configureAbRepeat(VerseKey(1, 7), unitKeys = listOf("1:6"))
        advanceUntilIdle()
        val repeat = bridge.singleStart()
        assertEquals(listOf(unit(6), unit(6), unit(6)), listOf(repeat.startUnit, repeat.rangeStartUnit, repeat.rangeEndUnit))
        assertEquals(0, repeat.verseRepeat)

        // Two verses in one Hafs verse are a range, not one verse to loop.
        bridge.commands.clear()
        viewModel.configureAbRepeat(VerseKey(1, 7), unitKeys = listOf("1:6", "1:7"))
        advanceUntilIdle()
        val both = bridge.singleStart()
        assertEquals(unit(6) to unit(7), both.rangeStartUnit to both.rangeEndUnit)
        assertEquals(1, both.verseRepeat)
        assertEquals(0, both.rangeRepeat)
    }

    // @ai-start
    @Test
    fun aRangeOfAnotherRewayahIsStillKnownWhenTheReaderOpensAgain() = withPlayback("kept_units") { session, viewModel, bridge ->
        viewModel.setRewayah(RewayahId.WARSH)
        advanceUntilIdle()
        // Warsh 1:7 is the second part of Hafs 1:7.
        viewModel.configureAbRepeat(VerseKey(1, 7), unitKeys = listOf("1:7"))
        advanceUntilIdle()
        bridge.playMushaf(VerseKey(1, 7), range = VerseKey(1, 7) to VerseKey(1, 7))
        advanceUntilIdle()
        val chosen = RewayahId.WARSH to ("1:7" to "1:7")
        assertEquals(chosen, viewModel.repeatedUnitKeys)

        val (store, again) = createManagedViewModel(1, null, session, bridge)
        try {
            advanceUntilIdle()
            assertEquals(chosen, again.repeatedUnitKeys)
            bridge.playMushaf(VerseKey(1, 5), range = VerseKey(1, 5) to VerseKey(1, 6))
            advanceUntilIdle()
            assertNull("another range plays", again.repeatedUnitKeys)
        } finally {
            store.clear()
        }
    }
    // @ai-end

    @Test
    fun transportButtonsDriveTheMushafSession() = withPlayback("transport") { _, viewModel, bridge ->
        bridge.playMushaf(VerseKey(2, 5))
        advanceUntilIdle()
        viewModel.skipNextAyah()
        viewModel.skipPreviousAyah()
        viewModel.togglePlayPause()
        assertEquals(
            listOf(AudioCommand.MushafNextVerse, AudioCommand.MushafPreviousVerse, AudioCommand.MushafPause),
            bridge.commands.toList(),
        )

        bridge.commands.clear()
        val chosen = requireNotNull(viewModel.uiState.value.mushafRewayatId)
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.PAUSED, rewayatId = chosen)
        advanceUntilIdle()
        assertFalse(viewModel.uiState.value.isAudioPlaying)
        viewModel.togglePlayPause()
        assertEquals(listOf<AudioCommand>(AudioCommand.MushafResume), bridge.commands.toList())

        bridge.commands.clear()
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.LOADING)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.isAudioLoading)
        viewModel.togglePlayPause()
        assertTrue("A second tap must not cancel the pending start", bridge.commands.isEmpty())

        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.BUFFERING)
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.isAudioPlaying)
        assertFalse(viewModel.uiState.value.isAudioLoading)
    }

    @Test
    fun stepAfterAWordClipTakesThePlayerBackAndStaysPaused() = withPlayback("step_idle") { _, viewModel, bridge ->
        bridge.playMushaf(
            VerseKey(2, 5),
            status = PlaybackStatus.IDLE,
            channel = FfiAudioChannel.IDLE,
            paused = true,
        )
        advanceUntilIdle()
        assertTrue(viewModel.uiState.value.canStepVerses)
        viewModel.skipNextAyah()
        assertEquals(
            listOf(AudioCommand.MushafResume, AudioCommand.MushafPause, AudioCommand.MushafNextVerse),
            bridge.commands.toList(),
        )

        bridge.commands.clear()
        bridge.playMushaf(
            VerseKey(2, 5),
            status = PlaybackStatus.PLAYING,
            channel = FfiAudioChannel.MAIN,
            paused = true,
        )
        advanceUntilIdle()
        assertFalse(viewModel.uiState.value.canStepVerses)
        viewModel.skipPreviousAyah()
        assertTrue("A step must not silence the main player", bridge.commands.isEmpty())
    }

    @Test
    fun playAfterAnInterruptedLoadStartsTheVerseAgain() = withPlayback("interrupted") { _, viewModel, bridge ->
        bridge.playMushaf(
            VerseKey(2, 255),
            status = PlaybackStatus.IDLE,
            channel = FfiAudioChannel.IDLE,
            hasTimings = false,
            paused = true,
        )
        advanceUntilIdle()
        viewModel.togglePlayPause()
        advanceUntilIdle()
        assertEquals(VerseKey(2, 255), bridge.singleStart().start)
        assertFalse(AudioCommand.MushafResume in bridge.commands)
    }

    @Test
    fun aNewStartPausesTheRunningSessionFirst() = withPlayback("pause_first") { _, viewModel, bridge ->
        bridge.playMushaf(VerseKey(112, 2))
        advanceUntilIdle()
        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()
        assertEquals(AudioCommand.MushafPause, bridge.commands.first())
        assertEquals(VerseKey(2, 255), bridge.singleStart().start)
        assertEquals(2, bridge.commands.size)
    }

    private fun failureNotice(atMs: Long) = AudioNotice(
        kind = FfiAudioNoticeKind.PLAYBACK_FAILURE,
        preset = FfiAudioNoticePreset.ERROR,
        title = "Couldn't play this recitation",
        dedupeKey = "playback-failure",
        emittedAtMs = atMs,
    )

    @Test
    fun playbackFailuresAreShownInTheReader() = withPlayback("failures") { session, viewModel, bridge ->
        fun message(error: MushafPlaybackError) = session.repository
            .localizedString("reader", error.messageKey.substringAfter(':'), error.name)

        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()
        bridge.playMushaf(VerseKey(2, 255), status = PlaybackStatus.LOADING)
        advanceUntilIdle()
        assertNull(viewModel.uiState.value.toast)

        // A load failure may clear on another try: a notice naming it, and no bar in place of Play.
        for (error in listOf(MushafPlaybackError.TIMESTAMPS_LOAD_FAILED, MushafPlaybackError.AUDIO_LOAD_FAILED)) {
            viewModel.dismissToast()
            bridge.uiState.value = PlayerUiState(playbackFailureNotice = failureNotice(1L), mushafPlaybackError = error)
            advanceUntilIdle()
            val toast = viewModel.uiState.value.toast
            assertEquals("reader:playback.unavailable", toast?.i18nKey)
            assertEquals(message(error), toast?.subtitle)
            assertNull(viewModel.uiState.value.playbackError)
            bridge.uiState.value = PlayerUiState()
            advanceUntilIdle()
        }

        // Only another reciter helps with these, even with the player's failure notice alongside.
        for (error in listOf(MushafPlaybackError.TIMESTAMPS_UNAVAILABLE, MushafPlaybackError.VERSE_TIMING_UNAVAILABLE)) {
            viewModel.dismissToast()
            bridge.uiState.value = PlayerUiState(playbackFailureNotice = failureNotice(2L), errorMessage = "refused")
            advanceUntilIdle()
            bridge.uiState.value = bridge.uiState.value.copy(mushafPlaybackError = error)
            advanceUntilIdle()
            assertEquals(error.messageKey, viewModel.uiState.value.playbackError?.i18nKey)
            assertNull("The player bar says it, with another reciter to try", viewModel.uiState.value.toast)

            bridge.commands.clear()
            viewModel.onAudioOptionsOpened()
            assertNull(viewModel.uiState.value.playbackError)
            assertEquals(listOf<AudioCommand>(AudioCommand.DismissPlaybackFailure), bridge.commands)
            bridge.uiState.value = PlayerUiState()
            advanceUntilIdle()
        }

        // Another source's failure.
        viewModel.dismissToast()
        bridge.uiState.value = PlayerUiState(playbackFailureNotice = failureNotice(3L))
        advanceUntilIdle()
        assertEquals("player:playback.failedTitle", viewModel.uiState.value.toast?.i18nKey)
    }

    @Test
    fun aRefusalFromBeforeTheReaderOpenedStaysOnTheBar() = withPlayback(
        name = "old_refusal",
        bridge = RecordingPlayerBridge().apply {
            uiState.value = PlayerUiState(mushafPlaybackError = MushafPlaybackError.TIMESTAMPS_UNAVAILABLE)
        },
    ) { _, viewModel, _ ->
        assertEquals("reader:playback.timestampsUnavailable", viewModel.uiState.value.playbackError?.i18nKey)
    }

    @Test
    fun choicesMadeInTheReaderAreTheOnesTheMushafPlayerStartsWith() =
        withPlayback("shared_choices") { session, viewModel, bridge ->
            val other = session.repository.getReciters().flatMap { it.rewayat }.first {
                it.id != viewModel.uiState.value.mushafRewayatId && it.serverUrl.isNotBlank() && 2 in it.surahList
            }
            viewModel.selectReciter(other.id)
            viewModel.setPlaybackRate(1.5f)
            advanceUntilIdle()
            assertTrue(bridge.commands.isEmpty())

            val chosen = MushafPlayerPreferences.load(session.repository)
            assertEquals(other.id, chosen.rewayatId)
            assertEquals(1.5f, chosen.rate)

            viewModel.playSelectedRange(VerseKey(2, 1), VerseKey(2, 5), 3, 2)
            advanceUntilIdle()
            val counted = MushafPlayerPreferences.load(session.repository)
            assertEquals(3, counted.verseRepeatCount)
            assertEquals(2, counted.rangeRepeatCount)
        }

    @Test
    fun aSkippedStartVerseIsAnnounced() = withPlayback("untracked") { _, viewModel, bridge ->
        bridge.playMushaf(VerseKey(2, 0), hafsKeys = emptyList(), ignoredStart = "2:255")
        bridge.uiState.value = bridge.uiState.value.copy(
            activeNotice = AudioNotice(
                kind = FfiAudioNoticeKind.MUSHAF_UNTRACKED_SURAH,
                preset = FfiAudioNoticePreset.NONE,
                title = "Verse tracking unavailable",
                dedupeKey = "untracked",
            ),
        )
        advanceUntilIdle()
        val toast = viewModel.uiState.value.toast
        assertEquals("reader:playback.fromBeginning", toast?.i18nKey)
        assertEquals("Al-Baqarah", toast?.params?.get("surah"))
    }

    @Test
    fun failuresFromBeforeTheReaderOpenedAreNotRepeated() = withPlayback(
        name = "old_failure",
        bridge = RecordingPlayerBridge().apply {
            uiState.value = PlayerUiState(playbackFailureNotice = failureNotice(1L), errorMessage = "old")
        },
    ) { _, viewModel, _ ->
        assertNull(viewModel.uiState.value.toast)
    }

    @Test
    fun audioOfTheMainPlayerIsNotMushafPlayback() = withPlayback("main_owner", initialPage = 42) { _, viewModel, bridge ->
        bridge.uiState.value = PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            activeChannel = FfiAudioChannel.MAIN,
            status = PlaybackStatus.PLAYING,
            currentTrack = AudioTrack(
                id = "main:036",
                source = AudioSourceKind.MAIN,
                title = "Ya-Sin",
                subtitle = "",
                artist = "",
                url = "https://example.com/036.mp3",
                surah = 36,
                ayah = 1,
            ),
            activeVerseKey = VerseKey(36, 1),
        )
        advanceUntilIdle()
        val state = viewModel.uiState.value
        assertFalse(state.isAudioActive)
        assertNull(state.activePlayingVerse)
        assertEquals(42, state.currentPage)

        viewModel.togglePlayPause()
        advanceUntilIdle()
        val request = bridge.singleStart()
        assertEquals("Play means the page on screen", VerseKey(2, 253), request.start)
        assertNull(request.rangeStart)
        assertNull(request.rangeEnd)
        assertEquals(1, bridge.commands.size)
    }

    @Test
    fun highlightUsesHafsKeysOfTheRecitersVerse() = withPlayback("hafs_keys") { _, viewModel, bridge ->
        // Warsh entry 1:1 recites Hafs 1:2.
        bridge.playMushaf(VerseKey(1, 1), hafsKeys = listOf("1:2"))
        advanceUntilIdle()
        assertEquals(VerseKey(1, 2), viewModel.uiState.value.activePlayingVerse)
        assertEquals(1, viewModel.uiState.value.playingSurah)

        // Warsh entry 2:1 recites Hafs 2:1 and 2:2.
        bridge.playMushaf(VerseKey(2, 1), hafsKeys = listOf("2:1", "2:2"))
        advanceUntilIdle()
        assertEquals(setOf(VerseKey(2, 1), VerseKey(2, 2)), viewModel.uiState.value.activePlayingVerses)
    }

    @Test
    fun idleSpeedIsKeptSavedAndUsedByTheNextPlayback() = withPlayback("idle_rate") { session, viewModel, bridge ->
        viewModel.setPlaybackRate(1.5f)
        advanceUntilIdle()
        assertEquals(1.5f, viewModel.uiState.value.playbackRate, 0.001f)
        assertTrue(bridge.commands.isEmpty())

        viewModel.playMushafFromVerse(VerseKey(1, 1))
        advanceUntilIdle()
        assertEquals(1.5f, bridge.singleStart().rate!!, 0.001f)

        val (otherStore, reopened) = createManagedViewModel(1, null, session, RecordingPlayerBridge())
        try {
            advanceUntilIdle()
            assertEquals(1.5f, reopened.uiState.value.playbackRate, 0.001f)
        } finally {
            otherStore.clear()
        }
    }

    @Test
    fun choosingAMushafRecordingKeepsTheDefaultReciter() = withPlayback("mushaf_reciter") { session, viewModel, bridge ->
        val before = session.repository.observePreferences().value
        val choice = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.id != viewModel.uiState.value.mushafRewayatId &&
                it.reciterId != before.reciterId &&
                it.serverUrl.isNotBlank() &&
                2 in it.surahList
        }
        bridge.playMushaf(VerseKey(2, 5))
        advanceUntilIdle()
        viewModel.selectReciter(choice.id)
        advanceUntilIdle()

        val request = bridge.singleStart()
        assertEquals(choice.id, request.rewayatId)
        assertEquals(choice.reciterId, request.reciterId)
        assertEquals(VerseKey(2, 5), request.start)
        assertEquals(choice.id, viewModel.uiState.value.mushafRewayatId)
        val after = session.repository.observePreferences().value
        assertEquals(before.reciterId, after.reciterId)
        assertEquals(before.defaultRewayatId, after.defaultRewayatId)
    }

    @Test
    fun recordingChosenWhilePausedStartsOnTheNextPlay() = withPlayback("paused_reciter") { session, viewModel, bridge ->
        val choice = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.id != viewModel.uiState.value.mushafRewayatId && it.serverUrl.isNotBlank() && 2 in it.surahList
        }
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.PAUSED)
        advanceUntilIdle()
        viewModel.selectReciter(choice.id)
        advanceUntilIdle()
        assertTrue("Choosing a reciter must not start paused audio", bridge.commands.isEmpty())

        viewModel.togglePlayPause()
        advanceUntilIdle()
        assertEquals(choice.id, bridge.singleStart().rewayatId)
    }

    @Test
    fun aRecordingChosenWhilePausedStartsAlsoAfterTheReaderWasReopened() = withPlayback("paused_reopened") { session, viewModel, bridge ->
        val before = requireNotNull(viewModel.uiState.value.mushafRewayatId)
        val choice = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.id != before && it.serverUrl.isNotBlank() && 2 in it.surahList
        }
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.PAUSED, rewayatId = before)
        advanceUntilIdle()
        viewModel.selectReciter(choice.id)
        advanceUntilIdle()

        val (otherStore, reopened) = createManagedViewModel(1, null, session, bridge)
        try {
            advanceUntilIdle()
            assertEquals(choice.id, reopened.uiState.value.mushafRewayatId)
            reopened.togglePlayPause()
            advanceUntilIdle()
            assertEquals(choice.id, bridge.singleStart().rewayatId)
            assertEquals(VerseKey(2, 5), bridge.singleStart().start)

            // Back to the recording the player holds: nothing to start again.
            bridge.commands.clear()
            reopened.selectReciter(before)
            advanceUntilIdle()
            reopened.togglePlayPause()
            assertEquals(listOf<AudioCommand>(AudioCommand.MushafResume), bridge.commands.toList())
        } finally {
            otherStore.clear()
        }
    }

    @Test
    fun aRecordingThatLacksThePausedSurahLeavesThePausedOneToGoOn() = withPlayback("paused_uncovered") { session, viewModel, bridge ->
        val before = requireNotNull(viewModel.uiState.value.mushafRewayatId)
        val partial = session.repository.getReciters().flatMap { it.rewayat }.first {
            it.id != before && it.serverUrl.isNotBlank() && it.surahList.isNotEmpty() && 2 !in it.surahList
        }
        bridge.playMushaf(VerseKey(2, 5), status = PlaybackStatus.PAUSED, rewayatId = before)
        advanceUntilIdle()
        viewModel.selectReciter(partial.id)
        advanceUntilIdle()
        viewModel.togglePlayPause()
        advanceUntilIdle()
        assertEquals(listOf<AudioCommand>(AudioCommand.MushafResume), bridge.commands.toList())
    }

    @Test
    fun aSpeedChangedOutsideTheReaderIsTheNextStarts() = withPlayback("one_speed") { session, viewModel, bridge ->
        viewModel.setPlaybackRate(1.5f)
        advanceUntilIdle()
        assertEquals(1.5f, readSavedMushafPlayback(session.repository).rate, 0f)
        // The full player sets and saves it at 1x while the Mushaf plays.
        bridge.playMushaf(VerseKey(2, 5))
        MushafPlayerPreferences.update(session.repository) { it.copy(rate = 1f) }
        advanceUntilIdle()
        assertEquals(1f, readSavedMushafPlayback(session.repository).rate, 0f)
        bridge.commands.clear()
        viewModel.playMushafFromVerse(VerseKey(2, 255))
        advanceUntilIdle()
        assertEquals(1f, bridge.singleStart().rate)
    }

    @Test
    fun rangeChosenInTheOptionsIsPlayedAndItsCountsAreSaved() = withPlayback("saved_counts") { session, viewModel, bridge ->
        viewModel.playSelectedRange(VerseKey(2, 1), VerseKey(2, 5), 3, 1)
        advanceUntilIdle()
        val request = bridge.singleStart()
        assertEquals(VerseKey(2, 1) to VerseKey(2, 5), request.range())
        assertEquals(3, request.verseRepeat)
        assertEquals(1, request.rangeRepeat)
        assertEquals(3, readSavedMushafPlayback(session.repository).verseRepeatCount)

        viewModel.configureAbRepeat(VerseKey(2, 255))
        advanceUntilIdle()
        assertEquals(3, viewModel.uiState.value.savedVerseRepeatCount)
    }

    @Test
    fun migratedMushafPlayerChoicesAreRead() = withPlayback("migrated", chooseRecording = false) { session, _, _ ->
        session.repository.setPreference(
            "mushaf-player-store",
            """{"state":{"rewayatId":"rw-1","rate":1.25,"savedVerseRepeatCount":2,"savedRangeRepeatCount":0},"version":1}""",
        )
        advanceUntilIdle()
        assertEquals(
            SavedMushafPlayback(rewayatId = "rw-1", rate = 1.25f, verseRepeatCount = 2, rangeRepeatCount = 0),
            readSavedMushafPlayback(session.repository),
        )
    }

    private fun recording(id: String, reciterId: String, rewayah: RewayahId, surahs: List<Int>, hasTimings: Boolean = true) = ReciterRewayah(
        id = id,
        reciterId = reciterId,
        name = rewayah.shortLabel,
        rewayahId = rewayah,
        style = RecitationStyle.MURATTAL,
        serverUrl = "https://example.com/$id",
        surahTotal = surahs.size,
        surahList = surahs,
        hasTimestamps = hasTimings,
    )

    @Test
    fun onlyTheChosenRecordingPlaysInTheMushaf() {
        val reciters = listOf(
            Reciter(
                id = "a",
                name = "A",
                nameArabic = null,
                imageUrl = null,
                rewayat = listOf(
                    recording("a-hafs", "a", RewayahId.HAFS, listOf(1, 2)),
                    recording("a-warsh", "a", RewayahId.WARSH, listOf(1), hasTimings = false),
                ),
            ),
            Reciter("b", "B", null, null, listOf(recording("b-hafs", "b", RewayahId.HAFS, listOf(1)))),
        )
        assertEquals("a-warsh", chosenMushafRecording(reciters, "a-warsh")?.id)
        assertNull("No recording stands in for a missing choice", chosenMushafRecording(reciters, null))
        assertNull(chosenMushafRecording(reciters, "no-longer-in-the-catalogue"))
        assertFalse(chosenMushafRecording(reciters, "a-warsh")!!.covers(2))
        assertTrue(chosenMushafRecording(reciters, "a-hafs")!!.covers(2))
        assertEquals(
            "A recording without verse timings cannot play verse by verse",
            listOf("a-hafs", "b-hafs"),
            mushafReciterOptions(reciters).map { it.rewayatId },
        )
    }

    @Test
    fun pickingOneEndOfTheRangeMovesTheOtherWhenTheyWouldCross() {
        assertEquals(VerseKey(2, 9) to VerseKey(2, 9), rangeWithStart(VerseKey(2, 9), VerseKey(2, 5)))
        assertEquals(VerseKey(2, 1) to VerseKey(2, 5), rangeWithStart(VerseKey(2, 1), VerseKey(2, 5)))
        assertEquals(VerseKey(1, 7) to VerseKey(1, 7), rangeWithEnd(VerseKey(2, 1), VerseKey(1, 7)))
        assertEquals(VerseKey(2, 1) to VerseKey(3, 2), rangeWithEnd(VerseKey(2, 1), VerseKey(3, 2)))
    }
    // @ai-end
}
