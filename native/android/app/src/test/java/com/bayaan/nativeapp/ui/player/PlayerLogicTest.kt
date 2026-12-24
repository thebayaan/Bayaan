package com.bayaan.nativeapp.ui.player

import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PlayerLogicTest {

    // ── 7 control buttons ───────────────────────────────────────────────────────────────────

    @Test
    fun sevenControlButtonsInProductionOrder() {
        assertEquals(
            listOf(
                PlayerControlButton.MUSHAF_LAYOUT,
                PlayerControlButton.SPEED,
                PlayerControlButton.REPEAT,
                PlayerControlButton.SLEEP_TIMER,
                PlayerControlButton.AMBIENT,
                PlayerControlButton.FOLLOW_ALONG,
                PlayerControlButton.QUEUE,
            ),
            PlayerControlButton.inOrder,
        )
        assertEquals(7, PlayerControlButton.inOrder.size)
    }

    // ── Immersive toggle (300ms) ────────────────────────────────────────────────────────────

    @Test
    fun immersiveFadeIs300ms() {
        assertEquals(300, IMMERSIVE_FADE_MS)
    }

    @Test
    fun tapTogglesImmersiveAndChromeVisibility() {
        var state = PlayerOverlayState()
        assertTrue(state.chromeVisible)
        state = state.reduce(PlayerOverlayEvent.ToggleImmersive)
        assertTrue(state.immersive)
        assertFalse(state.chromeVisible)
        state = state.reduce(PlayerOverlayEvent.ToggleImmersive)
        assertFalse(state.immersive)
        assertTrue(state.chromeVisible)
    }

    @Test
    fun immersiveIgnoredWhileQueueOrSheetOpen() {
        val queue = PlayerOverlayState().reduce(PlayerOverlayEvent.ToggleQueue)
        assertEquals(queue, queue.reduce(PlayerOverlayEvent.ToggleImmersive))
        val sheet = PlayerOverlayState().reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.SPEED))
        assertEquals(sheet, sheet.reduce(PlayerOverlayEvent.ToggleImmersive))
    }

    @Test
    fun queueAndSheetsExitImmersive() {
        val immersive = PlayerOverlayState(immersive = true)
        assertFalse(immersive.reduce(PlayerOverlayEvent.ToggleQueue).immersive)
        val withSheet = immersive.reduce(PlayerOverlayEvent.OpenSheet(PlayerSheet.AMBIENT))
        assertFalse(withSheet.immersive)
        assertEquals(PlayerSheet.AMBIENT, withSheet.sheet)
        assertNull(withSheet.reduce(PlayerOverlayEvent.CloseSheet).sheet)
    }

    @Test
    fun backUnwindsSheetThenQueueThenImmersiveThenDismisses() {
        val full = PlayerOverlayState(immersive = true, pane = PlayerPane.QUEUE, sheet = PlayerSheet.SLEEP_TIMER)
        val step1 = requireNotNull(full.backTarget())
        assertNull(step1.sheet)
        val step2 = requireNotNull(step1.backTarget())
        assertFalse(step2.showQueue)
        val step3 = requireNotNull(step2.backTarget())
        assertFalse(step3.immersive)
        assertNull(step3.backTarget())
    }

    @Test
    fun followAlongUnlocksOnManualScrollAndRelocks() {
        var state = PlayerOverlayState()
        assertTrue(state.followAlongLocked)
        state = state.reduce(PlayerOverlayEvent.UserScrolled)
        assertFalse(state.followAlongLocked)
        state = state.reduce(PlayerOverlayEvent.LockFollowAlong)
        assertTrue(state.followAlongLocked)
    }

    // ── Seek / scrubber ─────────────────────────────────────────────────────────────────────

    @Test
    fun skipClampsToTrackBounds() {
        assertEquals(15_000L, SeekMath.skipForward(0L, 60_000L))
        assertEquals(60_000L, SeekMath.skipForward(55_000L, 60_000L))
        assertEquals(0L, SeekMath.skipBackward(5_000L, 60_000L))
        assertEquals(35_000L, SeekMath.skipBackward(50_000L, 60_000L))
        assertEquals(0L, SeekMath.skipForward(10L, 0L))
    }

    @Test
    fun scrubberFractionMapsToPositionAndBack() {
        assertEquals(30_000L, PlayerFormat.positionForFraction(0.5f, 60_000L))
        assertEquals(0L, PlayerFormat.positionForFraction(-1f, 60_000L))
        assertEquals(60_000L, PlayerFormat.positionForFraction(2f, 60_000L))
        assertEquals(0.25f, PlayerFormat.progress(15_000L, 60_000L), 0.0001f)
        assertEquals(0f, PlayerFormat.progress(10L, 0L), 0f)
    }

    // ── Formatting ──────────────────────────────────────────────────────────────────────────

    @Test
    fun clockFormatsMinutesAndHours() {
        assertEquals("0:00", PlayerFormat.clock(0L))
        assertEquals("1:05", PlayerFormat.clock(65_000L))
        assertEquals("1:01:05", PlayerFormat.clock(3_665_000L))
        assertEquals("- 0:55", PlayerFormat.remaining(5_000L, 60_000L))
        assertEquals("١:٠٥", PlayerFormat.clock(65_000L, NumberingSystem.ARAB))
    }

    @Test
    fun speedLabelLocalizesDigitsAndDecimal() {
        assertEquals("1x", PlayerFormat.speed(1.0f))
        assertEquals("1.25x", PlayerFormat.speed(1.25f))
        assertEquals("0.5x", PlayerFormat.speed(0.5f))
        assertEquals("2x", PlayerFormat.speed(2.0f))
        assertEquals("١\u066B٢٥x", PlayerFormat.speed(1.25f, NumberingSystem.ARAB))
    }

    // ── Repeat ──────────────────────────────────────────────────────────────────────────────

    @Test
    fun repeatCyclesNoneQueueTrack() {
        assertEquals(RepeatMode.ALL, PlayerFormat.nextRepeatMode(RepeatMode.OFF))
        assertEquals(RepeatMode.ONE, PlayerFormat.nextRepeatMode(RepeatMode.ALL))
        assertEquals(RepeatMode.OFF, PlayerFormat.nextRepeatMode(RepeatMode.ONE))
        assertEquals(RepeatMode.OFF, PlayerFormat.nextRepeatMode(RepeatMode.AYAH_RANGE))
    }

    // ── QuranView logic ─────────────────────────────────────────────────────────────────────

    @Test
    fun quranViewScrollIndexAndBasmalaRules() {
        assertEquals(3, QuranViewLogic.scrollIndexFor(activeAyah = 2, versesCount = 7, headerItems = 2))
        assertNull(QuranViewLogic.scrollIndexFor(null, 7, 2))
        assertNull(QuranViewLogic.scrollIndexFor(8, 7, 2))
        assertFalse(QuranViewLogic.showsBasmalaHeader(1))
        assertFalse(QuranViewLogic.showsBasmalaHeader(9))
        assertTrue(QuranViewLogic.showsBasmalaHeader(2))
    }

    // ── Player state through the in-memory bridge ───────────────────────────────────────────

    private fun track(i: Int) = AudioTrack(
        id = "t$i", source = AudioSourceKind.MAIN, title = "Surah $i", subtitle = "", artist = "Alafasy",
        url = "https://x/$i.mp3", durationMs = 60_000L, surah = i,
    )

    @Test
    fun playbackRateClampedAndSleepTimerAndAmbientReachState() {
        val bridge = InMemoryPlayerBridge(PlayerUiState())
        bridge.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track(1), track(2)), 0, true))
        assertEquals(PlaybackStatus.PLAYING, bridge.uiState.value.status)

        bridge.dispatch(AudioCommand.SetRate(5f))
        assertEquals(2.0f, bridge.uiState.value.playbackRate, 0f)
        bridge.dispatch(AudioCommand.SetRate(0.1f))
        assertEquals(0.5f, bridge.uiState.value.playbackRate, 0f)

        bridge.dispatch(AudioCommand.SetSleepTimer(15 * 60_000L, false))
        assertTrue(bridge.uiState.value.sleepTimer.isActive)
        bridge.dispatch(AudioCommand.SetSleepTimer(null, true))
        assertTrue(bridge.uiState.value.sleepTimer.stopAtEndOfSurah)
        bridge.dispatch(AudioCommand.SetSleepTimer(null, false))
        assertFalse(bridge.uiState.value.sleepTimer.isActive)

        bridge.dispatch(AudioCommand.SetRepeatMode(RepeatMode.ONE))
        assertEquals(RepeatMode.ONE, bridge.uiState.value.repeatMode)
    }

    @Test
    fun queueMoveRemoveAndJumpKeepCurrentTrackConsistent() {
        val bridge = InMemoryPlayerBridge(PlayerUiState())
        bridge.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, (1..4).map(::track), 1, true))
        assertEquals("t2", bridge.uiState.value.currentTrack?.id)

        bridge.dispatch(AudioCommand.MoveQueueItem(1, 3))
        assertEquals(3, bridge.uiState.value.queueIndex)
        assertEquals(listOf("t1", "t3", "t4", "t2"), bridge.uiState.value.queue.map { it.id })

        bridge.dispatch(AudioCommand.SelectQueueIndex(0))
        assertEquals("t1", bridge.uiState.value.currentTrack?.id)

        bridge.dispatch(AudioCommand.RemoveQueueItem(0))
        assertNotNull(bridge.uiState.value.currentTrack)
        assertEquals(3, bridge.uiState.value.queue.size)
    }

    @Test
    fun followAlongAvailabilityRequiresSurahTrack() {
        val idle = PlayerUiState()
        assertFalse(PlayerFormat.canFollowAlong(idle))
        val withTrack = PlayerUiState(currentTrack = track(18), activeSource = AudioSourceKind.MAIN)
        assertTrue(PlayerFormat.canFollowAlong(withTrack))
        val adhkar = withTrack.copy(activeSource = AudioSourceKind.ADHKAR)
        assertFalse(PlayerFormat.canFollowAlong(adhkar))
    }

    @Test
    fun miniPlayerStateProgressFraction() {
        val mini = MiniPlayerState(isVisible = true, positionMs = 30_000L, durationMs = 60_000L)
        assertEquals(0.5f, mini.progress, 0.0001f)
    }

    @Test
    fun queueLogicDragTargetAndClearUpcoming() {
        assertEquals(3, QueueLogic.dragTarget(from = 1, offsetPx = 128f, rowHeightPx = 64f, size = 5))
        assertEquals(0, QueueLogic.dragTarget(from = 1, offsetPx = -500f, rowHeightPx = 64f, size = 5))
        assertEquals(4, QueueLogic.dragTarget(from = 1, offsetPx = 500f, rowHeightPx = 64f, size = 5))
        assertEquals(1, QueueLogic.dragTarget(from = 1, offsetPx = 128f, rowHeightPx = 0f, size = 5))

        assertEquals(listOf(4, 3, 2), QueueLogic.clearUpcomingIndices(queueSize = 5, currentIndex = 1))
        assertEquals(emptyList<Int>(), QueueLogic.clearUpcomingIndices(queueSize = 5, currentIndex = 4))
        assertEquals(3, QueueLogic.upcomingCount(queueSize = 5, currentIndex = 1))
        assertEquals(0, QueueLogic.upcomingCount(queueSize = 0, currentIndex = 0))
    }

    @Test
    fun ffiRewayahCanonicalSlugsMatchContentJsonKeys() {
        assertEquals("hafs", ffiRewayahCanonicalSlug(com.bayaan.core.models.RewayahId.HAFS))
        assertEquals("warsh", ffiRewayahCanonicalSlug(com.bayaan.core.models.RewayahId.WARSH))
        assertEquals("qalun", ffiRewayahCanonicalSlug(com.bayaan.core.models.RewayahId.QALUN))
        assertEquals("al-duri-abi-amr", ffiRewayahCanonicalSlug(com.bayaan.core.models.RewayahId.DURI))
        assertEquals("al-susi", ffiRewayahCanonicalSlug(com.bayaan.core.models.RewayahId.SUSI))
        assertEquals("shubah", ffiRewayahCanonicalSlug(com.bayaan.core.models.RewayahId.SHUBAH))
        assertEquals("qunbul", ffiRewayahCanonicalSlug(com.bayaan.core.models.RewayahId.QUNBUL))
        assertEquals("al-bazzi", ffiRewayahCanonicalSlug(com.bayaan.core.models.RewayahId.BAZZI))
    }

    @Test
    fun matchesFavoriteSurahMatchesRustKeyParity() = runTest {
        // Pure key-equality edge cases matching Rust `UserDb::is_favorite_surah` (`R2-MINOR-1`)
        assertTrue(
            PlayerFormat.matchesFavoriteSurah(
                favSurahNumber = 1,
                favReciterId = "alafasy",
                favRewayatId = "hafs",
                surahId = 1,
                reciterId = "alafasy",
                rewayatId = "hafs",
            ),
        )
        assertFalse(
            "Surah-only favorite must not match reciter-specific track",
            PlayerFormat.matchesFavoriteSurah(
                favSurahNumber = 1,
                favReciterId = null,
                favRewayatId = null,
                surahId = 1,
                reciterId = "alafasy",
                rewayatId = "hafs",
            ),
        )
        assertFalse(
            "Reciter-specific favorite must not match surah-only track",
            PlayerFormat.matchesFavoriteSurah(
                favSurahNumber = 1,
                favReciterId = "alafasy",
                favRewayatId = "hafs",
                surahId = 1,
                reciterId = null,
                rewayatId = null,
            ),
        )
        assertFalse(
            "Different rewayah must not match",
            PlayerFormat.matchesFavoriteSurah(
                favSurahNumber = 1,
                favReciterId = "alafasy",
                favRewayatId = "warsh",
                surahId = 1,
                reciterId = "alafasy",
                rewayatId = "hafs",
            ),
        )
        assertTrue(
            "null and empty string normalize identically to Rust unwrap_or(\"\")",
            PlayerFormat.matchesFavoriteSurah(
                favSurahNumber = 2,
                favReciterId = null,
                favRewayatId = "",
                surahId = 2,
                reciterId = "",
                rewayatId = null,
            ),
        )

        // Live Rust UserDb verification: adding a surah-only favorite does NOT mark a reciter-specific
        // track as loved, and toggling the reciter-specific track inserts then removes strictly that row.
        TestBayaanRepository().use { repo ->
            assertTrue(
                repo.toggleFavoriteSurah(
                    surahNumber = 1,
                    reciterId = null,
                    rewayatId = null,
                    userRecitationId = null,
                    nowMs = 1_000L,
                ),
            )
            val afterSurahOnly = repo.listFavoriteSurahs()
            assertTrue(
                afterSurahOnly.any { fav ->
                    PlayerFormat.matchesFavoriteSurah(
                        fav.surahNumber.toInt(),
                        fav.reciterId,
                        fav.rewayatId,
                        surahId = 1,
                        reciterId = null,
                        rewayatId = null,
                    )
                },
            )
            assertFalse(
                afterSurahOnly.any { fav ->
                    PlayerFormat.matchesFavoriteSurah(
                        fav.surahNumber.toInt(),
                        fav.reciterId,
                        fav.rewayatId,
                        surahId = 1,
                        reciterId = "alafasy",
                        rewayatId = "hafs",
                    )
                },
            )

            assertTrue(
                repo.toggleFavoriteSurah(
                    surahNumber = 1,
                    reciterId = "alafasy",
                    rewayatId = "hafs",
                    userRecitationId = null,
                    nowMs = 2_000L,
                ),
            )
            assertTrue(
                repo.listFavoriteSurahs().any { fav ->
                    PlayerFormat.matchesFavoriteSurah(
                        fav.surahNumber.toInt(),
                        fav.reciterId,
                        fav.rewayatId,
                        surahId = 1,
                        reciterId = "alafasy",
                        rewayatId = "hafs",
                    )
                },
            )

            assertFalse(
                repo.toggleFavoriteSurah(
                    surahNumber = 1,
                    reciterId = "alafasy",
                    rewayatId = "hafs",
                    userRecitationId = null,
                    nowMs = 3_000L,
                ),
            )
            assertFalse(
                repo.listFavoriteSurahs().any { fav ->
                    PlayerFormat.matchesFavoriteSurah(
                        fav.surahNumber.toInt(),
                        fav.reciterId,
                        fav.rewayatId,
                        surahId = 1,
                        reciterId = "alafasy",
                        rewayatId = "hafs",
                    )
                },
            )
        }
    }

    // @ai-start
    // ── Round 2 ─────────────────────────────────────────────────────────────────────────────

    @Test
    fun followAlongPressExplainsLocksOrToggles() {
        assertEquals(FollowAlongPress.EXPLAIN, FollowAlongPress.of(false, isEnabled = true, isLocked = true))
        assertEquals(FollowAlongPress.LOCK, FollowAlongPress.of(true, isEnabled = true, isLocked = false))
        assertEquals(FollowAlongPress.TURN_OFF, FollowAlongPress.of(true, isEnabled = true, isLocked = true))
        assertEquals(FollowAlongPress.TURN_ON, FollowAlongPress.of(true, isEnabled = false, isLocked = false))
    }

    @Test
    fun uploadIdIsReadFromBothTrackIdForms() {
        assertEquals("u1", uploadIdOf("upload-u1"))
        assertEquals("u1", uploadIdOf("upload:u1"))
        assertNull(uploadIdOf("reciter:stream:2"))
        assertNull(uploadIdOf("upload-"))
        assertNull(uploadIdOf(null))
    }

    @Test
    fun aLovedUploadAndTheCatalogueRecordingOfItsSurahAreNotTheSame() {
        fun matches(favUpload: String?, favRewayah: String?, playingUpload: String?) = PlayerFormat.matchesFavoriteSurah(
            favSurahNumber = 36,
            favReciterId = "r",
            favRewayatId = favRewayah,
            surahId = 36,
            reciterId = "r",
            rewayatId = "hafs",
            favUserRecitationId = favUpload,
            uploadId = playingUpload,
        )
        assertTrue(matches(favUpload = "u1", favRewayah = null, playingUpload = "u1"))
        assertFalse(matches(favUpload = "u2", favRewayah = null, playingUpload = "u1"))
        assertFalse(matches(favUpload = null, favRewayah = "hafs", playingUpload = "u1"))
        assertFalse(matches(favUpload = "u1", favRewayah = null, playingUpload = null))
        assertTrue("An entry saved without a rewayah", matches(favUpload = null, favRewayah = "", playingUpload = null))
    }

    @Test
    fun optionsFollowWhatTheTrackIs() {
        val catalogue = track(18).copy(reciterId = "r", rewayahId = "w")
        assertEquals(
            listOf(
                PlayerOption.DOWNLOAD,
                PlayerOption.ADD_TO_COLLECTION,
                PlayerOption.LOVE,
                PlayerOption.SHARE,
                PlayerOption.GO_TO_RECITER,
                PlayerOption.ABOUT_SURAH,
                PlayerOption.OPEN_MUSHAF,
                PlayerOption.REPEAT,
            ),
            playerOptionsFor(catalogue, canOpenReciter = true),
        )
        val upload = playerOptionsFor(catalogue.copy(id = "upload-1"), canOpenReciter = false)
        assertEquals(PlayerOption.EDIT_DETAILS, upload.first())
        assertFalse(PlayerOption.DOWNLOAD in upload)
        assertFalse(PlayerOption.SHARE in upload)
        assertEquals(
            listOf(PlayerOption.EDIT_DETAILS),
            playerOptionsFor(track(1).copy(id = "upload-1", surah = null), canOpenReciter = false),
        )
        assertEquals(
            emptyList<PlayerOption>(),
            playerOptionsFor(track(1).copy(source = AudioSourceKind.ADHKAR), canOpenReciter = true),
        )
    }

    @Test
    fun queueShowsTheCurrentTrackThenUpNextThenPlayed() {
        val sections = QueueLogic.sections(queueSize = 5, currentIndex = 2)
        assertEquals(listOf(2), sections[QueueSection.NOW_PLAYING])
        assertEquals(listOf(3, 4), sections[QueueSection.UP_NEXT])
        assertEquals(listOf(0, 1), sections[QueueSection.PLAYED])
    }

    @Test
    fun aDraggedTrackStaysInUpNext() {
        assertEquals(3, QueueLogic.dragTarget(from = 3, offsetPx = -200f, rowHeightPx = 68f, size = 6, minIndex = 3))
        assertEquals(5, QueueLogic.dragTarget(from = 3, offsetPx = 900f, rowHeightPx = 68f, size = 6, minIndex = 3))
        assertEquals(-1, QueueLogic.autoScrollDirection(top = 20f, rowHeight = 68f, viewportEnd = 900f, edge = 72f))
        assertEquals(1, QueueLogic.autoScrollDirection(top = 800f, rowHeight = 68f, viewportEnd = 900f, edge = 72f))
        assertEquals(0, QueueLogic.autoScrollDirection(top = 400f, rowHeight = 68f, viewportEnd = 900f, edge = 72f))
    }

    @Test
    fun playNextIsHiddenForTheTrackThatIsNext() {
        assertNull(QueueLogic.playNextTarget(index = 2, currentIndex = 1))
        assertEquals(2, QueueLogic.playNextTarget(index = 4, currentIndex = 1))
        // Taking a played track out moves the current one up by one.
        assertEquals(1, QueueLogic.playNextTarget(index = 0, currentIndex = 1))
    }

    @Test
    fun aReleasedPlayerClosesPastHalfwayOrOnAFlick() {
        assertTrue(playerStaysOpen(offset = 400f, velocity = 0f, height = 1000f))
        assertFalse(playerStaysOpen(offset = 600f, velocity = 0f, height = 1000f))
        assertFalse(playerStaysOpen(offset = 100f, velocity = 3000f, height = 1000f))
        assertTrue(playerStaysOpen(offset = 600f, velocity = -3000f, height = 1000f))
    }

    @Test
    fun aTapInTheReciterPaneStartsThereAndWrapsAround() {
        val surahs = reciterPaneSurahs(RustQuranMetadata.surahs, surahList = listOf(1, 36, 67, 114), sort = "desc")
        assertEquals(listOf(114, 67, 36, 1), surahs.map { it.id })
        assertEquals(listOf(36, 1, 114, 67), queueFrom(surahs, 36).map { it.id })
        assertEquals(emptyList<Int>(), queueFrom(surahs, 2).map { it.id })
    }
    // @ai-end
}
