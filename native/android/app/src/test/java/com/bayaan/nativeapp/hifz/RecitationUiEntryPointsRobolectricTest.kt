package com.bayaan.nativeapp.hifz

import android.app.Application
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Build
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText // @ai
import androidx.compose.ui.test.performScrollToKey
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAmbientSoundId
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioSessionMode
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.core.AndroidAudioFocusCoordinator
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayHost
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationStatus
import com.bayaan.nativeapp.ui.hifz.ReciteToSearchRow
import com.bayaan.nativeapp.ui.hifz.RecitationMicToolbarButton
import com.bayaan.nativeapp.ui.mushaf.MushafBottomChromeBar
import com.bayaan.nativeapp.ui.mushaf.MushafReadingMode // @ai
import com.bayaan.nativeapp.ui.mushaf.MushafSettingsSheet
import com.bayaan.nativeapp.ui.mushaf.MushafUiState
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import java.io.File

/**
 * Robolectric + Compose UI verification of ALL 3 `origin/develop` recitation entry points AND
 * manifest `RECORD_AUDIO` gating under BOTH default (`ENABLE_ANDROID_RECITATION = false`) AND
 * opt-in (`-PbayaanEnableAndroidRecitation=true`) builds:
 * 1. Mushaf bottom bar mic button (`mushaf_recitation_mic_button`) + dormant overlay host
 * 2. Search "Recite to search" row (`search_recite_to_search_row`)
 * 3. Mushaf Settings Recitation section (`mushaf_settings_recitation_section`)
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class RecitationUiEntryPointsRobolectricTest {

    @get:Rule
    val composeRule = createMainThreadComposeRule()

    @get:Rule
    val tempFolder = TemporaryFolder()

    @Test
    fun mergedManifestRecordAudioPermissionMatchesBuildFlag() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.getPackageInfo(
                context.packageName,
                PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(
                context.packageName,
                PackageManager.GET_PERMISSIONS,
            )
        }
        val perms = pkgInfo.requestedPermissions?.toSet().orEmpty()
        assertEquals(
            "Merged RECORD_AUDIO permission must match BuildConfig.ENABLE_ANDROID_RECITATION",
            BuildConfig.ENABLE_ANDROID_RECITATION,
            "android.permission.RECORD_AUDIO" in perms,
        )

        val capture = PlatformAudioCaptureFactory.create(context)
        try {
            if (!BuildConfig.ENABLE_ANDROID_RECITATION) {
                assertTrue(capture === DisabledAudioCaptureSource)
                assertEquals(
                    AudioCaptureStartResult.Unavailable,
                    capture.start(onFrameLe = {}, onError = {}),
                )
            } else {
                assertTrue(capture !== DisabledAudioCaptureSource)
            }
        } finally {
            capture.close()
        }
    }

    @Test
    fun entryPoint1MushafMicButtonRespectsAvailabilityAndHafsOnly() {
        val theme = ReadingThemeCatalog.Empty.defaultLight
        val activeOverlay = MushafRecitationOverlayState(
            status = MushafRecitationStatus.LISTENING,
            statusLabel = "Listening",
        )

        composeRule.setContent {
            BayaanTheme(readingTheme = theme, themeCatalog = ReadingThemeCatalog.Empty) {
                MushafBottomChromeBar(
                    visible = true,
                    activeSurahName = "Al-Fatihah",
                    activePlayingVerse = null,
                    isAudioPlaying = false,
                    isAudioActive = false,
                    themeSpec = theme,
                    onOpenSearch = {},
                    onTogglePlayPause = {},
                    onSkipPrevious = {},
                    onSkipNext = {},
                    onOpenAudioOptions = {},
                    onStopAudio = {},
                    rewayah = RewayahId.HAFS,
                    recitationOverlayState = activeOverlay,
                    onToggleRecitationMic = {},
                )
                MushafRecitationOverlayHost(
                    state = activeOverlay,
                    rewayahId = RewayahId.HAFS.canonicalSlug,
                    isDarkTheme = false,
                    textColor = theme.text,
                    surfaceColor = theme.background,
                )
            }
        }
        composeRule.waitForIdle()

        val hafsMicNodes = composeRule.onAllNodesWithTag("mushaf_recitation_mic_button").fetchSemanticsNodes()
        val listeningPillNodes = composeRule.onAllNodesWithText("Listening").fetchSemanticsNodes()
        if (BuildConfig.ENABLE_ANDROID_RECITATION) {
            assertEquals("Opt-in build must show Mushaf mic button on Hafs", 1, hafsMicNodes.size)
            assertEquals(
                "Opt-in build must render the status in the reciting bar and in the overlay pill", // @ai
                2, // @ai
                listeningPillNodes.size,
            )
            assertEquals(
                "Active take mic button must expose stopFollowAlong accessibility label",
                1,
                composeRule.onAllNodesWithContentDescription("Stop follow-along").fetchSemanticsNodes().size,
            )
        } else {
            assertTrue("Default Release build must emit 0 Mushaf mic button nodes", hafsMicNodes.isEmpty())
            assertTrue(
                "Default Release build must emit 0 MushafRecitationOverlayHost nodes",
                listeningPillNodes.isEmpty(),
            )
        }
    }

    @Test
    fun entryPoint1IdleMushafMicButtonUsesFollowMineAccessibilityLabel() {
        val theme = ReadingThemeCatalog.Empty.defaultLight
        composeRule.setContent {
            BayaanTheme(readingTheme = theme, themeCatalog = ReadingThemeCatalog.Empty) {
                RecitationMicToolbarButton(
                    rewayahId = RewayahId.HAFS.canonicalSlug,
                    state = MushafRecitationOverlayState.Dormant,
                    textColor = theme.text,
                    onClick = {},
                )
            }
        }
        composeRule.waitForIdle()
        val followMineNodes = composeRule.onAllNodesWithContentDescription("Follow my recitation").fetchSemanticsNodes()
        if (BuildConfig.ENABLE_ANDROID_RECITATION) {
            assertEquals("Idle mic button must expose followMine accessibility label", 1, followMineNodes.size)
        } else {
            assertTrue("Default Release build must emit 0 idle mic button nodes", followMineNodes.isEmpty())
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun androidAudioFocusCoordinatorRequestsTransientExclusiveForMicAndAbandonsOnInactive() = runTest {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val shadowAudioManager = Shadows.shadowOf(audioManager)
        shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)

        val coordinator = AndroidAudioFocusCoordinator(context)
        val receivedEvents = mutableListOf<AudioFocusEvent>()
        val collector = backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            coordinator.events.collect { receivedEvents.add(it) }
        }

        try {
            // 1. MIC_CAPTURE must request AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE + USAGE_VOICE_COMMUNICATION.
            assertTrue(coordinator.applyMode(AudioSessionMode.MIC_CAPTURE))
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)
            assertTrue(coordinator.hasAudioFocus.value)

            val shadowMicReq = shadowAudioManager.lastAudioFocusRequest
            assertNotNull("AndroidAudioFocusCoordinator must call AudioManager.requestAudioFocus", shadowMicReq)
            val platformMicReq = shadowMicReq!!.audioFocusRequest
            assertNotNull("API 26+ AudioFocusRequest must be submitted", platformMicReq)
            assertEquals(
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE,
                platformMicReq!!.focusGain,
            )
            assertEquals(
                AudioAttributes.USAGE_VOICE_COMMUNICATION,
                platformMicReq.audioAttributes.usage,
            )
            assertEquals(
                AudioAttributes.CONTENT_TYPE_SPEECH,
                platformMicReq.audioAttributes.contentType,
            )
            assertFalse("MIC_CAPTURE must not accept delayed focus gain", platformMicReq.acceptsDelayedFocusGain())
            assertFalse("MIC_CAPTURE must not pause on duck", platformMicReq.willPauseWhenDucked())

            // 2. Focus change callbacks update hasAudioFocus and emit exact AudioFocusEvent sequence.
            coordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
            assertFalse(coordinator.hasAudioFocus.value)
            coordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_GAIN)
            assertTrue(coordinator.hasAudioFocus.value)
            coordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_LOSS)
            assertFalse(coordinator.hasAudioFocus.value)
            coordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK)

            assertEquals(
                listOf(
                    AudioFocusEvent.FocusLostTransient,
                    AudioFocusEvent.FocusGained,
                    AudioFocusEvent.FocusLost,
                    AudioFocusEvent.FocusLostTransientCanDuck,
                ),
                receivedEvents,
            )

            // 3. Transitioning to INACTIVE abandons the exact active AudioFocusRequest cleanly.
            assertTrue(coordinator.applyMode(AudioSessionMode.INACTIVE))
            assertEquals(AudioSessionMode.INACTIVE, coordinator.currentMode.value)
            assertFalse(coordinator.hasAudioFocus.value)
            assertSame(
                "INACTIVE must abandon the active MIC_CAPTURE AudioFocusRequest",
                platformMicReq,
                shadowAudioManager.lastAbandonedAudioFocusRequest,
            )

            // 4. PLAYBACK uses AUDIOFOCUS_GAIN + USAGE_MEDIA + delayed focus gain and abandons cleanly.
            assertTrue(coordinator.applyMode(AudioSessionMode.PLAYBACK))
            val platformPlaybackReq = shadowAudioManager.lastAudioFocusRequest!!.audioFocusRequest!!
            assertEquals(AudioManager.AUDIOFOCUS_GAIN, platformPlaybackReq.focusGain)
            assertEquals(AudioAttributes.USAGE_MEDIA, platformPlaybackReq.audioAttributes.usage)
            assertTrue(platformPlaybackReq.acceptsDelayedFocusGain())

            coordinator.abandonFocus()
            assertEquals(AudioSessionMode.INACTIVE, coordinator.currentMode.value)
            assertFalse(coordinator.hasAudioFocus.value)
            assertSame(platformPlaybackReq, shadowAudioManager.lastAbandonedAudioFocusRequest)
        } finally {
            collector.cancel()
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun liveRustSetMicActiveStopPermanentFocusLossAndPreemptionCoordinateAndroidAudioFocus() = runTest {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val shadowAudioManager = Shadows.shadowOf(audioManager)
        shadowAudioManager.setNextFocusRequestResponse(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)

        val root = tempFolder.newFolder("live_jni_android_audio_focus")
        val modelsDir = File(root, "models").apply { mkdirs() }
        val assetsDir = File(root, "assets").apply { mkdirs() }
        val userDb = File(root, "bayaan_user.db")
        val paths = HifzRecitationControllerTestBase.createReadyPaths(modelsDir, includeJudge = true) // @ai

        val rustCore = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDb.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        val coordinator = AndroidAudioFocusCoordinator(context)
        val capture = HifzRecitationControllerTestBase.FakeCapture(permitted = true)
        val dispatcher = StandardTestDispatcher(testScheduler)
        val controller = HifzRecitationController(
            audioCapture = capture,
            engine = HifzRecitationControllerTestBase.ScriptedEngine(),
            inference = HifzRecitationControllerTestBase.FakeInference(),
            assetPathsProvider = { paths },
            audioFocusCoordinator = coordinator,
            setMicActive = { active -> rustCore.setMicActive(active) },
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { testScheduler.currentTime },
        )

        var modeSeenByPreemptionListener: AudioSessionMode? = null
        val unregisterObserver = coordinator.registerTransitionListener { transition ->
            if (transition.effects.any { it is FfiUnifiedAudioEffect.StopRecitation }) {
                modeSeenByPreemptionListener = coordinator.currentMode.value
            }
        }

        try {
            controller.preparePassage("Al-Fatihah 1:1", HifzRecitationControllerTestBase.fatiha1)

            // 1. Starting recitation via live Rust setMicActive(true) acquires AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE.
            assertTrue(controller.startRecitation())
            runCurrent()
            assertEquals(ActiveRecitationMode.FOLLOW_ALONG, controller.activeMode.value)
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)
            assertTrue(coordinator.hasAudioFocus.value)
            val firstMicReq = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest
            assertNotNull("Start recitation must request Android AudioFocusRequest", firstMicReq)
            assertEquals(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE, firstMicReq!!.focusGain)
            assertEquals(AudioAttributes.USAGE_VOICE_COMMUNICATION, firstMicReq.audioAttributes.usage)

            // 2. Normal stop via live Rust setMicActive(false) returns ConfigureAudioSession(PLAYBACK) + IDLE;
            //    AndroidAudioFocusCoordinator MUST abandon firstMicReq to INACTIVE with ZERO AUDIOFOCUS_GAIN request!
            controller.stopRecitationAndAwait(HifzStopReason.USER)
            advanceUntilIdle()
            assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
            assertFalse(capture.isCapturing)
            assertEquals(AudioSessionMode.INACTIVE, coordinator.currentMode.value)
            assertFalse(coordinator.hasAudioFocus.value)
            assertSame(
                "Normal stop must abandon AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE cleanly",
                firstMicReq,
                shadowAudioManager.lastAbandonedAudioFocusRequest,
            )
            assertSame(
                "Normal stop must NEVER issue a subsequent AUDIOFOCUS_GAIN request while IDLE",
                firstMicReq,
                shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest,
            )

            // Re-delivering the idle snapshot (as BayaanApplication's FfiEngineEvent.AudioTransition does)
            // must remain INACTIVE with zero spurious AUDIOFOCUS_GAIN request.
            val idleSnapshot = rustCore.audioUnifiedSnapshot()
            assertEquals(FfiAudioChannel.IDLE, idleSnapshot.activeChannel)
            assertEquals(FfiAudioSessionMode.PLAYBACK, idleSnapshot.sessionMode)
            coordinator.applyTransition(idleSnapshot)
            assertEquals(AudioSessionMode.INACTIVE, coordinator.currentMode.value)
            assertFalse(coordinator.hasAudioFocus.value)
            assertSame(firstMicReq, shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest)

            // 3. Permanent AUDIOFOCUS_LOSS (incoming call / competing app) stops recitation (INTERRUPTION)
            //    and abandons secondMicReq cleanly to INACTIVE — NEVER stealing AUDIOFOCUS_GAIN back!
            assertTrue(controller.startRecitation())
            runCurrent()
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)
            assertTrue(coordinator.hasAudioFocus.value)
            val secondMicReq = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest!!
            assertEquals(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE, secondMicReq.focusGain)

            coordinator.dispatchFocusChangeForTest(AudioManager.AUDIOFOCUS_LOSS)
            advanceUntilIdle()
            assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
            assertFalse(capture.isCapturing)
            assertEquals(AudioSessionMode.INACTIVE, coordinator.currentMode.value)
            assertFalse(coordinator.hasAudioFocus.value)
            assertSame(
                "Permanent AUDIOFOCUS_LOSS must abandon active MIC_CAPTURE focus request",
                secondMicReq,
                shadowAudioManager.lastAbandonedAudioFocusRequest,
            )
            assertSame(
                "Permanent AUDIOFOCUS_LOSS must NEVER steal AUDIOFOCUS_GAIN back from interrupting app/call",
                secondMicReq,
                shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest,
            )

            // 4. Preemption via live Rust audioPlayWord(...) updates currentMode -> PLAYBACK BEFORE
            //    notifying StopRecitation listeners, acquires AUDIOFOCUS_GAIN (USAGE_MEDIA), and
            //    StopRecitation cleanup must NOT abandon the incoming playback request!
            assertTrue(controller.startRecitation())
            runCurrent()
            assertEquals(AudioSessionMode.MIC_CAPTURE, coordinator.currentMode.value)
            val thirdMicReq = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest!!
            assertEquals(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE, thirdMicReq.focusGain)

            val playbackTransition = rustCore.audioPlayWord(
                verseKey = FfiVerseKey(1u, 1u),
                position = 1u,
                urlOverride = "https://example.com/001001001.mp3",
            )
            assertEquals(FfiAudioChannel.WORD, playbackTransition.activeChannel)
            assertTrue(playbackTransition.effects.any { it is FfiUnifiedAudioEffect.StopRecitation })

            coordinator.applyTransition(playbackTransition)
            advanceUntilIdle()

            assertEquals(
                "transitionListeners must see updated PLAYBACK mode before StopRecitation runs",
                AudioSessionMode.PLAYBACK,
                modeSeenByPreemptionListener,
            )
            assertEquals(ActiveRecitationMode.NONE, controller.activeMode.value)
            assertFalse(capture.isCapturing)
            assertEquals(AudioSessionMode.PLAYBACK, coordinator.currentMode.value)
            assertTrue(coordinator.hasAudioFocus.value)
            val playbackReq = shadowAudioManager.lastAudioFocusRequest?.audioFocusRequest!!
            assertEquals(AudioManager.AUDIOFOCUS_GAIN, playbackReq.focusGain)
            assertEquals(AudioAttributes.USAGE_MEDIA, playbackReq.audioAttributes.usage)
            assertSame(
                "Preemption must abandon only the prior MIC_CAPTURE request and keep PLAYBACK held",
                thirdMicReq,
                shadowAudioManager.lastAbandonedAudioFocusRequest,
            )

            // 5. While an ambient track is playing, audioOnWordEnded keeps PLAYBACK held until ambient stops.
            val ambientOn = rustCore.audioSetAmbient(FfiAmbientSoundId.RAIN, 0.3f, true)
            coordinator.applyTransition(ambientOn)
            val wordEndedWithAmbient = rustCore.audioOnWordEnded()
            assertEquals(FfiAudioChannel.IDLE, wordEndedWithAmbient.activeChannel)
            assertTrue(wordEndedWithAmbient.ambientMixer.tracks.any { it.playing })
            coordinator.applyTransition(wordEndedWithAmbient)
            assertEquals(AudioSessionMode.PLAYBACK, coordinator.currentMode.value)
            assertTrue(coordinator.hasAudioFocus.value)

            val ambientOff = rustCore.audioStopAllAmbient()
            coordinator.applyTransition(ambientOff)
            assertEquals(AudioSessionMode.INACTIVE, coordinator.currentMode.value)
            assertFalse(coordinator.hasAudioFocus.value)
            assertSame(playbackReq, shadowAudioManager.lastAbandonedAudioFocusRequest)
        } finally {
            unregisterObserver()
            controller.close()
            rustCore.close()
        }
    }

    @Test
    fun entryPoint1MushafMicButtonHiddenOnNonHafsRewayahEvenWhenOptInEnabled() {
        val theme = ReadingThemeCatalog.Empty.defaultLight
        composeRule.setContent {
            BayaanTheme(readingTheme = theme, themeCatalog = ReadingThemeCatalog.Empty) {
                MushafBottomChromeBar(
                    visible = true,
                    activeSurahName = "Al-Fatihah",
                    activePlayingVerse = null,
                    isAudioPlaying = false,
                    isAudioActive = false,
                    themeSpec = theme,
                    onOpenSearch = {},
                    onTogglePlayPause = {},
                    onSkipPrevious = {},
                    onSkipNext = {},
                    onOpenAudioOptions = {},
                    onStopAudio = {},
                    rewayah = RewayahId.WARSH,
                    recitationOverlayState = MushafRecitationOverlayState.Dormant,
                    onToggleRecitationMic = {},
                )
            }
        }
        composeRule.waitForIdle()
        assertTrue(
            "Mushaf mic button must NEVER show on non-Hafs rewayat (Warsh)",
            composeRule.onAllNodesWithTag("mushaf_recitation_mic_button").fetchSemanticsNodes().isEmpty(),
        )
    }

    @Test
    fun entryPoint2SearchReciteToSearchRowMatchesBuildFlag() {
        composeRule.setContent {
            BayaanTheme(
                readingTheme = ReadingThemeCatalog.Empty.defaultLight,
                themeCatalog = ReadingThemeCatalog.Empty,
            ) {
                ReciteToSearchRow(onClick = {})
            }
        }
        composeRule.waitForIdle()
        val nodes = composeRule.onAllNodesWithTag("search_recite_to_search_row").fetchSemanticsNodes()
        if (BuildConfig.ENABLE_ANDROID_RECITATION) {
            assertEquals("Opt-in build must show Recite to search row", 1, nodes.size)
        } else {
            assertTrue("Default Release build must emit 0 Recite to search row nodes", nodes.isEmpty())
        }
    }

    @Test
    fun entryPoint3MushafSettingsRecitationSectionMatchesBuildFlagAndPlayerContext() {
        val theme = ReadingThemeCatalog.Empty.defaultLight
        val uiState = MushafUiState(
            currentPage = 1,
            renderer = MushafRenderer.DK_V2,
            rewayah = RewayahId.HAFS,
            themeCatalog = ReadingThemeCatalog.Empty,
            appearanceMode = AppearanceMode.LIGHT,
            activeReadingThemeId = theme.id,
        )

        composeRule.setContent {
            BayaanTheme(readingTheme = theme, themeCatalog = ReadingThemeCatalog.Empty) {
                MushafSettingsSheet(
                    uiState = uiState,
                    isTablet = false,
                    onSelectReadingMode = {},
                    onSelectScrollMode = {},
                    onSelectPageDesign = {},
                    onSelectRenderer = {},
                    onSelectRewayah = {},
                    onSelectReadingTheme = {},
                    onSetTajweedEnabled = {},
                    onSetShowRewayahDiffs = {},
                    onSetShowThemes = {},
                    onSelectAllahNameColor = {},
                    onSelectTextWeight = {},
                    onSetFontScale = {},
                    onSetTranslationFontScale = {},
                    onSetShowTranslationsInVerseMode = {},
                    onSetWbwInlineEnabled = {},
                    onSetWbwShowTranslation = {},
                    onSetWbwShowTransliteration = {},
                    onToggleTranslationEdition = {},
                    onDismiss = {},
                    isPlayerContext = false,
                )
            }
        }
        composeRule.waitForIdle()
        composeRule.mainClock.advanceTimeBy(500L)
        composeRule.waitForIdle()

        if (BuildConfig.ENABLE_ANDROID_RECITATION) {
            composeRule.onNodeWithTag("mushaf_settings_list").performScrollToKey("recitation_section")
            composeRule.waitForIdle()
            val nodes = composeRule.onAllNodesWithTag("mushaf_settings_recitation_section").fetchSemanticsNodes()
            assertEquals("Opt-in Mushaf Settings must show Recitation section", 1, nodes.size)
        } else {
            composeRule.onNodeWithTag("mushaf_settings_list").performScrollToKey("font_section")
            composeRule.waitForIdle()
            val nodes = composeRule.onAllNodesWithTag("mushaf_settings_recitation_section").fetchSemanticsNodes()
            assertTrue("Default Release Mushaf Settings must hide Recitation section", nodes.isEmpty())
        }
    }

    @Test
    fun entryPoint3MushafSettingsRecitationSectionAlwaysHiddenInPlayerContext() {
        val theme = ReadingThemeCatalog.Empty.defaultLight
        val uiState = MushafUiState(
            currentPage = 1,
            renderer = MushafRenderer.DK_V2,
            rewayah = RewayahId.HAFS,
            // @ai-start
            readingMode = MushafReadingMode.VERSE_BY_VERSE,
            // @ai-end
            themeCatalog = ReadingThemeCatalog.Empty,
            appearanceMode = AppearanceMode.LIGHT,
            activeReadingThemeId = theme.id,
        )

        composeRule.setContent {
            BayaanTheme(readingTheme = theme, themeCatalog = ReadingThemeCatalog.Empty) {
                MushafSettingsSheet(
                    uiState = uiState,
                    isTablet = false,
                    onSelectReadingMode = {},
                    onSelectScrollMode = {},
                    onSelectPageDesign = {},
                    onSelectRenderer = {},
                    onSelectRewayah = {},
                    onSelectReadingTheme = {},
                    onSetTajweedEnabled = {},
                    onSetShowRewayahDiffs = {},
                    onSetShowThemes = {},
                    onSelectAllahNameColor = {},
                    onSelectTextWeight = {},
                    onSetFontScale = {},
                    onSetTranslationFontScale = {},
                    onSetShowTranslationsInVerseMode = {},
                    onSetWbwInlineEnabled = {},
                    onSetWbwShowTranslation = {},
                    onSetWbwShowTransliteration = {},
                    onToggleTranslationEdition = {},
                    onDismiss = {},
                    isPlayerContext = true,
                )
            }
        }
        composeRule.waitForIdle()
        composeRule.mainClock.advanceTimeBy(500L)
        composeRule.waitForIdle()

        // @ai-start
        val list = composeRule.onNodeWithTag("mushaf_settings_list")
        listOf("view_type", "scroll_direction").forEach { key ->
            assertTrue(
                "Player context has no $key section",
                runCatching { list.performScrollToKey(key) }.isFailure,
            )
        }
        list.performScrollToKey("wbw_section")
        composeRule.waitForIdle()
        composeRule.onNodeWithText("English Meanings").assertExists()
        // The section header stays; a second match would be the inline switch.
        assertEquals(
            1,
            composeRule.onAllNodesWithText("Word by Word", ignoreCase = true).fetchSemanticsNodes().size,
        )
        // @ai-end
        composeRule.onNodeWithTag("mushaf_settings_list").performScrollToKey("font_section")
        composeRule.waitForIdle()
        assertTrue(
            "Player context Mushaf Settings must NEVER show Recitation section",
            composeRule.onAllNodesWithTag("mushaf_settings_recitation_section").fetchSemanticsNodes().isEmpty(),
        )
    }
}
