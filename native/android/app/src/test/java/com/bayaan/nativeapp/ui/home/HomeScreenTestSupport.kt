// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.adhkar.AdhkarSessionRuntime
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import java.io.File
import java.time.LocalDateTime
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.junit.After
import org.junit.Rule
import org.junit.rules.TemporaryFolder

/** Player bridge that records commands and shows whatever state the test sets. */
internal class RecordingPlayerBridge(initialState: PlayerUiState = PlayerUiState()) : PlayerBridge {
    private val _uiState = MutableStateFlow(initialState)
    override val uiState: StateFlow<PlayerUiState> = _uiState.asStateFlow()
    private val _miniPlayerState = MutableStateFlow(initialState.miniPlayer)
    override val miniPlayerState: StateFlow<MiniPlayerState> = _miniPlayerState.asStateFlow()
    private val _activeVerseKey = MutableStateFlow(initialState.activeVerseKey)
    override val activeVerseKey: StateFlow<VerseKey?> = _activeVerseKey.asStateFlow()
    val commands = mutableListOf<AudioCommand>()

    override fun dispatch(command: AudioCommand) {
        commands += command
    }

    fun setState(next: PlayerUiState) {
        _uiState.value = next
    }
}

internal fun historyRow(
    id: String,
    reciterId: String,
    rewayatId: String? = "hafs",
    surah: Int? = 18,
    positionMs: Long = 0L,
    durationMs: Long = 0L,
    uploadId: String? = null,
    updatedAtMs: Long = 0L,
): FfiListeningHistoryEntry = FfiListeningHistoryEntry(
    id = id,
    reciterId = reciterId,
    rewayatId = rewayatId,
    surahNumber = surah?.toUShort(),
    positionMs = positionMs.toULong(),
    durationMs = durationMs.toULong(),
    isUserUpload = uploadId != null,
    userRecitationId = uploadId,
    titleOverride = null,
    artistOverride = null,
    playCount = 1u,
    updatedAtMs = updatedAtMs,
)

internal fun mainTrack(
    id: String,
    reciterId: String?,
    rewayahId: String?,
    surah: Int?,
): AudioTrack = AudioTrack(
    id = id,
    source = AudioSourceKind.MAIN,
    title = "Surah $surah",
    subtitle = "",
    artist = reciterId.orEmpty(),
    url = "https://cdn.thebayaan.com/$surah.mp3",
    surah = surah,
    reciterId = reciterId,
    rewayahId = rewayahId,
)

/** Renders [HomeScreen] against a live Rust session with an empty listening history. */
abstract class HomeScreenTestBase {
    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private var homeVisible by mutableStateOf(true)

    @After
    fun resetHomeState() {
        AdhkarSessionRuntime.clearForTesting()
        HomeSession.resetForTest()
    }

    internal fun withSession(block: (StagedRustSession, UniFfiHomeFeedEngine) -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session -> block(session, UniFfiHomeFeedEngine(session.nativeEngine.engine)) }
    }

    /** Two catalogue reciters with a rewayah that has several surahs. */
    internal fun twoReciters(session: StagedRustSession, engine: HomeFeedEngine): List<FfiCatalogReciter> =
        session.nativeEngine.getReciters()
            .asSequence()
            .mapNotNull { engine.getReciter(it.id) }
            .filter { (it.rewayat.firstOrNull()?.surahList?.size ?: 0) == 114 }
            .take(2)
            .toList()

    internal fun showHome(
        session: StagedRustSession,
        engine: HomeFeedEngine,
        bridge: PlayerBridge,
        repository: BayaanRepository = session.repository,
        seedOverride: Long? = 1_700_000_004L,
        ioDispatcher: CoroutineDispatcher = Dispatchers.Unconfined,
    ) = showThemed(session, repository) {
        if (homeVisible) {
            HomeScreen(
                repository = repository,
                playerBridge = bridge,
                onOpenMushafPage = {},
                onOpenVerse = {},
                onOpenAdhkar = {},
                onOpenSurahs = {},
                homeEngine = engine,
                clock = { LocalDateTime.of(2026, 4, 10, 10, 0) },
                sessionSeedOverride = seedOverride,
                animateHeroMosaic = false,
                ioDispatcher = ioDispatcher,
            )
        }
    }

    /** Renders [content] with the app theme and the strings of the live Rust session. */
    internal fun showThemed(
        session: StagedRustSession,
        repository: BayaanRepository = session.repository,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val i18n = BayaanLocalizationController(
            rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
            initialLanguage = language,
        )
        val fonts = LocaleFontProvider(
            fontsDir = File(context.filesDir, "bayaan_data/fonts"),
            assetManager = context.assets,
        )
        val catalog = session.repository.getReadingThemeCatalog()
        composeRule.setContent {
            CompositionLocalProvider(
                LocalBayaanRepository provides repository,
                LocalHomeSyncImageLoad provides true,
            ) {
                BayaanLocalizationProvider(controller = i18n, fontProvider = fonts) {
                    BayaanTheme(
                        readingTheme = catalog.defaultLight,
                        language = language,
                        themeCatalog = catalog,
                        content = content,
                    )
                }
            }
        }
        composeRule.waitForIdle()
    }

    /** Leaves Home and comes back, as a tab change does. */
    internal fun leaveAndReturnHome() {
        homeVisible = false
        composeRule.waitForIdle()
        homeVisible = true
        composeRule.waitForIdle()
    }
}
