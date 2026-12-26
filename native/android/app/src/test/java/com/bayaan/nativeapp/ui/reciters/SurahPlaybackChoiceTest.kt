// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import com.bayaan.nativeapp.core.resolveDefaultReciter
import com.bayaan.nativeapp.core.BUILT_IN_DEFAULT_RECITER_ID
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.models.RecitationStyle
import com.bayaan.core.models.RewayahId
import com.bayaan.nativeapp.core.StagedRustTestHarness
import kotlin.random.Random
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SurahPlaybackChoiceTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private fun stream(id: String, vararg surahs: Int) = FfiCatalogRewayahStream(
        id = id,
        reciterId = "r",
        rawName = "Hafs A'n Assem",
        slug = "hafs",
        displayName = "Hafs",
        mushafRewayah = RewayahId.HAFS,
        rawStyle = "murattal",
        style = RecitationStyle.MURATTAL,
        serverUrl = "https://example.com",
        surahTotal = surahs.size.toUShort(),
        surahList = surahs.map { it.toUShort() },
        sourceType = null,
        mp3quranReadId = null,
        qdcReciterId = null,
        hasTimestamps = false,
        timestampsSurahList = emptyList(),
    )

    @Test
    fun actionFollowsTheReciterChoiceSetting() {
        fun action(ask: Boolean, selection: String?, hasDefault: Boolean = true) =
            resolveSurahPlaybackAction(ask, selection, hasDefault)

        listOf(null, "browseAll", "searchFavorites", "useDefault", "randomReciter").forEach {
            assertEquals("ask wins over $it", SurahPlaybackAction.ASK_RECITER, action(true, it))
        }
        assertEquals(SurahPlaybackAction.BROWSE_ALL, action(false, "browseAll"))
        assertEquals(SurahPlaybackAction.BROWSE_FAVORITES, action(false, "searchFavorites"))
        assertEquals(SurahPlaybackAction.PLAY_DEFAULT, action(false, "useDefault"))
        assertEquals(SurahPlaybackAction.ASK_RECITER, action(false, "useDefault", hasDefault = false))
        assertEquals(SurahPlaybackAction.PLAY_RANDOM, action(false, "randomReciter"))
        assertEquals(SurahPlaybackAction.ASK_RECITER, action(false, null))
        assertEquals(SurahPlaybackAction.ASK_RECITER, action(false, "somethingElse"))
    }

    @Test
    fun pickRewayatStreamNeverReturnsAStreamWithoutTheSurah() {
        val partial = stream("partial", 1, 112)
        val second = stream("second", 1, 2)
        val third = stream("third", 1, 2)
        val all = listOf(partial, second, third)

        assertEquals("third", pickRewayatStream(all, listOf("third"), 2)?.id)
        assertEquals("candidate order", "third", pickRewayatStream(all, listOf(null, "gone", "third", "second"), 2)?.id)
        assertEquals("candidate without the surah is skipped", "second", pickRewayatStream(all, listOf("partial"), 2)?.id)
        assertNull(pickRewayatStream(all, listOf("third"), 50))
        assertEquals("no surah: the candidate wins", "third", pickRewayatStream(all, listOf("third"))?.id)
        assertEquals("no surah, no candidate: the first", "partial", pickRewayatStream(all, emptyList())?.id)
        assertEquals("an empty list is complete", "full", pickRewayatStream(listOf(partial, stream("full")), emptyList(), 50)?.id)
    }

    @Test
    fun defaultAndRandomReciterResolveAgainstTheLiveCatalogue() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("surah_playback_choice"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            listOf(null, "", "  ", "not-a-reciter").forEach { picked ->
                assertEquals(BUILT_IN_DEFAULT_RECITER_ID, resolveDefaultReciter(engine, picked)?.id)
            }

            // Mishary's first stream has only six surahs and is not Hafs.
            val mishary = engine.getReciter(BUILT_IN_DEFAULT_RECITER_ID)!!
            assertTrue(!streamHasSurah(mishary.rewayat.first(), 2))
            val play = resolveDefaultReciterPlayback(engine, null, 2) as SurahPlaybackTarget.Play
            assertEquals(RewayahId.HAFS, play.stream.mushafRewayah)
            assertTrue(streamHasSurah(play.stream, 2))
            // The catalogue lists a non-Hafs stream with these surahs first; it must not be taken.
            for (surah in listOf(12, 14, 25, 87, 97, 99)) {
                val target = resolveDefaultReciterPlayback(engine, null, surah) as SurahPlaybackTarget.Play
                assertEquals("surah $surah", RewayahId.HAFS, target.stream.mushafRewayah)
            }

            // A saved rewayah is used, and the app's own key outranks the migrated one.
            val abdulbasit = "2821b3d7-ef99-49b2-9f45-bac57f8c3235"
            val streams = engine.getReciter(abdulbasit)!!.rewayat
            assertNull(savedRewayatIdForReciter(engine, abdulbasit))
            engine.setPreference("reciterPreferences:$abdulbasit", "\"${streams[2].id}\"", 1L)
            assertEquals(streams[2].id, savedRewayatIdForReciter(engine, abdulbasit))
            saveRewayatIdForReciter(engine, abdulbasit, streams[0].id)
            assertEquals(streams[0].id, savedRewayatIdForReciter(engine, abdulbasit))
            assertEquals(streams[0].id, engine.getPreference("reciterPreferences:$abdulbasit"))
            assertNull(engine.getPreference("reciter_pref:$abdulbasit"))
            // A key left by an earlier build wins and is moved to the canonical one.
            engine.setPreference("reciter_pref:$abdulbasit", streams[1].id, 2L)
            assertEquals(streams[1].id, savedRewayatIdForReciter(engine, abdulbasit))
            assertEquals(streams[1].id, engine.getPreference("reciterPreferences:$abdulbasit"))
            assertNull(engine.getPreference("reciter_pref:$abdulbasit"))
            saveRewayatIdForReciter(engine, abdulbasit, streams[0].id)
            val saved = resolveDefaultReciterPlayback(engine, abdulbasit, 1) as SurahPlaybackTarget.Play
            assertEquals(streams[0].id, saved.stream.id)

            val partial = engine.listRecitersSortedByName(false).first { !reciterHasSurah(it, 2) }
            val unavailable = resolveDefaultReciterPlayback(engine, partial.id, 2)
            assertEquals(partial.id, (unavailable as SurahPlaybackTarget.Unavailable).reciter.id)

            repeat(20) { seed ->
                val random = resolveRandomReciterPlayback(engine, 2, Random(seed)) as SurahPlaybackTarget.Play
                assertEquals(random.reciter.rewayat.first { streamHasSurah(it, 2) }.id, random.stream.id)
            }
        }
    }
}
