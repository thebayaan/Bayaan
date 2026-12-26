package com.bayaan.nativeapp.ui.player

import android.app.Application
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AmbientState
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.BayaanTabletSidebar
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.TabBarItem
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.player.sheets.AmbientMixerSheet
import com.bayaan.nativeapp.ui.player.sheets.RepeatStudioSheet
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot suite
 * rendering all 8 canonical Android A4 Player surfaces using genuine staged `Manrope`,
 * `IBMPlexSansArabic`, `DigitalKhattFont`, `UthmanicHafs1Ver18`, and `surah-name-qcf` fonts,
 * live Rust `bayaan-i18n` en/ar locales, and real Rust themes & Quran/translation SQLite DBs:
 *
 * 1. `player_mini_bar_light.png` (50dp capsule, NO progress bar)
 * 2. `player_full_light.png`
 * 3. `player_full_dark.png`
 * 4. `player_follow_along_light.png` (whole-verse `alpha(0.12)` highlight)
 * 5. `player_ambient_sheet_rain.png` (single-sound Rain selected + ONE 40dp Volume slider)
 * 6. `player_repeat_studio_sheet.png`
 * 7. `player_full_rtl_ar.png` (Arabic RTL text + strictly LTR transport controls & scrubber)
 * 8. `player_tablet_docked.png` (Tablet sidebar docked player, NO progress bar)
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class PlayerVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotFilePath(name: String): String =
        "build/outputs/roborazzi/$name"

    private fun withHydratedSnapshotHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (session: StagedRustSession, i18n: BayaanLocalizationController, fontProvider: LocaleFontProvider) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            if (language != LanguageCode.EN) {
                runBlocking {
                    session.repository.updatePreferences { it.copy(language = language) }
                }
            }
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            block(session, i18n, fontProvider)
        }
    }

    @Composable
    private fun SnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(
                    readingTheme = themeSpec,
                    language = language,
                    themeCatalog = catalog,
                ) {
                    content()
                }
            }
        }
    }

    private fun sampleFatihahTrack(arabic: Boolean = false): AudioTrack = AudioTrack(
        id = "main-alafasy-001",
        source = AudioSourceKind.MAIN,
        title = if (arabic) "سورة الفاتحة" else "Al-Fatihah",
        subtitle = if (arabic) "حفص عن عاصم" else "Hafs 'an 'Asim",
        artist = if (arabic) "مشاري راشد العفاسي" else "Mishary Rashid Alafasy",
        url = "https://cdn.bayaan.app/audio/alafasy/001.mp3",
        artworkUrl = null,
        durationMs = 45_000L,
        surah = 1,
        ayah = 2,
        reciterId = "alafasy",
        rewayahId = "hafs",
    )

    private fun samplePlayerUiState(
        arabic: Boolean = false,
        activeAyah: Int = 2,
    ): PlayerUiState {
        val track = sampleFatihahTrack(arabic)
        val caps = RemoteCapabilities(
            canPlay = true,
            canPause = true,
            canSeek = true,
            canSkipNext = true,
            canSkipPrevious = true,
            canStop = true,
        )
        val mini = MiniPlayerState(
            isVisible = true,
            source = AudioSourceKind.MAIN,
            title = track.title,
            subtitle = track.subtitle,
            artist = track.artist,
            artworkUrl = null,
            isPlaying = true,
            isBuffering = false,
            isLoading = false,
            positionMs = 18_000L,
            durationMs = 45_000L,
            activeVerseKey = VerseKey(1, activeAyah),
            capabilities = caps,
            canDismiss = true,
        )
        return PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            activeChannel = FfiAudioChannel.MAIN,
            status = PlaybackStatus.PLAYING,
            currentTrack = track,
            queue = listOf(track),
            queueIndex = 0,
            positionMs = 18_000L,
            durationMs = 45_000L,
            playbackRate = 1.25f,
            repeatMode = RepeatMode.ALL,
            capabilities = caps,
            activeVerseKey = VerseKey(1, activeAyah),
            isFollowAlongAvailable = true,
            ambient = AmbientState(sound = AmbientSound.RAIN, isEnabled = true, volume = 0.35f),
            sleepTimer = SleepTimerState(isActive = true, remainingMs = 15 * 60_000L, durationMinutes = 15),
            miniPlayer = mini,
        )
    }

    // ── 1. Mini Player Bar (Light, 50dp Capsule, NO Progress Bar) ────────────

    @Test
    fun playerMiniBarLight() {
        withHydratedSnapshotHarness("snap_mini_light") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val mini = samplePlayerUiState().miniPlayer

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(theme.background)
                            .padding(horizontal = 12.dp, vertical = 20.dp),
                    ) {
                        MiniPlayerBar(
                            state = mini,
                            actions = PlayerActions(),
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("player_mini_bar_light.png"))
        }
    }

    // ── 2. Full Player Light ─────────────────────────────────────────────────

    @Test
    fun playerFullLight() {
        withHydratedSnapshotHarness("snap_full_light") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val state = samplePlayerUiState()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    FullPlayerSheet(
                        state = state,
                        actions = PlayerActions(),
                        onDismiss = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("player_full_light.png"))
        }
    }

    // ── 3. Full Player Dark ──────────────────────────────────────────────────

    @Test
    fun playerFullDark() {
        withHydratedSnapshotHarness("snap_full_dark") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            val state = samplePlayerUiState()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    FullPlayerSheet(
                        state = state,
                        actions = PlayerActions(),
                        onDismiss = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("player_full_dark.png"))
        }
    }

    // ── 4. Follow-Along Quran View Light (Whole-Verse alpha(0.12) Highlight) ─

    @Test
    fun playerFollowAlongLight() {
        withHydratedSnapshotHarness("snap_follow_along") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    PlayerQuranView(
                        surahId = 1,
                        activeVerse = VerseKey(1, 2),
                        repository = session.repository,
                        followAlongLocked = true,
                        onUserScrolled = {},
                        onVerseTap = {},
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 20.dp),
                        annotations = PlayerVerseAnnotations(
                            bookmarkedVerseKeys = setOf(VerseKey(1, 1)),
                        ),
                        onWordTap = { _, _ -> },
                        onOpenVerseActions = {},
                        onRecenterFollowAlong = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("player_follow_along_light.png"))
        }
    }

    // ── 5. Ambient Sounds Sheet (Single-Sound Rain Selected + ONE 40dp Volume Slider) ─

    @Test
    fun playerAmbientSheetRain() {
        withHydratedSnapshotHarness("snap_ambient_rain") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val ambient = AmbientState(
                sound = AmbientSound.RAIN,
                isEnabled = true,
                volume = 0.35f,
            )

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    AmbientMixerSheet(
                        ambient = ambient,
                        isPrimaryActive = true,
                        actions = PlayerActions(),
                        onDismiss = {},
                        language = LanguageCode.EN,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(1_000L)
            composeRule.waitForIdle()
            composeRule.onNode(isDialog()).captureRoboImage(snapshotFilePath("player_ambient_sheet_rain.png"))
        }
    }

    // ── 6. Repeat Studio Sheet (Verse Range 2:255-257, Speed, Each Verse 2x, Whole Range 3x) ─

    @Test
    fun playerRepeatStudioSheet() {
        withHydratedSnapshotHarness("snap_repeat_studio") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val repeatState = RepeatStudioUiState(
                isActive = true,
                source = AudioSourceKind.MAIN,
                surah = 2,
                fromAyah = 255,
                toAyah = 257,
                verseRepeatCount = 2,
                rangeRepeatCount = 3,
            )

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    RepeatStudioSheet(
                        surahId = 2,
                        currentAyah = 255,
                        currentRate = 1.0f,
                        repeatStudio = repeatState,
                        activeSource = AudioSourceKind.MAIN,
                        rewayatId = "alafasy-hafs",
                        mushafRewayah = RewayahId.HAFS,
                        onStart = { _, _ -> },
                        onStop = {},
                        onDismiss = {},
                        language = LanguageCode.EN,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(1_000L)
            composeRule.waitForIdle()
            composeRule.onNode(isDialog()).captureRoboImage(snapshotFilePath("player_repeat_studio_sheet.png"))
        }
    }

    // ── 7. Full Player Arabic RTL (RTL Arabic Text + Strictly LTR Transport & Scrubber) ─

    @Test
    fun playerFullRtlAr() {
        withHydratedSnapshotHarness("snap_full_rtl_ar", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val state = samplePlayerUiState(arabic = true, activeAyah = 2)

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme, language = LanguageCode.AR) {
                    FullPlayerSheet(
                        state = state,
                        actions = PlayerActions(),
                        onDismiss = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("player_full_rtl_ar.png"))
        }
    }

    // @ai-start
    private fun captureTabletPlayer(name: String) = withHydratedSnapshotHarness("snap_$name") { session, i18n, fontProvider ->
        composeRule.setContent {
            SnapshotShell(session, i18n, fontProvider, session.repository.getReadingThemeCatalog().defaultLight) {
                FullPlayerSheet(state = samplePlayerUiState(), actions = PlayerActions(), onDismiss = {})
            }
        }
        composeRule.waitForIdle()
        composeRule.mainClock.advanceTimeBy(500L)
        composeRule.waitForIdle()
        composeRule.onRoot().captureRoboImage(snapshotFilePath("$name.png"))
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun playerTabletLandscape() = captureTabletPlayer("player_tablet_landscape")

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w800dp-h1280dp-xhdpi")
    fun playerTabletPortrait() = captureTabletPlayer("player_tablet_portrait")
    // @ai-end

    // ── 8. Tablet Docked Player (Expanded Sidebar, NO Progress Bar) ──────────

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun playerTabletDocked() {
        withHydratedSnapshotHarness("snap_tablet_docked") { session, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val mini = samplePlayerUiState().miniPlayer
            val tabs = listOf(
                TabBarItem("home", "Home", BayaanIcon.Home),
                TabBarItem("surahs", "Surahs", BayaanIcon.Quran),
                TabBarItem("search", "Search", BayaanIcon.Search),
                TabBarItem("collection", "Collection", BayaanIcon.Collection),
                TabBarItem("settings", "Settings", BayaanIcon.Settings),
            )

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, theme) {
                    Row(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(Bayaan.colors.background),
                    ) {
                        BayaanTabletSidebar(
                            items = tabs,
                            selectedKey = "surahs",
                            onSelect = {},
                            labelled = true,
                            widthDp = 1280,
                            canToggleCollapse = true,
                            onToggleCollapsed = {},
                            dockedPlayer = {
                                TabletDockedPlayer(
                                    state = mini,
                                    actions = PlayerActions(),
                                    labelled = true,
                                )
                            },
                        )
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxSize()
                                .padding(32.dp),
                            verticalArrangement = Arrangement.Center,
                            horizontalAlignment = Alignment.CenterHorizontally,
                        ) {
                            Text(
                                text = "Surah Al-Fatihah",
                                style = Bayaan.type.style(22f, FontWeight.Bold),
                                color = Bayaan.colors.text,
                            )
                            Spacer(Modifier.height(8.dp))
                            Text(
                                text = "Tablet Docked Player Parity Preview",
                                style = Bayaan.type.style(14f, FontWeight.Medium),
                                color = Bayaan.colors.textSecondary,
                            )
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("player_tablet_docked.png"))
        }
    }

    // ── 9. R1-MAJOR-5 Live Rust i18n Audit (Zero Missing Keys / Zero Arabic Leaks) ──

    @Test
    fun allPlayerI18nKeysResolveInEnglishAndArabicWithoutFallbackLeaks() {
        val plainKeys = listOf(
            "common:actions.clear",
            "common:actions.close",
            "common:actions.pause",
            "common:actions.play",
            "common:actions.retry",
            "common:keyboard.menus.playback",
            "common:terms.bookmark",
            "content:rewayah.short.hafs",
            "content:rewayah.short.warsh",
            "content:rewayah.short.qalun",
            "content:rewayah.short.al-duri-abi-amr",
            "content:rewayah.short.al-susi",
            "content:rewayah.short.shubah",
            "content:rewayah.short.qunbul",
            "content:rewayah.short.al-bazzi",
            "player:a11y.closePlayer",
            "player:a11y.displayOptions",
            "player:a11y.followAlong",
            "player:a11y.love",
            "player:a11y.moreOptions",
            "player:a11y.next",
            "player:a11y.previous",
            "player:a11y.queue",
            "player:a11y.repeat",
            "player:panes.queue",
            "player:playback.failedTitle",
            "player:queue.clearUpNext",
            "player:queue.empty",
            "player:queue.upNext",
            "player:verse.footnote",
            "reader:toolbar.stop",
            "sheets:ambient.none",
            "sheets:ambient.sounds.fireplace",
            "sheets:ambient.sounds.forest",
            "sheets:ambient.sounds.ocean",
            "sheets:ambient.sounds.rain",
            "sheets:ambient.sounds.stream",
            "sheets:ambient.sounds.thunder",
            "sheets:ambient.sounds.wind",
            "sheets:ambient.title",
            "sheets:ambient.volume",
            "sheets:playbackSpeed.title",
            "sheets:repeat.eachVerse",
            "sheets:repeat.from",
            "sheets:repeat.loop",
            "sheets:repeat.playSpeed",
            "sheets:repeat.range",
            "sheets:repeat.start",
            "sheets:repeat.title",
            "sheets:repeat.to",
            "sheets:repeat.verseRange",
            "sheets:sleepTimer.title",
            "sheets:sleepTimer.turnOff",
            "sheets:whichAyah.openMushaf",
        )
        val formatKeys = listOf(
            "player:a11y.skipBack" to mapOf("seconds" to "15"),
            "player:a11y.skipForward" to mapOf("seconds" to "15"),
            "player:queue.remove" to mapOf("title" to "Al-Fatihah"),
            "player:queue.reorder" to mapOf("title" to "Al-Fatihah"),
        )
        val pluralKeys = listOf(
            "sheets:repeat.times",
            "sheets:sleepTimer.minutesOption",
            "sheets:sleepTimer.minutesRemaining",
            "sheets:sleepTimer.secondsRemaining",
        )

        val enValues = mutableMapOf<String, String>()
        withHydratedSnapshotHarness("i18n_en", language = LanguageCode.EN) { _, i18n, _ ->
            val s = i18n.strings.value
            plainKeys.forEach { key ->
                val v = s.get(key)
                assertNotEquals("Missing EN key: $key", key, v)
                assertTrue("Blank EN key: $key", v.isNotBlank())
                enValues[key] = v
            }
            formatKeys.forEach { (key, params) ->
                val v = s.format(key, params)
                assertNotEquals("Missing EN format key: $key", key, v)
                assertFalse("Uninterpolated placeholder in EN $key: $v", v.contains("{{"))
            }
            pluralKeys.forEach { key ->
                for (n in listOf(1L, 2L, 3L)) {
                    val v = s.plural(key, n, mapOf("count" to n.toString()))
                    assertNotEquals("Missing EN plural key: $key ($n)", key, v)
                    assertFalse("Uninterpolated placeholder in EN $key ($n): $v", v.contains("{{"))
                }
            }
        }

        withHydratedSnapshotHarness("i18n_ar", language = LanguageCode.AR) { _, i18n, _ ->
            val s = i18n.strings.value
            plainKeys.forEach { key ->
                val v = s.get(key)
                assertNotEquals("Missing AR key: $key", key, v)
                assertTrue("Blank AR key: $key", v.isNotBlank())
                assertNotEquals("English leak in AR for $key", enValues[key], v)
            }
            formatKeys.forEach { (key, params) ->
                val v = s.format(key, params)
                assertNotEquals("Missing AR format key: $key", key, v)
                assertFalse("Uninterpolated placeholder in AR $key: $v", v.contains("{{"))
            }
            pluralKeys.forEach { key ->
                for (n in listOf(1L, 2L, 3L)) {
                    val v = s.plural(key, n, mapOf("count" to n.toString()))
                    assertNotEquals("Missing AR plural key: $key ($n)", key, v)
                    assertFalse("Uninterpolated placeholder in AR $key ($n): $v", v.contains("{{"))
                }
            }
        }
    }
}
