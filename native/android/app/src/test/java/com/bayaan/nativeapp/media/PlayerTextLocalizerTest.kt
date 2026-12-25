// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiAudioNoticePreset
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.RewayahId
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PlayerTextLocalizerTest {
    private val arabicReciter = "مشاري العفاسي"

    @Test
    fun namesChangeInBothDirectionsAndKeepWhatFollowsThem() = runTest {
        TestBayaanRepository().use { repo ->
            var arabic = true
            val names = PlayerTextLocalizer(
                repository = repo,
                isArabic = { arabic },
                reciterName = { _, inArabic -> if (inArabic) arabicReciter else "Mishary Alafasy" },
            )
            val surah = requireNotNull(RustQuranMetadata.surahById(2))
            val queued = track(title = surah.name, artist = "Mishary Alafasy")
            names.loadReciters(listOf(queued))

            val shown = names.localize(queued)
            assertEquals(surah.nameArabic, shown.title)
            assertEquals(arabicReciter, shown.artist)
            val withAyah = names.lockScreen(lockScreen(surah.name, "Mishary Alafasy · الآية ١٢ من ٢٨٦"), queued, null)
            assertEquals(surah.nameArabic, withAyah.title)
            assertEquals("$arabicReciter · الآية ١٢ من ٢٨٦", withAyah.artist)

            arabic = false
            assertEquals(queued, names.localize(shown))
            assertEquals(queued, names.localize(queued))
        }
    }

    @Test
    fun theVerseInATitleHasArabicDigitsInArabic() = runTest {
        TestBayaanRepository().use { repo ->
            var arabic = true
            val names = PlayerTextLocalizer(repository = repo, isArabic = { arabic }, reciterName = { _, _ -> null })
            val surah = requireNotNull(RustQuranMetadata.surahById(1))
            val expected = "${surah.nameArabic} · \u0661:\u0664"
            for (name in listOf(surah.name, surah.nameArabic)) {
                val queued = track(title = "$name · 1:4", artist = "").copy(source = AudioSourceKind.MUSHAF, surah = 1)
                assertEquals(expected, names.localize(queued).title)
            }
            arabic = false
            val queued = track(title = "${surah.name} · 1:4", artist = "").copy(source = AudioSourceKind.MUSHAF, surah = 1)
            assertEquals("${surah.name} · 1:4", names.localize(queued).title)
        }
    }

    @Test
    fun noticesUseTheTranslatedTextOfTheirKind() = runTest {
        TestBayaanRepository().use { repo ->
            repo.nativeEngine.setLanguage(LanguageCode.AR)
            val names = PlayerTextLocalizer(repository = repo, isArabic = { true })
            for (kind in FfiAudioNoticeKind.entries) {
                val shown = names.notice(
                    AudioNotice(
                        kind = kind,
                        preset = FfiAudioNoticePreset.NONE,
                        title = "English title",
                        message = "English message",
                        rewayah = RewayahId.WARSH,
                        surah = 2,
                        dedupeKey = "key",
                    ),
                )
                assertFalse("$kind: ${shown.title}", shown.title.any { it in 'a'..'z' || it == '{' })
                if (kind != FfiAudioNoticeKind.PLAYING_REWAYAH_FALLBACK_TO_HAFS) {
                    val message = shown.message.orEmpty()
                    assertTrue("$kind: $message", message.isNotBlank() && message.none { it in 'a'..'z' || it == '{' })
                }
            }
        }
    }

    private fun track(title: String, artist: String) = AudioTrack(
        id = "r:w:002",
        source = AudioSourceKind.MAIN,
        title = title,
        subtitle = "",
        artist = artist,
        url = "https://cdn.bayaan.app/002.mp3",
        surah = 2,
        reciterId = "r",
    )

    private fun lockScreen(title: String, artist: String) = LockScreenMetadata(
        source = AudioSourceKind.MAIN,
        title = title,
        artist = artist,
        album = "",
        artworkUrl = null,
        durationMs = 0L,
        positionMs = 0L,
        isPlaying = true,
        playbackRate = 1f,
        canSkipNext = false,
        canSkipPrevious = false,
    )
}
