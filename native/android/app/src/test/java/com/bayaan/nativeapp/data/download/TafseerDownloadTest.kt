// @ai-generated
package com.bayaan.nativeapp.data.download

import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.models.DownloadCommitAction
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadSpec
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.core.BayaanDownloadsBridge
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.ui.settings.DownloadState as UiDownloadState
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Paged tafseer chapters, whole-edition imports, and the repair of first-page-only chapters. */
@OptIn(ExperimentalCoroutinesApi::class)
class TafseerDownloadTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private lateinit var server: MockWebServer

    @Before
    fun setUp() {
        server = MockWebServer()
        server.start()
    }

    @After
    fun tearDown() {
        server.shutdown()
    }

    private class RecordingScheduler : DownloadWorkScheduler {
        val enqueued = CopyOnWriteArrayList<DownloadSpec>()

        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) {
            enqueued += spec
        }

        override fun cancel(taskId: String) = Unit
    }

    private fun page(surah: Int, ayat: IntRange, nextPage: Int?): String {
        val verses = ayat.joinToString(",") { ayah ->
            """{"verse_key":"$surah:$ayah","text":"<p>commentary $surah:$ayah</p>"}"""
        }
        return """{"tafsirs":[$verses],"pagination":{"per_page":10,"next_page":$nextPage}}"""
    }

    private fun TestScope.executor(
        engine: UniFfiBayaanNativeEngine,
        docsDir: File,
        scheduler: DownloadWorkScheduler = RecordingScheduler(),
        onFileCommitted: (DownloadSpec) -> Unit = {},
    ): BayaanDownloadExecutor {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        return BayaanDownloadExecutor(
            engineProvider = { engine.engine },
            documentsDir = docsDir,
            cachesDir = docsDir,
            scheduler = scheduler,
            okHttpClient = OkHttpClient(),
            onFileCommitted = { spec, _ -> onFileCommitted(spec) },
            ioDispatcher = dispatcher,
            scope = CoroutineScope(SupervisorJob() + dispatcher),
        )
    }

    private fun UniFfiBayaanNativeEngine.chapterSpec(surah: Int, docsDir: File): DownloadSpec =
        engine.downloadPlanTafseerChapter(EDITION, surah.toUShort(), docsDir.absolutePath).specs.first()

    private fun UniFfiBayaanNativeEngine.installState(): FfiEditionInstallState =
        engine.listTafseerCatalog(null).first { it.identifier == EDITION }.installState

    private fun UniFfiBayaanNativeEngine.commentary(surah: Int, ayah: Int): String? =
        engine.getVerseTafaseer(surah.toUShort(), ayah.toUShort(), listOf(EDITION))
            .firstOrNull()?.plainText

    /** An edition counts as installed once every chapter was imported. */
    private fun UniFfiBayaanNativeEngine.installEdition() {
        for (surah in 1..TOTAL_SURAHS) {
            engine.importTafseerChapterPagesJson(EDITION, surah.toUShort(), listOf(page(surah, 1..3, null)))
        }
    }

    private fun chapterFile(docsDir: File, surah: Int): File =
        File(docsDir, "downloads/tafseer/$EDITION/%03d.json".format(surah))

    @Test
    fun everyPageOfAChapterIsStoredAndTheFileIsRemovedAfterTheImport() = runTest {
        val docsDir = tempFolder.newFolder("paged")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            engine.installEdition()
            val committed = CopyOnWriteArrayList<String>()
            val executor = executor(engine, docsDir, onFileCommitted = { committed += it.taskId })
            server.enqueue(MockResponse().setBody(page(2, 1..10, nextPage = 2)))
            server.enqueue(MockResponse().setBody(page(2, 11..20, nextPage = 3)))
            server.enqueue(MockResponse().setBody(page(2, 21..25, nextPage = null)))
            val spec = engine.chapterSpec(2, docsDir).copy(
                url = server.url("/tafsirs/$EDITION/by_chapter/2?page=1").toString(),
            )

            val action = executor.executeSpecDirectly(spec)

            assertTrue("Got $action", action is DownloadCommitAction.CommitAtomicRename)
            assertEquals(
                listOf("1", "2", "3"),
                List(3) { server.takeRequest().requestUrl?.queryParameter("page") },
            )
            assertTrue(engine.commentary(2, 5).orEmpty().contains("commentary 2:5"))
            assertTrue(engine.commentary(2, 25).orEmpty().contains("commentary 2:25"))
            assertEquals(DownloadState.COMPLETED, executor.tasks.value[spec.taskId]?.state)
            assertEquals(listOf(spec.taskId), committed.toList())
            assertFalse(File(spec.finalPath).exists())
            assertFalse(File(spec.partPath).exists())
            executor.close()
        }
    }

    @Test
    fun aFailedLaterPageImportsNothing() = runTest {
        val docsDir = tempFolder.newFolder("page_error")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            engine.engine.importTafseerChapterPagesJson(EDITION, 1u, listOf(page(1, 1..7, null)))
            val executor = executor(engine, docsDir)
            server.enqueue(MockResponse().setBody(page(2, 1..10, nextPage = 2)))
            server.enqueue(MockResponse().setResponseCode(404))
            val spec = engine.chapterSpec(2, docsDir).copy(
                url = server.url("/tafsirs/$EDITION/by_chapter/2?page=1").toString(),
            )

            executor.executeSpecDirectly(spec)

            assertEquals(DownloadState.FAILED, executor.tasks.value[spec.taskId]?.state)
            assertEquals(null, engine.commentary(2, 5))
            executor.close()
        }
    }

    @Test
    fun anEditionIsInstalledOnlyWithItsLastChapter() = runTest {
        val docsDir = tempFolder.newFolder("edition")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val scheduler = RecordingScheduler()
            val executor = executor(engine, docsDir, scheduler)
            server.enqueue(MockResponse().setBody(page(1, 1..7, nextPage = null)))
            val first = engine.chapterSpec(1, docsDir).copy(url = server.url("/1?page=1").toString())
            executor.executeSpecDirectly(first)

            assertEquals(FfiEditionInstallState.AVAILABLE, engine.installState())
            assertTrue(chapterFile(docsDir, 1).isFile)

            executor.enqueueTafseerEdition(EDITION)
            assertEquals(TOTAL_SURAHS - 1, scheduler.enqueued.size)
            assertFalse(scheduler.enqueued.any { it.taskId == first.taskId })

            for (surah in 2 until TOTAL_SURAHS) {
                TafseerChapterPages.write(chapterFile(docsDir, surah), listOf(page(surah, 1..3, null)))
            }
            server.enqueue(MockResponse().setBody(page(TOTAL_SURAHS, 1..6, nextPage = null)))
            val last = engine.chapterSpec(TOTAL_SURAHS, docsDir)
                .copy(url = server.url("/114?page=1").toString())
            executor.executeSpecDirectly(last)

            assertEquals(FfiEditionInstallState.INSTALLED, engine.installState())
            assertTrue(engine.commentary(1, 7).orEmpty().contains("commentary 1:7"))
            assertTrue(engine.commentary(50, 3).orEmpty().contains("commentary 50:3"))
            assertFalse(chapterFile(docsDir, 1).parentFile!!.exists())
            executor.close()
        }
    }

    @Test
    fun repairDownloadsFirstPageOnlyAndMissingChaptersAgain() = runTest {
        val docsDir = tempFolder.newFolder("repair")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            chapterFile(docsDir, 1).parentFile!!.mkdirs()
            for (surah in 1 until TOTAL_SURAHS) {
                val body = page(surah, 1..3, nextPage = if (surah == 2) 2 else null)
                chapterFile(docsDir, surah).writeText(body)
            }
            engine.installEdition()
            val scheduler = RecordingScheduler()
            val executor = executor(engine, docsDir, scheduler)

            executor.repairStoredEditions()

            assertEquals(
                listOf(2, TOTAL_SURAHS).map { engine.chapterSpec(it, docsDir).taskId },
                scheduler.enqueued.map { it.taskId },
            )

            server.enqueue(MockResponse().setBody(page(2, 1..10, nextPage = null)))
            executor.executeSpecDirectly(
                engine.chapterSpec(2, docsDir).copy(url = server.url("/2?page=1").toString()),
            )
            server.enqueue(MockResponse().setResponseCode(404))
            executor.executeSpecDirectly(
                engine.chapterSpec(TOTAL_SURAHS, docsDir).copy(url = server.url("/114?page=1").toString()),
            )
            scheduler.enqueued.clear()

            executor.repairStoredEditions()

            assertEquals(
                "Only the chapter that is still missing is downloaded again",
                listOf(engine.chapterSpec(TOTAL_SURAHS, docsDir).taskId),
                scheduler.enqueued.map { it.taskId },
            )

            server.enqueue(MockResponse().setBody(page(TOTAL_SURAHS, 1..6, nextPage = null)))
            executor.executeSpecDirectly(
                engine.chapterSpec(TOTAL_SURAHS, docsDir).copy(url = server.url("/114?page=1").toString()),
            )
            scheduler.enqueued.clear()

            executor.repairStoredEditions()

            assertTrue("A finished repair does not start again", scheduler.enqueued.isEmpty())
            assertFalse(chapterFile(docsDir, 1).parentFile!!.exists())
            executor.close()
        }
    }

    @Test
    fun chaptersLeftByAnInterruptedEditionImportAreImportedWithTheNextOne() = runTest {
        val docsDir = tempFolder.newFolder("interrupted_import")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            engine.installEdition()
            chapterFile(docsDir, 50).parentFile!!.mkdirs()
            TafseerChapterPages.write(chapterFile(docsDir, 50), listOf(page(50, 1..3, null)))
            val executor = executor(engine, docsDir)
            server.enqueue(MockResponse().setBody(page(TOTAL_SURAHS, 1..6, nextPage = null)))

            executor.executeSpecDirectly(
                engine.chapterSpec(TOTAL_SURAHS, docsDir).copy(url = server.url("/114?page=1").toString()),
            )

            assertTrue(engine.commentary(50, 3).orEmpty().contains("commentary 50:3"))
            assertTrue(engine.commentary(TOTAL_SURAHS, 6).orEmpty().contains("commentary 114:6"))
            assertFalse(chapterFile(docsDir, 50).exists())
            executor.close()
        }
    }

    @Test
    fun repairRemovesFilesOfCompleteAndDeletedEditions() = runTest {
        val docsDir = tempFolder.newFolder("repair_files")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            chapterFile(docsDir, 1).parentFile!!.mkdirs()
            chapterFile(docsDir, 1).writeText(page(1, 1..7, nextPage = null))
            val translation = File(docsDir, "downloads/translations/en.sahih.json").apply {
                parentFile!!.mkdirs()
                writeText("{}")
            }
            val scheduler = RecordingScheduler()
            val executor = executor(engine, docsDir, scheduler)

            executor.repairStoredEditions()

            assertFalse(chapterFile(docsDir, 1).exists())
            assertFalse(translation.exists())
            assertTrue(scheduler.enqueued.isEmpty())
            executor.close()
        }
    }

    @Test
    fun removingAnEditionRemovesItsFiles() = runTest {
        val docsDir = tempFolder.newFolder("remove")
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            chapterFile(docsDir, 1).parentFile!!.mkdirs()
            TafseerChapterPages.write(chapterFile(docsDir, 1), listOf(page(1, 1..7, null)))
            val executor = executor(engine, docsDir)
            val bridge = BayaanDownloadsBridge(
                downloadExecutor = executor,
                nativeEngine = engine,
                scope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(testScheduler)),
            )

            bridge.removeEdition(EDITION)

            assertFalse(chapterFile(docsDir, 1).parentFile!!.exists())
            bridge.close()
            executor.close()
        }
    }

    @Test
    fun groupCountsChaptersOfAnEarlierProcessAsCompleted() {
        fun chapter(surah: Int, state: DownloadState) = DownloadTaskProjection(
            taskId = "tafseer:$EDITION:%03d".format(surah),
            kind = DownloadKind.TAFSEER_CHAPTER,
            state = state,
            bytesDone = 100L,
            bytesTotal = 100L,
            attempt = 1,
            retryAfterMs = null,
            errorCode = null,
            errorMessage = null,
            finalPath = "",
            updatedAtMs = surah.toLong(),
        )
        fun group(vararg chapters: DownloadTaskProjection) =
            BayaanDownloadsBridge.buildUiTasks(chapters.associateBy { it.taskId }).single()

        val done = group(chapter(113, DownloadState.COMPLETED), chapter(114, DownloadState.COMPLETED))
        assertEquals(UiDownloadState.COMPLETED, done.state)
        assertEquals("114/114", done.subtitle)

        val running = group(chapter(113, DownloadState.COMPLETED), chapter(114, DownloadState.DOWNLOADING))
        assertEquals(UiDownloadState.RUNNING, running.state)
        assertEquals("113/114", running.subtitle)
    }

    private companion object {
        /** A downloadable (not bundled) edition of the static catalog. */
        const val EDITION = "15"
    }
}
