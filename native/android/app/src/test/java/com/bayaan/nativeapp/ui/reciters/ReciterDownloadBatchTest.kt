// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReciterDownloadBatchTest {
    private fun task(id: String, state: DownloadState, done: Long = 0L) = DownloadTaskProjection(
        taskId = id, kind = DownloadKind.SURAH_AUDIO, state = state, bytesDone = done, bytesTotal = 100L,
        attempt = 0, retryAfterMs = null, errorCode = null, errorMessage = null, finalPath = "", updatedAtMs = 0L,
    )

    private val ids = (1..114).map { "surah:r:w:%03d".format(it) }
    private val batch = ReciterDownloadBatch("w", ids)

    private fun tasksWithCompleted(count: Int) = ids.mapIndexed { index, id ->
        id to task(id, if (index < count) DownloadState.COMPLETED else DownloadState.PENDING)
    }.toMap()

    @Test
    fun progressCountsFinishedSurahsAndNeverGoesBack() {
        var previous = 0f
        for (count in 0..114) {
            val progress = batchProgress(tasksWithCompleted(count), batch)
            assertTrue(progress >= previous)
            previous = progress
        }
        assertEquals(1f, previous, 0.0001f)
        assertTrue(batchProgress(tasksWithCompleted(100), batch) >= 0.87f)
    }

    @Test
    fun aFailureDoesNotPullTheProgressBack() {
        val two = ReciterDownloadBatch("w", listOf("a", "b"))
        val running = mapOf(
            "a" to task("a", DownloadState.DOWNLOADING, done = 50L),
            "b" to task("b", DownloadState.PENDING),
        )
        val failed = running + ("a" to task("a", DownloadState.FAILED, done = 50L))
        assertEquals(0.25f, batchProgress(running, two), 0.0001f)
        assertEquals(0.5f, batchProgress(failed, two), 0.0001f)
    }

    @Test
    fun tasksOutsideTheBatchAreIgnored() {
        val one = ReciterDownloadBatch("w", listOf("a"))
        val tasks = mapOf(
            "a" to task("a", DownloadState.DOWNLOADING),
            "other" to task("other", DownloadState.FAILED),
        )
        val summary = batchSummary(tasks, one)
        assertEquals(0, summary.failed)
        assertTrue(summary.isRunning)
        assertFalse(summary.isFinished)
        assertEquals(0f, batchProgress(tasks, one), 0.0001f)
    }

    @Test
    fun summaryCountsDownloadedFailedAndCancelled() {
        val three = ReciterDownloadBatch("w", listOf("a", "b", "c"), unqueued = 1)
        val tasks = mapOf(
            "a" to task("a", DownloadState.COMPLETED),
            "b" to task("b", DownloadState.FAILED),
            "c" to task("c", DownloadState.CANCELLED),
        )
        assertEquals(
            ReciterBatchSummary(downloaded = 1, failed = 2, cancelled = true, isFinished = true, isRunning = false),
            batchSummary(tasks, three),
        )
    }

    @Test
    fun aPausedTaskIsNeitherRunningNorFinished() {
        val summary = batchSummary(mapOf("a" to task("a", DownloadState.PAUSED)), ReciterDownloadBatch("w", listOf("a")))
        assertFalse(summary.isRunning)
        assertFalse(summary.isFinished)
    }

    @Test
    fun aTaskThatIsGoneIsDownloadedOrCancelled() {
        val two = ReciterDownloadBatch("w", listOf("a", "b"))
        val summary = batchSummary(emptyMap(), two, downloadedTaskIds = setOf("a"))
        assertEquals(1, summary.downloaded)
        assertTrue(summary.cancelled)
        assertTrue(summary.isFinished)
    }

    @Test
    fun aSavedBatchReadsBackAsItWas() {
        val saved = ReciterDownloadBatch("w", ids, cancelled = true, unqueued = 2, joined = setOf(ids.first()))
        assertEquals(saved, ReciterDownloadBatch.decode(saved.encode()))
        assertNull(ReciterDownloadBatch.decode("broken"))
    }
}
