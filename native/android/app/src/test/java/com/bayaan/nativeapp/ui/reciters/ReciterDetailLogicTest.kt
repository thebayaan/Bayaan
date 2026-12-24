// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadType
import com.bayaan.core.models.RecitationStyle
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RevelationPlace
import com.bayaan.nativeapp.core.model.SurahMeta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReciterDetailLogicTest {
    private fun stream(
        id: String,
        surahs: List<Int>,
        rawName: String = "Hafs A'n Assem",
        rawStyle: String = "murattal",
    ) = FfiCatalogRewayahStream(
        id = id,
        reciterId = "rec",
        rawName = rawName,
        slug = "slug-$id",
        displayName = rawName,
        mushafRewayah = null,
        rawStyle = rawStyle,
        style = RecitationStyle.UNKNOWN,
        serverUrl = "https://example.com",
        surahTotal = surahs.size.toUShort(),
        surahList = surahs.map { it.toUShort() },
        sourceType = null,
        mp3quranReadId = null,
        qdcReciterId = null,
        hasTimestamps = false,
        timestampsSurahList = emptyList(),
    )

    private val a = stream("a", listOf(1))
    private val b = stream("b", listOf(1, 2), rawName = "Warsh A'n Nafi'")
    private val c = stream("c", listOf(1, 2), rawName = "Warsh A'n Nafi'", rawStyle = "mujawwad")
    private val catalogue = listOf(a, b, c)

    private fun upload(rewayah: String?, style: String?) = FfiUserUpload(
        id = "u", localPath = "u.mp3", originalFilename = "u.mp3", title = null, reciterId = "rec",
        customReciterId = null, surahNumber = null, startVerse = null, endVerse = null, durationMs = null,
        uploadType = null, category = null, rewayah = rewayah, style = style, recordingType = null,
        isPersonal = true, createdAtMs = 1L, updatedAtMs = 1L,
    )

    @Test
    fun linkedStreamHonoursTheNamedRewayahAndNeverSwapsIt() {
        assertEquals(c, resolveLinkedStream(catalogue, "c", 2))
        assertEquals(c, resolveLinkedStream(catalogue, "SLUG-C", 2))
        assertNull(resolveLinkedStream(catalogue, "a", 2))
    }

    @Test
    fun linkedStreamWithoutAKnownRewayahIsTheFirstCatalogueStreamWithTheSurah() {
        assertEquals(a, resolveLinkedStream(catalogue, null, 1))
        assertEquals(b, resolveLinkedStream(catalogue, null, 2))
        assertEquals(b, resolveLinkedStream(catalogue, "unknown", 2))
        assertNull(resolveLinkedStream(catalogue, null, 3))
        assertNull(resolveLinkedStream(emptyList(), null, 1))
    }

    @Test
    fun initialTabShowsTheStreamTheLinkPlays() {
        val sorted = listOf(c, b, a)
        fun tab(rewayat: String?, surah: Int?, saved: String?) =
            computeInitialTabIndex(sorted, catalogue, rewayat, surah, saved)
        assertEquals(2, tab(null, 2, "a"))
        assertEquals(3, tab("a", 2, "c"))
        assertEquals(3, tab(null, null, "a"))
        assertEquals(3, tab(null, 3, "a"))
        assertEquals(1, tab(null, null, "gone"))
        assertEquals(1, tab(null, null, null))
        assertEquals(0, computeInitialTabIndex(emptyList(), emptyList(), null, 1, null))
    }

    @Test
    fun uploadRewayahResolvesToTheMatchingStreamOrTheRawName() {
        assertEquals("b", resolveUploadRewayahId(upload("Warsh A'n Nafi'", null), catalogue))
        assertEquals("c", resolveUploadRewayahId(upload("Warsh A'n Nafi'", "Mujawwad"), catalogue))
        assertEquals("Qalun", resolveUploadRewayahId(upload("Qalun", null), catalogue))
        assertNull(resolveUploadRewayahId(upload(" ", null), catalogue))
        assertNull(resolveUploadRewayahId(upload(null, null), catalogue))
    }

    @Test
    fun linkedStreamWithoutASurahListHasEverySurah() {
        val all = stream("all", emptyList())
        assertEquals(all, resolveLinkedStream(listOf(a, all), "all", 2))
        assertEquals(all, resolveLinkedStream(listOf(a, all), null, 2))
        assertEquals(1, computeInitialTabIndex(listOf(all, a), listOf(a, all), null, 2, "a"))
    }

    @Test
    fun uploadTitleIsTheSurahForASurahRecordingAndTheTitleOtherwise() {
        val surah = SurahMeta(
            id = 1, name = "Al-Fatihah", nameArabic = "", translatedNameEnglish = "",
            revelationPlace = RevelationPlace.MAKKAH, revelationOrder = 5, bismillahPre = true,
            versesCount = 7, startPage = 1, endPage = 1,
        )
        val tagged = upload(null, null).copy(surahNumber = 1u.toUShort(), title = "Old title")
        assertEquals("Al-Fatihah", uploadDisplayTitle(tagged.copy(uploadType = FfiUserUploadType.SURAH), surah, false))
        assertEquals("Old title", uploadDisplayTitle(tagged.copy(uploadType = FfiUserUploadType.OTHER), surah, false))
        assertEquals("u", uploadDisplayTitle(upload(null, null), null, false))
    }

    private fun track(id: String, source: AudioSourceKind = AudioSourceKind.MAIN) =
        AudioTrack(id = id, source = source, title = id, subtitle = "", artist = "", url = id)

    /** Handles the commands of one burst in reverse, as nothing guarantees their order. */
    private class ReorderingBridge(
        private val scope: CoroutineScope,
        private val delegate: InMemoryPlayerBridge,
    ) : PlayerBridge by delegate {
        val commands = mutableListOf<AudioCommand>()
        private val pending = ArrayDeque<AudioCommand>()

        override fun dispatch(command: AudioCommand) {
            commands += command
            pending.addFirst(command)
            scope.launch {
                delay(10L)
                pending.removeFirstOrNull()?.let(delegate::dispatch)
            }
        }
    }

    private fun removeUpload(ids: List<String>, index: Int, source: AudioSourceKind) = runBlocking {
        val queue = ids.map { track(it, source) }
        val bridge = ReorderingBridge(
            this,
            InMemoryPlayerBridge(
                PlayerUiState(
                    activeSource = source,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = queue[index],
                    queue = queue,
                    queueIndex = index,
                ),
            ),
        )
        removeUploadFromQueue(bridge, "u")
        bridge.uiState.value.queue.map { it.id } to bridge.commands.toList()
    }

    @Test
    fun removingAnUploadTakesOutEveryCopyAndNothingElse() {
        val (left, _) = removeUpload(
            listOf("a", "upload-u", "upload-u2", "upload:u", "b", "upload-u"), 1, AudioSourceKind.MAIN,
        )
        assertEquals(listOf("a", "upload-u2", "b"), left)
    }

    @Test
    fun removingTheOnlyTrackClearsTheQueue() {
        val (left, commands) = removeUpload(listOf("upload-u"), 0, AudioSourceKind.MAIN)
        assertEquals(emptyList<String>(), left)
        assertEquals(listOf<AudioCommand>(AudioCommand.ClearQueue(AudioSourceKind.MAIN)), commands)
    }

    @Test
    fun removingAnUploadLeavesTheQueueOfAnotherSourceAlone() {
        val (left, commands) = removeUpload(listOf("a", "upload-u"), 0, AudioSourceKind.ADHKAR)
        assertEquals(listOf("a", "upload-u"), left)
        assertEquals(emptyList<AudioCommand>(), commands)
    }
}
