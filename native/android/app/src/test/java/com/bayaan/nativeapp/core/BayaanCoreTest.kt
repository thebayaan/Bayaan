package com.bayaan.nativeapp.core

import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchJumpTarget
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.TOTAL_VERSES
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.navigation.DeepLinkTarget
import com.bayaan.nativeapp.ui.player.formatDigits
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BayaanCoreTest {

    @Test
    fun rustQuranMetadataHasExactCanonicalDimensions() {
        assertEquals(TOTAL_SURAHS, RustQuranMetadata.surahs.size)
        assertEquals(TOTAL_VERSES, RustQuranMetadata.surahs.sumOf { it.versesCount })
        assertEquals(7, RustQuranMetadata.maxAyahForSurah(1))
        assertEquals(286, RustQuranMetadata.maxAyahForSurah(2))
        assertEquals(6, RustQuranMetadata.maxAyahForSurah(114))
        assertEquals(1, RustQuranMetadata.startPageForJuz(1))
        assertEquals(582, RustQuranMetadata.startPageForJuz(30))
        assertEquals(30, RustQuranMetadata.juzForPage(TOTAL_MUSHAF_PAGES))
        assertEquals(TOTAL_MUSHAF_PAGES, MushafScript.INDO_PAK.totalPages)
    }

    @Test
    fun verseKeyValidatesUpperAyahBoundsPerSurah() {
        assertEquals(VerseKey(1, 7), VerseKey.parse("1:7"))
        assertNull(VerseKey.parse("1:8"))
        assertEquals(VerseKey(2, 286), VerseKey.parse("2:286"))
        assertNull(VerseKey.parse("2:287"))
        assertNull(VerseKey.ofOrNull(114, 7))
        assertEquals(VerseKey(114, 6), VerseKey.ofOrNull(114, 6))
        assertFalse(VerseKey(1, 999).isValid())
        assertTrue(VerseKey(2, 255).isValid())
    }

    @Test
    fun languageRegistryCoversAll20LanguagesAndRtlGuardrails() {
        assertEquals(20, LanguageCode.entries.size)
        assertTrue(LanguageCode.AR.isRtl)
        assertTrue(LanguageCode.UR.isRtl)
        assertTrue(LanguageCode.FA.isRtl)
        assertFalse(LanguageCode.EN.isRtl)
        assertFalse(LanguageCode.AR.allowsLetterSpacing)
        assertFalse(LanguageCode.BN.allowsLetterSpacing)
        assertFalse(LanguageCode.TA.allowsLetterSpacing)
        assertTrue(LanguageCode.EN.allowsLetterSpacing)
        assertEquals(LanguageCode.ID, LanguageCode.fromBcp47("in-ID"))
        assertEquals("٢٥٥", NumberingSystem.ARAB.formatDigits(255))
        assertEquals("۲۵۵", NumberingSystem.ARAB_EXT.formatDigits(255))
        assertEquals('०', RustQuranMetadata.digitZero(NumberingSystem.DEVA))
        assertEquals('০', RustQuranMetadata.digitZero(NumberingSystem.BENG))
    }

    @Test
    fun rustQuranMetadataHydratePreservesLiveEngineLanguage() {
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            engine.setLanguage(LanguageCode.AR)
            RustQuranMetadata.hydrate(engine)
            assertEquals(LanguageCode.AR, engine.currentLanguage())
            assertEquals('٠', RustQuranMetadata.digitZero(NumberingSystem.ARAB))
            assertEquals('0', RustQuranMetadata.digitZero(NumberingSystem.LATN))
        }
    }

    @Test
    fun rustRepositoryForwardsMemoryPressureAndSearchJumps() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        UniFfiBayaanNativeEngine.inMemory().use { engine ->
            val repo = RustBayaanRepository(
                nativeEngine = engine,
                ioDispatcher = dispatcher,
            )

            repo.onMemoryPressure(trimLevel = 20)

            val verseJump = repo.parseSearchJump("2:255")
            assertTrue(verseJump is SearchJumpTarget.Verse)
            assertEquals(VerseKey(2, 255), (verseJump as SearchJumpTarget.Verse).verseKey)

            val pageJump = repo.parseSearchJump("page 604")
            assertEquals(SearchJumpTarget.Page(604), pageJump)

            val juzJump = repo.parseSearchJump("juz 30")
            assertEquals(SearchJumpTarget.Juz(30, 582), juzJump)

            val surahJump = repo.parseSearchJump("Al-Kahf")
            assertTrue(surahJump is SearchJumpTarget.Surah)
            assertEquals(18, (surahJump as SearchJumpTarget.Surah).surah.id)

            assertEquals(8, repo.getSupportedRewayat().size)
            assertTrue(repo.getSupportedRewayat().contains(RewayahId.WARSH))
        }
    }

    @Test
    fun deepLinkParserHandlesMushafAndQuranUris() {
        assertEquals(
            DeepLinkTarget.MushafPage(42),
            MainActivity.parseDeepLink("bayaan", "mushaf", listOf("42")),
        )
        assertEquals(
            DeepLinkTarget.MushafPage(604),
            MainActivity.parseDeepLink("bayaan", "mushaf", listOf("604")),
        )
        assertEquals(
            DeepLinkTarget.QuranVerse(VerseKey(2, 255)),
            MainActivity.parseDeepLink("bayaan", "quran", listOf("2", "255")),
        )
        assertNull(MainActivity.parseDeepLink("https", "mushaf", listOf("1")))
        assertNull(MainActivity.parseDeepLink("bayaan", "mushaf", listOf("605")))
        assertNull(MainActivity.parseDeepLink("bayaan", "mushaf", listOf("999")))
        assertNull(MainActivity.parseDeepLink("bayaan", "quran", listOf("115", "1")))
        assertNull(MainActivity.parseDeepLink("bayaan", "quran", listOf("1", "999")))
        assertNull(MainActivity.parseDeepLink("bayaan", "quran", listOf("2", "287")))
    }

    @Test
    fun inMemoryPlayerBridgeHandlesQueueAndCapabilities() {
        val bridge = InMemoryPlayerBridge()
        val t1 = AudioTrack("t1", AudioSourceKind.MAIN, "Al-Fatihah", "الفاتحة", "Alafasy", "https://example.com/001.mp3", durationMs = 60_000L, surah = 1, ayah = 1)
        val t2 = AudioTrack("t2", AudioSourceKind.MAIN, "Al-Baqarah", "البقرة", "Alafasy", "https://example.com/002.mp3", durationMs = 120_000L, surah = 2, ayah = 1)

        bridge.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(t1, t2), startIndex = 0, autoPlay = true))
        assertEquals(PlaybackStatus.PLAYING, bridge.uiState.value.status)
        assertTrue(bridge.miniPlayerState.value.isVisible)
        assertTrue(bridge.miniPlayerState.value.capabilities.canSkipNext)
        assertFalse(bridge.miniPlayerState.value.capabilities.canSkipPrevious)
        assertEquals(VerseKey(1, 1), bridge.activeVerseKey.value)

        bridge.dispatch(AudioCommand.SkipNext)
        assertEquals("t2", bridge.uiState.value.currentTrack?.id)
        assertFalse(bridge.miniPlayerState.value.capabilities.canSkipNext)
        assertTrue(bridge.miniPlayerState.value.capabilities.canSkipPrevious)

        bridge.dispatch(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.5f))
        assertEquals(AmbientSound.RAIN, bridge.uiState.value.ambient.sound)
        assertTrue(bridge.uiState.value.ambient.isEnabled)

        bridge.dispatch(AudioCommand.Dismiss)
        assertFalse(bridge.miniPlayerState.value.isVisible)
        assertNotNull(bridge.uiState.value.ambient.sound)
    }

    // @ai-start
    // al-Kisa'i also has an Al-Duri, so the narrator's name alone does not say which reading it is.
    @Test
    fun duriShortLabelNamesItsReader() {
        assertEquals("Al-Duri (Abu Amr)", RewayahId.DURI.shortLabel)
    }
    // @ai-end
}
