// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import android.content.Context
import android.net.Uri
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.core.app.ActivityOptionsCompat
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadCategory
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.uploads.UserUpload
import com.bayaan.nativeapp.ui.uploads.userRecitationsDir
import java.io.File
import kotlinx.coroutines.Dispatchers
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
import org.robolectric.shadows.ShadowToast

/** Reciter page behaviour against the live Rust engine: links, saved rewayah and uploads. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class ReciterDetailBehaviorTest {
    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private class RecordingBridge(
        private val delegate: InMemoryPlayerBridge = InMemoryPlayerBridge(),
    ) : PlayerBridge by delegate {
        val commands = mutableListOf<AudioCommand>()

        override fun dispatch(command: AudioCommand) {
            commands += command
            delegate.dispatch(command)
        }

        inline fun <reified T : AudioCommand> sent(): List<T> = commands.filterIsInstance<T>()
    }

    private class Env(
        val session: StagedRustSession,
        val i18n: BayaanLocalizationController,
        val fonts: LocaleFontProvider,
    ) {
        val engine: BayaanEngine get() = session.nativeEngine.engine
        val strings: BayaanStrings get() = i18n.strings.value
    }

    private val context: Context get() = ApplicationProvider.getApplicationContext()

    private fun withEnv(name: String, block: Env.() -> Unit) {
        MushafFontLoader.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(name),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            session.nativeEngine.engine.setPreference("reciterProfileViewMode", "list", 1_000L)
            Env(
                session = session,
                i18n = BayaanLocalizationController(
                    rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                    initialLanguage = LanguageCode.EN,
                ),
                fonts = LocaleFontProvider(
                    fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                    assetManager = context.assets,
                ),
            ).block()
        }
    }

    @Composable
    private fun Env.Shell(content: @Composable () -> Unit) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            LocalReciterSyncImageLoad provides true,
        ) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fonts) {
                BayaanTheme(
                    readingTheme = catalog.byId("default") ?: catalog.defaultLight,
                    language = LanguageCode.EN,
                    themeCatalog = catalog,
                    content = content,
                )
            }
        }
    }

    @Composable
    private fun Env.Page(
        reciter: FfiCatalogReciter,
        bridge: PlayerBridge,
        surah: Int? = null,
        rewayat: String? = null,
        startSeconds: Int? = null,
    ) {
        ReciterDetailScreen(
            repository = session.repository,
            playerBridge = bridge,
            reciterId = reciter.id,
            onBack = {},
            initialRewayatId = rewayat,
            initialSurahId = surah,
            initialStartSeconds = startSeconds,
            engine = engine,
        )
    }

    private fun waitForText(text: String) = composeRule.waitUntil(timeoutMillis = 10_000L) {
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()
    }

    private fun waitFor(condition: () -> Boolean) = composeRule.waitUntil(timeoutMillis = 10_000L) {
        composeRule.waitForIdle()
        condition()
    }

    private fun Env.reciters(): List<FfiCatalogReciter> = engine.listRecitersSortedByName(false)

    private fun Env.reciterWithTwoStreams(): Pair<FfiCatalogReciter, List<FfiCatalogRewayahStream>> =
        reciters().firstNotNullOf { rec ->
            val streams = engine.sortReciterRewayatForProfile(rec.id)
            (rec to streams).takeIf { streams.size >= 2 && streams.all { it.surahList.isNotEmpty() } }
        }

    private fun Env.seedUpload(
        reciter: FfiCatalogReciter,
        id: String,
        title: String,
        surah: Int? = null,
        startVerse: Int? = null,
        rewayah: String? = null,
    ): File {
        val file = File(userRecitationsDir(context.filesDir).apply { mkdirs() }, "$id.mp3")
        file.writeBytes(ByteArray(64) { 1 })
        engine.upsertUserUpload(
            FfiUserUpload(
                id = id,
                localPath = file.name,
                originalFilename = file.name,
                title = title,
                reciterId = reciter.id,
                customReciterId = null,
                surahNumber = surah?.toUShort(),
                startVerse = startVerse?.toUShort(),
                endVerse = null,
                durationMs = 95_000uL,
                uploadType = if (surah != null) FfiUserUploadType.SURAH else FfiUserUploadType.OTHER,
                category = if (surah != null) null else FfiUserUploadCategory.OTHER,
                rewayah = rewayah,
                style = null,
                recordingType = null,
                isPersonal = true,
                createdAtMs = 1_000L,
                updatedAtMs = 1_000L,
            ),
        )
        return file
    }

    private fun Env.openUploadsTab() {
        val label = strings.get("player:reciterProfile.myUploads")
        waitForText(label)
        composeRule.onNodeWithText(label).performClick()
        waitForText(strings.get("player:uploads.addRecitation"))
    }

    private fun track(id: String) =
        AudioTrack(id = id, source = AudioSourceKind.MAIN, title = id, subtitle = "", artist = "", url = id)

    // ── Saved rewayah ────────────────────────────────────────────────────────

    private fun Env.assertSecondStreamPlays() {
        val (reciter, streams) = reciterWithTwoStreams()
        val bridge = RecordingBridge()
        composeRule.setContent { Shell { Page(reciter, bridge) } }
        val playAll = strings.get("player:reciterProfile.playAll")
        waitForText(playAll)
        composeRule.onNodeWithText(playAll).performClick()
        waitFor { bridge.sent<AudioCommand.LoadQueue>().isNotEmpty() }
        assertEquals(streams[1].id, bridge.sent<AudioCommand.LoadQueue>().first().tracks.first().rewayahId)
    }

    @Test
    fun rewayahMigratedFromReactNativeIsTheOpenTab() = withEnv("rewayah_migrated") {
        val (reciter, streams) = reciterWithTwoStreams()
        engine.setPreference("reciterPreferences:${reciter.id}", streams[1].id, 1_000L)
        assertSecondStreamPlays()
    }

    @Test
    fun rewayahSavedByAnEarlierNativeBuildWinsAndMovesToTheCanonicalKey() = withEnv("rewayah_legacy") {
        val (reciter, streams) = reciterWithTwoStreams()
        engine.setPreference("reciterPreferences:${reciter.id}", streams[0].id, 1_000L)
        engine.setPreference("reciter_pref:${reciter.id}", streams[1].id, 2_000L)
        assertSecondStreamPlays()
        assertEquals(streams[1].id, engine.getPreference("reciterPreferences:${reciter.id}"))
        assertNull(engine.getPreference("reciter_pref:${reciter.id}"))
    }

    // ── Recitation links ─────────────────────────────────────────────────────

    @Test
    fun returningToALinkedReciterPageDoesNotRestartPlayback() = withEnv("link_return") {
        val reciter = reciters().first { r -> r.rewayat.any { s -> s.surahList.any { it.toInt() == 1 } } }
        val bridge = RecordingBridge()
        var visible by mutableStateOf(true)
        composeRule.setContent {
            Shell {
                val holder = rememberSaveableStateHolder()
                if (visible) {
                    holder.SaveableStateProvider("reciter") { Page(reciter, bridge, surah = 1, startSeconds = 42) }
                }
            }
        }
        waitFor { bridge.sent<AudioCommand.SeekTo>().isNotEmpty() }

        val playAll = strings.get("player:reciterProfile.playAll")
        visible = false
        waitFor { composeRule.onAllNodesWithText(playAll).fetchSemanticsNodes().isEmpty() }
        visible = true
        waitForText(playAll)
        Thread.sleep(500L)
        composeRule.waitForIdle()

        assertEquals(1, bridge.sent<AudioCommand.LoadQueue>().size)
        assertEquals(1, bridge.sent<AudioCommand.SeekTo>().size)
    }

    @Test
    fun linkToASurahTheRewayahLacksPlaysNothing() = withEnv("link_missing") {
        val (reciter, stream, missing) = reciters().firstNotNullOf { rec ->
            rec.rewayat.firstNotNullOfOrNull { s ->
                val have = s.surahList.map { it.toInt() }.toSet()
                (1..114).firstOrNull { it !in have }?.let { Triple(rec, s, it) }
            }
        }
        val bridge = RecordingBridge()
        composeRule.setContent {
            Shell { Page(reciter, bridge, surah = missing, rewayat = stream.id, startSeconds = 42) }
        }
        waitForText(strings.get("player:reciterProfile.playAll"))
        Thread.sleep(500L)
        composeRule.waitForIdle()
        assertTrue(bridge.commands.isEmpty())
    }

    // ── Uploads ──────────────────────────────────────────────────────────────

    @Test
    fun deletingAnUploadAsksFirstThenRemovesRowFileAndQueueEntry() = withEnv("upload_delete") {
        val reciter = reciters().first { it.rewayat.isNotEmpty() }
        val file = seedUpload(reciter, "del-1", "Delete Me")
        val queue = listOf(track("a"), track(UserUpload.trackIdFor("del-1")), track("b"))
        val bridge = RecordingBridge(
            InMemoryPlayerBridge(
                PlayerUiState(
                    activeSource = AudioSourceKind.MAIN,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = queue[0],
                    queue = queue,
                ),
            ),
        )
        composeRule.setContent { Shell { Page(reciter, bridge) } }
        openUploadsTab()

        val delete = strings.get("common:actions.delete")
        val dialogTitle = strings.get("sheets:uploads.deleteTitle")
        fun openDialog() {
            waitForText("Delete Me")
            composeRule.onNodeWithText("Delete Me").performTouchInput { longClick() }
            waitForText(delete)
            composeRule.onNodeWithText(delete).performClick()
            waitForText(dialogTitle)
        }

        openDialog()
        assertTrue(file.exists())
        composeRule.onNodeWithText(strings.get("common:actions.cancel")).performClick()
        waitFor { composeRule.onAllNodesWithText(dialogTitle).fetchSemanticsNodes().isEmpty() }
        assertEquals(1, engine.listUserUploadsByReciter(reciter.id).size)
        assertTrue(file.exists())
        assertTrue(bridge.commands.isEmpty())

        openDialog()
        composeRule.onNodeWithText(delete).performClick()
        waitFor { engine.listUserUploadsByReciter(reciter.id).isEmpty() && !file.exists() }
        // @ai-start
        waitFor { bridge.commands.isNotEmpty() }
        assertEquals(listOf<AudioCommand>(AudioCommand.RemoveUploadsFromQueue(setOf("del-1"))), bridge.commands)
        assertEquals(listOf("a", "b"), bridge.uiState.value.queue.map { it.id })
        // The page reloads its uploads last; the engine must stay open until then.
        waitFor { composeRule.onAllNodesWithText("Delete Me").fetchSemanticsNodes().isEmpty() }
        // @ai-end
        waitFor { composeRule.onAllNodesWithText("Delete Me").fetchSemanticsNodes().isEmpty() }
    }

    @Test
    fun deletingFromTheEditSheetAsksFirst() = withEnv("upload_delete_sheet") {
        val reciter = reciters().first { it.rewayat.isNotEmpty() }
        val file = seedUpload(reciter, "del-2", "Edit Me")
        composeRule.setContent { Shell { Page(reciter, RecordingBridge()) } }
        openUploadsTab()
        waitForText("Edit Me")
        composeRule.onNodeWithText("Edit Me").performTouchInput { longClick() }
        val edit = strings.get("player:uploadPlaceholder.editDetails")
        waitForText(edit)
        composeRule.onNodeWithText(edit).performClick()
        val deleteTitle = strings.get("sheets:uploads.deleteTitle")
        waitForText(deleteTitle)
        composeRule.onNodeWithText(deleteTitle).performScrollTo().performClick()
        waitForText(strings.format("sheets:uploads.deleteMessage", mapOf("title" to "Edit Me")))
        assertTrue(file.exists())
        assertEquals(1, engine.listUserUploadsByReciter(reciter.id).size)
    }

    private fun registryReturning(result: Uri?) = object : ActivityResultRegistryOwner {
        override val activityResultRegistry = object : ActivityResultRegistry() {
            override fun <I, O> onLaunch(
                requestCode: Int,
                contract: ActivityResultContract<I, O>,
                input: I,
                options: ActivityOptionsCompat?,
            ) {
                @Suppress("UNCHECKED_CAST")
                dispatchResult(requestCode, result as O)
            }
        }
    }

    private fun Env.tapAddRecitation(reciter: FfiCatalogReciter, result: Uri?) {
        composeRule.setContent {
            CompositionLocalProvider(LocalActivityResultRegistryOwner provides registryReturning(result)) {
                Shell { Page(reciter, RecordingBridge()) }
            }
        }
        openUploadsTab()
        composeRule.onNodeWithText(strings.get("player:uploads.addRecitation")).performClick()
    }

    @Test
    fun addRecitationImportsForThisReciterAndOpensTheOrganizeSheet() = withEnv("upload_import") {
        val reciter = reciters().first { it.rewayat.isNotEmpty() }
        val source = File(tempFolder.newFolder("picked"), "picked.mp3").apply { writeBytes(ByteArray(64) { 1 }) }
        tapAddRecitation(reciter, Uri.fromFile(source))
        waitFor { engine.listUserUploadsByReciter(reciter.id).size == 1 }
        waitForText(strings.get("common:actions.save"))
        assertEquals(source.name, engine.listUserUploadsByReciter(reciter.id).single().originalFilename)
    }

    @Test
    fun aFileThatIsNotAudioIsNotImportedAndTheButtonWorksAgain() = withEnv("upload_import_invalid") {
        val reciter = reciters().first { it.rewayat.isNotEmpty() }
        val source = File(tempFolder.newFolder("picked"), "notes.txt").apply { writeText("x") }
        ShadowToast.reset()
        tapAddRecitation(reciter, Uri.fromFile(source))
        waitFor { ShadowToast.shownToastCount() == 1 }
        composeRule.onNodeWithText(strings.get("player:uploads.addRecitation")).performClick()
        waitFor { ShadowToast.shownToastCount() == 2 }
        assertTrue(engine.listUserUploads().isEmpty())
    }

    @Test
    fun cancellingThePickerImportsNothing() = withEnv("upload_import_cancel") {
        val reciter = reciters().first { it.rewayat.isNotEmpty() }
        tapAddRecitation(reciter, null)
        composeRule.waitForIdle()
        assertTrue(engine.listUserUploads().isEmpty())
        assertTrue(composeRule.onAllNodesWithText(strings.get("common:actions.save")).fetchSemanticsNodes().isEmpty())
    }

    @Test
    fun playingAnUploadKeepsItsRewayah() = withEnv("upload_play") {
        val reciter = reciters().first { it.rewayat.isNotEmpty() }
        val stream = reciter.rewayat.first()
        seedUpload(reciter, "play-1", "Tagged", surah = 1, startVerse = 3, rewayah = stream.rawName)
        val bridge = RecordingBridge()
        composeRule.setContent { Shell { Page(reciter, bridge) } }
        openUploadsTab()
        composeRule.onNodeWithText("1. ", substring = true).performClick()
        waitFor { bridge.sent<AudioCommand.LoadQueue>().isNotEmpty() }

        val played = bridge.sent<AudioCommand.LoadQueue>().single().tracks.single()
        assertEquals(UserUpload.trackIdFor("play-1"), played.id)
        assertEquals(stream.id, played.rewayahId)
        assertEquals(reciter.id, played.reciterId)
        // @ai-start
        // The tagged verse range is not the verse being played (`utils/track.ts`).
        assertNull(played.ayah)
        // @ai-end
        assertTrue(File(played.localPath!!).isFile)
    }

    @Test
    fun uploadStartedElsewhereIsMarkedAsPlaying() = withEnv("upload_current") {
        val reciter = reciters().first { it.rewayat.isNotEmpty() }
        seedUpload(reciter, "cur-1", "Playing One")
        seedUpload(reciter, "cur-2", "Other One")
        val current = track(UserUpload.trackIdFor("cur-1"))
        val bridge = RecordingBridge(
            InMemoryPlayerBridge(
                PlayerUiState(
                    activeSource = AudioSourceKind.MAIN,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = current,
                    queue = listOf(current),
                ),
            ),
        )
        composeRule.setContent { Shell { Page(reciter, bridge) } }
        openUploadsTab()
        waitForText("Playing One")
        // @ai-start
        // The playing row shows the bars in place of its options icon; both buttons keep their name.
        val options = composeRule.onAllNodesWithContentDescription(strings.get("home:surahItem.moreOptions"))
        assertFalse(composeRule.onAllNodesWithText("Other One").fetchSemanticsNodes().isEmpty())
        assertEquals(2, options.fetchSemanticsNodes().size)
        val bars = composeRule.onAllNodesWithTag("upload_now_playing", useUnmergedTree = true)
        assertEquals(1, bars.fetchSemanticsNodes().size)
        // @ai-end
    }
}
