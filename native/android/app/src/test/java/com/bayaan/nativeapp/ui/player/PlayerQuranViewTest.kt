// @ai-generated
package com.bayaan.nativeapp.ui.player

import android.app.Application
import android.content.Context
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performMouseInput
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiAudioEffect
import com.bayaan.core.ffi.FfiMappedAyahTiming
import com.bayaan.core.ffi.FfiMushafPlaybackSnapshot
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.core.ffi.FfiUnifiedAudioEffect
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.EngineUnitMarksSource
import com.bayaan.nativeapp.ui.mushaf.MushafUnitMarksSource
import com.bayaan.nativeapp.ui.mushaf.QuranInk
import com.bayaan.nativeapp.ui.mushaf.RepeatedUnits
import com.bayaan.nativeapp.ui.player.sheets.RepeatSeed
import com.bayaan.nativeapp.ui.player.sheets.RepeatStudioSheet
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The full player's verse list over the staged databases. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xhdpi")
class PlayerQuranViewTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val english = PlayerReadingAids(showTranslation = true)

    private fun withSession(block: (StagedRustSession) -> Unit) {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = true,
        ).use { session ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            block(session)
        }
    }

    @Composable
    private fun Shell(session: StagedRustSession, content: @Composable () -> Unit) {
        val i18n = remember {
            BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
        }
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog, content = content)
            }
        }
    }

    private fun warshFatiha(session: StagedRustSession): List<PlayerQuranRow> = runBlocking {
        session.repository.loadPlayerRows(RustQuranMetadata.surahById(1)!!, RewayahId.WARSH, false, false)
    }

    private fun mapped(entry: Int, hafsKeys: List<String>) = FfiMappedAyahTiming(
        surah = 1u,
        entryAyah = entry.toUShort(),
        timestampFromMs = 0uL,
        timestampToMs = 1_000uL,
        durationMs = 1_000uL,
        reciterVerseKey = "1:$entry",
        primaryHafsAyah = 7u,
        primaryHafsKey = hafsKeys.first(),
        hafsKeys = hafsKeys,
        unitKeys = emptyList(),
        displayLabel = null,
    )

    // ── Which rows are recited ───────────────────────────────────────────────

    @Test
    fun aReciterNumberedTimingLightsOnlyTheRecitersOwnVerse() = withSession { session ->
        val rows = warshFatiha(session)
        fun lit(mode: FfiTimingNumberingMode): List<String?> {
            val state = PlayerUiState(activeMappedAyah = mapped(6, listOf("1:7")), timingNumberingMode = mode)
            return recitedRows(rows, RewayahId.WARSH, state.recitedVerse()).map { rows[it].label }
        }
        assertEquals(listOf("1:6"), lit(FfiTimingNumberingMode.RIWAYAH))
        assertEquals(listOf("1:6", "1:7"), lit(FfiTimingNumberingMode.HAFS))
    }

    // @ai-start
    @Test
    fun aMushafSessionLightsOnlyTheRecitersOwnVerse() = withSession { session ->
        val rows = warshFatiha(session)
        fun lit(mode: FfiTimingNumberingMode): List<String?> {
            val state = PlayerUiState(
                activeChannel = FfiAudioChannel.MUSHAF,
                mushafState = mushafAt(ayah = 6, hafsKeys = listOf("1:7")),
                timingNumberingMode = mode,
            )
            return recitedRows(rows, RewayahId.WARSH, state.recitedVerse()).map { rows[it].label }
        }
        assertEquals(listOf("1:6"), lit(FfiTimingNumberingMode.RIWAYAH))
        assertEquals(listOf("1:6", "1:7"), lit(FfiTimingNumberingMode.HAFS))
    }

    private fun mushafAt(ayah: Int, hafsKeys: List<String>) = FfiMushafPlaybackSnapshot(
        active = true,
        paused = false,
        rewayatId = "warsh",
        reciterId = null,
        reciterName = "",
        currentSurah = 1u,
        currentAyah = ayah.toUShort(),
        rate = 1f,
        inBasmalaIntro = false,
        hasTimestamps = true,
        numberingMode = FfiTimingNumberingMode.RIWAYAH,
        currentVerseKeys = hafsKeys,
        currentVerseLabel = null,
        rangeStartSurah = null,
        rangeStartAyah = null,
        rangeEndSurah = null,
        rangeEndAyah = null,
        verseRepeatCount = 1u,
        rangeRepeatCount = 1u,
        versePlayCount = 1u,
        rangePlayCount = 1u,
        durationMs = 0uL,
        positionMs = 0uL,
        ignoredStartVerseKey = null,
    )
    // @ai-end

    @Test
    fun everyHafsVerseOfTheRecitersVerseIsLit() = withSession { session ->
        val rows = runBlocking {
            session.repository.loadPlayerRows(RustQuranMetadata.surahById(1)!!, RewayahId.HAFS, false, false)
        }
        // A Hafs row is never matched by the reciter's own number.
        val recited = PlayerRecitedVerse(listOf(VerseKey(1, 6), VerseKey(1, 7)), reciterVerseKey = "1:5")
        assertEquals(listOf(5, 6), recitedRows(rows, RewayahId.HAFS, recited))
        assertEquals(emptyList<Int>(), recitedRows(rows, RewayahId.HAFS, null))
    }

    @Test
    fun withoutAMappedVerseTheActiveVerseIsTheRecitedOne() = withSession {
        val state = PlayerUiState(activeVerseKey = VerseKey(1, 2))
        assertEquals(PlayerRecitedVerse(listOf(VerseKey(1, 2))), state.recitedVerse())
        assertNull(PlayerUiState().recitedVerse())
    }

    @Test
    fun aRowNamesItsOwnVerseForTheSheet() = withSession { session ->
        val rows = warshFatiha(session)
        val second = rows.single { it.label == "1:7" }.selection(RewayahId.WARSH)
        assertEquals(VerseKey(1, 7), second.verseKey)
        assertEquals(listOf("1:7"), second.unitKeys)
        assertFalse(second.isWordStudyOnly)
        val basmala = rows.first().selection(RewayahId.WARSH, VerseKey(1, 1) to 2)
        assertEquals(emptyList<String>(), basmala.unitKeys)
        assertTrue(basmala.isWordStudyOnly)
        assertEquals(2, basmala.wordPosition)
    }

    // ── Header and differences ───────────────────────────────────────────────

    @Test
    fun everySurahHasItsOrnamentalHeader() = withSession { session ->
        val missing = runBlocking {
            RustQuranMetadata.surahs.filter { session.repository.loadSurahBanner(it, RewayahId.HAFS) == null }
        }
        assertEquals(emptyList<Int>(), missing.map { it.id })
    }

    @Test
    fun theDifferencesOfASurahAreWordsOfItsRows() = withSession { session ->
        val fatiha = RustQuranMetadata.surahById(1)!!
        val shown = warshFatiha(session).flatMap { it.words }.map { it.wordId }.toSet()
        val marks = runBlocking { session.repository.loadPlayerRewayahMarks(fatiha, RewayahId.WARSH) }!!
        assertTrue(marks.wordIds.any { it in shown })
        assertNull(runBlocking { session.repository.loadPlayerRewayahMarks(fatiha, RewayahId.HAFS) })
    }

    @Test
    fun differencesShowOnlyWhenOnAndForTheMushafsOwnRewayah() = withSession { session ->
        val silah = runBlocking {
            session.repository.loadPlayerRewayahMarks(RustQuranMetadata.surahById(1)!!, RewayahId.BAZZI)
        }!!.silahColor
        composeRule.setContent { Shell(session) { Player(session.repository, rewayah = RewayahId.BAZZI) } }
        fun hasSilahInk(rewayah: RewayahId, enabled: Boolean): Boolean {
            runBlocking {
                session.repository.updatePreferences { it.copy(rewayah = rewayah, rewayahHighlightsEnabled = enabled) }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("player_quran_list").performScrollToIndex(7)
            composeRule.waitForIdle()
            return composeRule.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
                .fetchSemanticsNodes()
                .mapNotNull { it.config.getOrNull(QuranInk) }
                .any { text -> text.spanStyles.any { it.item.color == silah } }
        }
        assertTrue(hasSilahInk(RewayahId.BAZZI, enabled = true))
        assertFalse(hasSilahInk(RewayahId.BAZZI, enabled = false))
        assertFalse(hasSilahInk(RewayahId.HAFS, enabled = true))
    }

    // ── Word-by-word grids ───────────────────────────────────────────────────

    @Test
    fun anUploadIsReadInTheRewayahItIsOrganizedUnder() = withSession { session ->
        fun rewayahOf(name: String?) = runBlocking {
            session.repository.resolveTrackRewayah(
                AudioTrack(
                    id = "upload:1",
                    source = AudioSourceKind.MAIN,
                    title = "",
                    subtitle = "",
                    artist = "",
                    url = "",
                    surah = 1,
                    rewayahId = name,
                ),
            )
        }
        val names = mapOf(
            "Hafs A'n Assem" to RewayahId.HAFS,
            "Shu'bah A'n Assem" to RewayahId.SHUBAH,
            "Warsh A'n Nafi'" to RewayahId.WARSH,
            "Qalon A'n Nafi'" to RewayahId.QALUN,
            "Aldori A'n Abi Amr" to RewayahId.DURI,
            "Assosi A'n Abi Amr" to RewayahId.SUSI,
            "Albizi A'n Ibn Katheer" to RewayahId.BAZZI,
            "Qunbol A'n Ibn Katheer" to RewayahId.QUNBUL,
        )
        assertEquals(names, names.mapValues { rewayahOf(it.key) })
        assertEquals(RewayahId.HAFS, rewayahOf(null))
    }

    @Test
    fun aDividedVerseHasOnlyItsOwnWordsInTheGrid() = withSession { session ->
        val rows = warshFatiha(session)
        fun grids(row: PlayerQuranRow) = runBlocking {
            session.repository.loadPlayerWordGrids(row, RewayahId.WARSH, LanguageCode.EN, false, false)
        }
        val first = grids(rows.single { it.label == "1:6" }).single()
        val second = grids(rows.single { it.label == "1:7" }).single()
        assertEquals((1..4).toList(), first.words.map { it.word.qulPosition.toInt() })
        assertEquals((5..9).toList(), second.words.map { it.word.qulPosition.toInt() })
        assertTrue(first.namesHafsVerse && second.namesHafsVerse)
        assertEquals("not (of)", second.words.first().gloss?.translation)
    }

    // ── The list ─────────────────────────────────────────────────────────────

    @Composable
    private fun Player(
        repository: BayaanRepository,
        surahId: Int = 1,
        activeVerse: VerseKey? = null,
        locked: Boolean = true,
        rewayah: RewayahId? = RewayahId.HAFS,
        readingAids: PlayerReadingAids = english,
        unitMarksSource: MushafUnitMarksSource = rememberEngineUnitMarksSource(),
        selection: PlayerVerseSelection? = null,
        isInBasmalaIntro: Boolean = false,
        trackingUnavailable: Boolean = false,
        onUserScrolled: () -> Unit = {},
        onTap: () -> Unit = {},
        onOpen: (PlayerVerseSelection) -> Unit = {},
        onRecenter: () -> Unit = {},
    ) {
        PlayerQuranView(
            surahId = surahId,
            activeVerse = activeVerse,
            repository = repository,
            followAlongLocked = locked,
            onUserScrolled = onUserScrolled,
            onVerseTap = onTap,
            contentPadding = PaddingValues(12.dp),
            isInBasmalaIntro = isInBasmalaIntro,
            onRecenterFollowAlong = onRecenter,
            rewayah = rewayah,
            selection = selection,
            onOpenVerseRow = onOpen,
            trackingUnavailable = trackingUnavailable,
            readingAids = readingAids,
            unitMarksSource = unitMarksSource,
        )
    }

    // @ai-start
    @Test
    fun talkBackOpensTheFootnoteOfATranslation() = withSession { session ->
        // The Clear Quran, which a new install reads, has no footnotes to open.
        runBlocking { session.repository.updateAppSettings(appSettingsPatch(activeTranslationIds = listOf("saheeh"))) }
        composeRule.setContent { Shell(session) { Player(session.repository) } }
        composeRule.waitForIdle()
        val note = runBlocking { session.repository.getVerseTranslation(VerseKey(1, 1), "saheeh") }.footnotes.getValue("226403")
        val actions = composeRule.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.CustomActions)).fetchSemanticsNodes()
            .map { it.config[SemanticsActions.CustomActions] }
            .first { actions -> actions.any { it.label.startsWith("Footnote") } }
        assertEquals(listOf("Footnote 1", "Footnote 2"), actions.map { it.label })
        composeRule.onNodeWithText(note).assertDoesNotExist()
        composeRule.runOnIdle { actions[1].action() }
        composeRule.onNodeWithText(note).assertExists()
    }
    // @ai-end

    // @ai-start
    private fun openRepeat(
        session: StagedRustSession,
        rewayah: RewayahId,
        currentAyah: Int = 1,
        recited: VerseKey? = null,
        seed: RepeatSeed? = null,
        running: RepeatStudioUiState = RepeatStudioUiState(),
        repository: BayaanRepository = session.repository,
    ): () -> FfiRepeatStudioRequest {
        var request: FfiRepeatStudioRequest? = null
        composeRule.setContent {
            Shell(session) {
                CompositionLocalProvider(LocalBayaanRepository provides repository) {
                    RepeatStudioSheet(
                        surahId = 2,
                        currentAyah = currentAyah,
                        currentRate = 1f,
                        repeatStudio = running,
                        activeSource = AudioSourceKind.MAIN,
                        rewayatId = "recording",
                        mushafRewayah = RewayahId.HAFS,
                        onStart = { it, _ -> request = it },
                        onStop = {},
                        onDismiss = {},
                        seed = seed,
                        rewayah = rewayah,
                        recitedVerse = recited,
                    )
                }
            }
        }
        composeRule.waitForIdle()
        return {
            composeRule.onNodeWithText("Start").performClick()
            composeRule.waitForIdle()
            requireNotNull(request)
        }
    }

    private fun step(name: String, row: Int) {
        composeRule.onAllNodesWithContentDescription(name)[row].performClick()
        composeRule.waitForIdle()
    }

    private fun FfiRepeatStudioRequest.ends() = listOf(
        fromAyah.toInt(), toAyah.toInt(), rangeStartUnit?.ayah?.toInt(), rangeEndUnit?.ayah?.toInt(),
    )

    @Test
    fun repeatNamesTheVersesOfWarshAsTheTextDoes() = withSession { session ->
        // Warsh 2:1 is Hafs 1 and 2, so its second verse is Hafs 3.
        val start = openRepeat(session, RewayahId.WARSH, seed = RepeatSeed(3, 3, VerseKey(2, 2)))
        composeRule.onNodeWithText("Al-Baqarah 2:2").assertExists()
        step("Previous", row = 0)
        composeRule.onNodeWithText("Al-Baqarah 2:1-2").assertExists()
        val request = start()
        assertEquals(listOf(1, 3, 1, 2), request.ends())
        assertEquals(FfiRewayahId.WARSH, request.rangeStartUnit?.rewayah)
    }

    @Test
    fun repeatInWarshEndsAtItsLastVerse() = withSession { session ->
        openRepeat(session, RewayahId.WARSH, currentAyah = 285)
        composeRule.onNodeWithText("Al-Baqarah 2:284").assertExists()
        step("Next", row = 1)
        composeRule.onNodeWithText("Al-Baqarah 2:284-285").assertExists()
        composeRule.onAllNodesWithContentDescription("Next")[1].assertIsNotEnabled()
    }

    @Test
    fun aRepeatInWarshStartsAtTheVerseNamedAndReopensOnIt() = withSession { session ->
        // Warsh 253 and 254 are the two parts of Hafs 255.
        val request = openRepeat(session, RewayahId.WARSH, currentAyah = 255, recited = VerseKey(2, 254))()
        assertEquals(listOf(255, 255, 254, 254), request.ends())
        assertEquals(
            "a running repeat is remembered as it was chosen",
            RewayahId.WARSH to ("2:254" to "2:254"),
            RepeatedUnits.of(session.repository, VerseKey(2, 255), VerseKey(2, 255)),
        )

        // The recording's verses follow each other every second, so 254 begins after 253 of them.
        val timings = (1..285).map {
            FfiRawAyahTiming(2u, it.toUShort(), ((it - 1) * 1_000L).toULong(), (it * 1_000L).toULong(), 1_000uL)
        }
        val seeks = runBlocking {
            session.repository.audioRepeatStudioStart(
                request.copy(rawTimings = timings, reciterRewayahName = "Warsh A'n Nafi'"),
            ).effects
        }.filterIsInstance<FfiUnifiedAudioEffect.Coordinator>().map { it.effect }.filterIsInstance<FfiAudioEffect.SeekToMs>()
        assertEquals(listOf(253_000uL), seeks.map { it.positionMs })
    }

    @Test
    fun aRunningRepeatInWarshReopensOnTheVersesItWasStartedWith() = withSession { session ->
        val hafs = VerseKey(2, 255) to VerseKey(2, 256)
        RepeatedUnits.keep(session.repository, RepeatedUnits(RewayahId.WARSH, "2:254" to "2:255", hafs.first, hafs.second))
        openRepeat(
            session,
            RewayahId.WARSH,
            currentAyah = 256,
            running = RepeatStudioUiState(isActive = true, surah = 2, fromAyah = 255, toAyah = 256),
        )
        composeRule.onNodeWithText("Al-Baqarah 2:254-255").assertExists()
    }

    /** A Mushaf session of Warsh in al-Baqarah at its own verse 254, which is in Hafs 255. */
    private fun openPlayerRepeat(session: StagedRustSession, playing: FfiMushafPlaybackSnapshot) {
        val recording = runBlocking { session.repository.getReciters() }
            .firstNotNullOf { reciter -> reciter.rewayat.firstOrNull { it.rewayahId == RewayahId.WARSH }?.let { reciter.id to it.id } }
        val track = AudioTrack(
            id = "warsh:2", source = AudioSourceKind.MUSHAF, title = "Al-Baqarah", subtitle = "", artist = "Reciter",
            url = "https://example.com/2.mp3", durationMs = 600_000L, surah = 2, reciterId = recording.first, rewayahId = recording.second,
        )
        composeRule.setContent {
            Shell(session) {
                FullPlayerSheet(
                    state = PlayerUiState(
                        activeSource = AudioSourceKind.MUSHAF,
                        activeChannel = FfiAudioChannel.MUSHAF,
                        currentTrack = track,
                        queue = listOf(track),
                        queueIndex = 0,
                        activeVerseKey = VerseKey(2, 255),
                        timingNumberingMode = FfiTimingNumberingMode.RIWAYAH,
                        isFollowAlongAvailable = true,
                        mushafState = playing,
                    ),
                    actions = PlayerActions(),
                    onDismiss = {},
                )
            }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithContentDescription("Repeat").performTouchInput { longClick() }
        composeRule.waitForIdle()
    }

    private val atWarsh254 = mushafAt(ayah = 254, hafsKeys = listOf("2:255")).copy(currentSurah = 2u)

    @Test
    fun theFullPlayerOpensRepeatOnTheWarshVerseRecited() = withSession { session ->
        openPlayerRepeat(session, atWarsh254)
        composeRule.onNodeWithText("Al-Baqarah 2:254").assertExists()
    }

    @Test
    fun aMushafRangeFromTheSurahBeforeShowsItsPartInThisSurah() = withSession { session ->
        openPlayerRepeat(
            session,
            atWarsh254.copy(rangeStartSurah = 1u, rangeStartAyah = 5u, rangeEndSurah = 2u, rangeEndAyah = 256u),
        )
        // Hafs 256 is Warsh 255.
        composeRule.onNodeWithText("Al-Baqarah 2:1-255").assertExists()
    }

    @Test
    fun repeatInHafsKeepsItsNumbers() = withSession { session ->
        val start = openRepeat(session, RewayahId.HAFS, currentAyah = 285)
        step("Next", row = 1)
        composeRule.onNodeWithText("Al-Baqarah 2:285-286").assertExists()
        composeRule.onAllNodesWithContentDescription("Next")[1].assertIsNotEnabled()
        assertEquals(listOf(285, 286, null, null), start().ends())
    }

    @Test
    fun repeatSaysThatItCountsInHafsWhenTheVersesCannotBeRead() = withSession { session ->
        val unreadable = object : BayaanRepository by session.repository {
            override suspend fun rewayahVerseUnitsForSurah(rewayah: RewayahId, surah: Int): List<FfiVerseUnit> = error("unreadable")
        }
        val start = openRepeat(session, RewayahId.WARSH, seed = RepeatSeed(3, 3, VerseKey(2, 2)), repository = unreadable)
        composeRule.onNodeWithText("Al-Baqarah 2:3 (Hafs)").assertExists()
        assertEquals(listOf(3, 3, null, null), start().ends())
    }
    // @ai-end

    @Test
    fun aMarkOnOnePartOfADividedVerseShowsOnThatPartOnly() = withSession { session ->
        val warshSeventh = runBlocking {
            val unit = session.repository.rewayahVerseUnitsForSurah(RewayahId.WARSH, 1).single { it.key == "1:7" }
            assertEquals("Hafs 1:7 is divided", 3, unit.anchorKey.split(':').size)
            session.repository.addNote(listOf(VerseKey(1, 7)), "note", rewayah = RewayahId.WARSH, anchors = listOf(unit.anchorKey))
            unit
        }
        val source = EngineUnitMarksSource(Dispatchers.Unconfined) { session.nativeEngine.engine }
        composeRule.setContent {
            Shell(session) { Player(session.repository, rewayah = RewayahId.WARSH, unitMarksSource = source) }
        }
        composeRule.waitForIdle()
        val inRow = hasAnyAncestor(hasTestTag("player_verse_${warshSeventh.key}"))
        composeRule.onNodeWithTag("player_quran_list").performScrollToNode(hasTestTag("player_verse_1:7"))
        composeRule.waitForIdle()
        val note = hasContentDescription("Notes")
        assertEquals(1, composeRule.onAllNodes(note, useUnmergedTree = true).fetchSemanticsNodes().size)
        assertEquals(1, composeRule.onAllNodes(note and inRow, useUnmergedTree = true).fetchSemanticsNodes().size)
    }

    @Test
    fun aTapOnAVerseTogglesImmersive() = withSession { session ->
        var taps = 0
        composeRule.setContent {
            Shell(session) { Player(session.repository, onTap = { taps += 1 }) }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_verse_1:2").performClick()
        composeRule.waitForIdle()
        assertEquals(1, taps)
    }

    @Test
    fun translationsAndTransliterationFollowTheReadingAids() = withSession { session ->
        // A new install reads The Clear Quran.
        val translation = runBlocking { session.repository.getVerseTranslation(VerseKey(1, 6), "clear-quran") }.text
        assertTrue(translation.isNotBlank())
        val transliteration = runBlocking { session.repository.getVerseTransliteration(VerseKey(1, 6)) }
        assertTrue(transliteration.isNotBlank())
        var aids by mutableStateOf(english)
        var rewayah by mutableStateOf(RewayahId.HAFS)
        composeRule.setContent {
            Shell(session) { Player(session.repository, readingAids = aids, rewayah = rewayah) }
        }
        fun count(text: String): Int {
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("player_quran_list").performScrollToIndex(5)
            composeRule.waitForIdle()
            return composeRule.onAllNodesWithText(text, substring = true, useUnmergedTree = true).fetchSemanticsNodes().size
        }
        assertEquals(1, count(translation))
        assertEquals(0, count(transliteration))

        aids = PlayerReadingAids(showTranslation = false, showTransliteration = true)
        assertEquals(0, count(translation))
        assertEquals(1, count(transliteration))

        rewayah = RewayahId.WARSH
        assertEquals("the transliteration spells the Hafs reading", 0, count(transliteration))
    }

    @Test
    fun arabicReadersStartWithoutEnglish() {
        assertFalse(PlayerReadingAids.defaultsFor(LanguageCode.AR).showTranslation)
        assertFalse(PlayerReadingAids.defaultsFor(LanguageCode.AR).wbwShowTranslation)
        assertTrue(PlayerReadingAids.defaultsFor(LanguageCode.EN).showTranslation)
    }

    @Test
    fun aLongPressOnAWordOfTheGridOpensThatWord() = withSession { session ->
        runBlocking { session.repository.updateAppSettings(appSettingsPatch().copy(showWbw = true)) }
        var opened: PlayerVerseSelection? = null
        composeRule.setContent {
            Shell(session) { Player(session.repository, surahId = 112, onOpen = { opened = it }) }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("the One", useUnmergedTree = true).assertIsDisplayed()
            .performTouchInput { longClick() }
        composeRule.waitForIdle()
        assertEquals(VerseKey(112, 1) to 4, opened?.let { it.wordVerseKey to it.wordPosition })
    }

    @Test
    fun theBandShowsOnlyWhileTheListFollows() = withSession { session ->
        var locked by mutableStateOf(true)
        composeRule.setContent {
            Shell(session) { Player(session.repository, activeVerse = VerseKey(1, 2), locked = locked) }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_verse_1:2").assertIsSelected()
        composeRule.onNodeWithTag("player_verse_1:1").assertIsNotSelected()
        assertEquals(0, composeRule.onAllNodesWithTag("player_recenter").fetchSemanticsNodes().size)

        locked = false
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_verse_1:2").assertIsNotSelected()
        composeRule.onNodeWithTag("player_recenter").assertIsDisplayed()

        runBlocking { session.repository.updatePreferences { it.copy(followAlongEnabled = false) } }
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.waitForIdle()
        assertEquals(0, composeRule.onAllNodesWithTag("player_recenter").fetchSemanticsNodes().size)
        locked = true
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_verse_1:2").assertIsNotSelected()
    }

    @Test
    fun aDragUnlocksOnlyWhenAVerseIsFollowed() = withSession { session ->
        var active by mutableStateOf<VerseKey?>(null)
        var unlocks = 0
        composeRule.setContent {
            Shell(session) {
                Player(
                    session.repository,
                    surahId = 112,
                    activeVerse = active,
                    isInBasmalaIntro = active == null,
                    onUserScrolled = { unlocks += 1 },
                )
            }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_basmala").assertIsSelected()
        composeRule.onNodeWithTag("player_quran_list").performTouchInput { swipeUp() }
        composeRule.waitForIdle()
        assertEquals(0, unlocks)

        active = VerseKey(112, 1)
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_quran_list").performTouchInput { swipeUp() }
        composeRule.waitForIdle()
        assertEquals(1, unlocks)
    }

    @OptIn(ExperimentalTestApi::class)
    @Test
    fun aFingerUnlocksAlsoAfterAMouseWheelDid() = withSession { session ->
        var locked by mutableStateOf(true)
        var unlocks = 0
        composeRule.setContent {
            Shell(session) {
                Player(
                    session.repository,
                    surahId = 67,
                    activeVerse = VerseKey(67, 3),
                    locked = locked,
                    onUserScrolled = { unlocks += 1; locked = false },
                )
            }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_quran_list").performMouseInput { moveTo(center); scroll(3f) }
        composeRule.waitForIdle()
        assertEquals(1, unlocks)

        locked = true
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_quran_list").performTouchInput { swipeUp() }
        composeRule.waitForIdle()
        assertEquals(2, unlocks)
    }

    @Test
    fun aTapWhileTheTextScrollsToTheNextVerseIsStillATap() = withSession { session ->
        var active by mutableStateOf(VerseKey(67, 3))
        var unlocks = 0
        var taps = 0
        composeRule.setContent {
            Shell(session) {
                Player(
                    session.repository,
                    surahId = 67,
                    activeVerse = active,
                    onUserScrolled = { unlocks += 1 },
                    onTap = { taps += 1 },
                )
            }
        }
        composeRule.waitForIdle()
        composeRule.mainClock.autoAdvance = false
        fun top() = composeRule.onNodeWithTag("player_verse_67:4").fetchSemanticsNode().positionInRoot.y
        val before = top()
        active = VerseKey(67, 4)
        repeat(60) { if (top() == before) composeRule.mainClock.advanceTimeByFrame() }
        assertTrue("the text does not move", top() < before)
        composeRule.onNodeWithTag("player_quran_list").performTouchInput { click(center) }
        composeRule.mainClock.autoAdvance = true
        composeRule.waitForIdle()
        assertEquals(1, taps)
        assertEquals(0, unlocks)
        composeRule.onNodeWithTag("player_verse_67:4").assertIsSelected()
    }

    @Test
    fun theNextSurahStartsAtItsTopAndIsFollowed() = withSession { session ->
        var surahId by mutableStateOf(78)
        var recenters = 0
        composeRule.setContent {
            Shell(session) { Player(session.repository, surahId = surahId, onRecenter = { recenters += 1 }) }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_quran_list").performScrollToIndex(30)
        composeRule.waitForIdle()
        assertEquals(0, composeRule.onAllNodesWithTag("player_quran_surah_header").fetchSemanticsNodes().size)
        val before = recenters

        surahId = 79
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_quran_surah_header").assertIsDisplayed()
        composeRule.onNodeWithTag("player_verse_79:1").assertIsDisplayed()
        assertTrue("a new surah is followed from its start", recenters > before)
    }

    @Test
    fun theRecitedVerseIsOnScreenWhenThePlayerOpens() = withSession { session ->
        composeRule.setContent {
            Shell(session) { Player(session.repository, surahId = 2, activeVerse = VerseKey(2, 100)) }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_verse_2:100").assertIsDisplayed().assertIsSelected()
    }

    @Test
    fun aNoteIsMarkedAndTheUnnumberedBasmalaHasNoActions() = withSession { session ->
        runBlocking { session.repository.saveNote(VerseKey(1, 2), "note") }
        composeRule.setContent {
            Shell(session) { Player(session.repository, rewayah = RewayahId.WARSH) }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_verse_basmala").assertIsDisplayed()
        assertEquals(
            1,
            composeRule.onAllNodesWithContentDescription("Notes", useUnmergedTree = true).fetchSemanticsNodes().size,
        )
        val rows = (1..7).count { composeRule.onAllNodesWithTag("player_verse_1:$it").fetchSemanticsNodes().isNotEmpty() }
        val buttons = composeRule.onAllNodesWithContentDescription("More options", useUnmergedTree = true)
            .fetchSemanticsNodes().size
        assertEquals(rows, buttons)
    }

    @Test
    fun anUnreadableSurahSaysSoAndCanBeRetried() = withSession { session ->
        var broken = true
        val repository = object : BayaanRepository by session.repository {
            override suspend fun getVerseByVersePage(
                script: MushafScript,
                rewayah: RewayahId,
                pageNumber: Int,
                darkMode: Boolean,
                tajweedEnabled: Boolean,
                numbering: NumberingSystem,
            ) = if (broken) {
                null
            } else {
                session.repository.getVerseByVersePage(script, rewayah, pageNumber, darkMode, tajweedEnabled, numbering)
            }
        }
        composeRule.setContent {
            Shell(session) { Player(repository, rewayah = RewayahId.WARSH, trackingUnavailable = true) }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Couldn't load the Warsh verses.").assertIsDisplayed()
        composeRule.onNodeWithText("Verse tracking unavailable").assertIsDisplayed()
        broken = false
        composeRule.onNodeWithTag("player_verses_retry").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_verse_1:1").assertIsDisplayed()
        assertEquals(0, composeRule.onAllNodesWithTag("player_verses_retry").fetchSemanticsNodes().size)
    }
}
