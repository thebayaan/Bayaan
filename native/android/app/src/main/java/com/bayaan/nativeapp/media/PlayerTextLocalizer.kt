package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAdhkarSessionState
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.uploadId
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

/**
 * Puts what the player shows into the app's language, as RN does while it renders (`i18n/format.ts`,
 * `LockScreenService.ts`, `i18n/playback.ts`). Rust and the saved queue keep the names a track was
 * queued with, so a change of language reaches a queue that is already loaded.
 *
 * Reciter names come from the database: call [loadReciters] before [localize] and [lockScreen].
 */
class PlayerTextLocalizer(
    private val repository: BayaanRepository,
    private val appName: () -> String = { "Bayaan" },
    /** Emits the current language and then every change of it. */
    val languages: Flow<Any> = repository.observeAppSettings().map { it.language },
    private val isArabic: () -> Boolean = {
        repository.observeAppSettings().value.language == FfiLanguageCode.AR
    },
    private val reciterName: suspend (reciterId: String, arabic: Boolean) -> String? = { id, arabic ->
        repository.getReciter(id)?.let { if (arabic) it.nameArabic else it.name }
    },
) {
    private data class ReciterNames(val english: String?, val arabic: String?)

    private val reciters = ConcurrentHashMap<String, ReciterNames>()

    suspend fun loadReciters(tracks: List<AudioTrack>) {
        for (track in tracks) {
            val id = track.reciterId?.takeIf { it.isNotBlank() } ?: continue
            if (isShownAsQueued(track) || reciters.containsKey(id)) continue
            if (isArabic() || hasArabicLetters(track.artist)) namesOf(id)
        }
    }

    /** The catalogue's English name, whatever name the track carries. */
    suspend fun englishReciterName(reciterId: String): String? = namesOf(reciterId).english

    private suspend fun namesOf(reciterId: String): ReciterNames {
        reciters[reciterId]?.let { return it }
        val names = try {
            ReciterNames(
                english = reciterName(reciterId, false)?.takeIf { it.isNotBlank() },
                arabic = reciterName(reciterId, true)?.takeIf { it.isNotBlank() },
            )
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Throwable) {
            ReciterNames(english = null, arabic = null)
        }
        // The catalogue may not be loaded yet, so an unknown reciter is asked for again.
        if (names.english != null || names.arabic != null) reciters[reciterId] = names
        return names
    }

    /** [track] as the app shows it: in Arabic the verse in its title has the digits of every other verse number. */
    fun localize(track: AudioTrack): AudioTrack {
        val named = withNames(track)
        if (track.source != AudioSourceKind.MUSHAF || isShownAsQueued(track) || !isArabic()) return named
        val title = RustQuranMetadata.formatText(NumberingSystem.ARAB, named.title)
        return if (title == named.title) named else named.copy(title = title)
    }

    private fun withNames(track: AudioTrack): AudioTrack {
        if (isShownAsQueued(track)) return track
        val arabic = isArabic()
        if (!arabic && !hasArabicLetters(track.title) && !hasArabicLetters(track.artist)) return track
        val title = track.surah?.let { surahTitle(track, it, arabic) } ?: track.title
        val artist = artistName(track, arabic)
        return if (title == track.title && artist == track.artist) track else track.copy(title = title, artist = artist)
    }

    /** [track] is the one [metadata] describes, with the names it was queued with. */
    fun lockScreen(
        metadata: LockScreenMetadata,
        track: AudioTrack?,
        adhkar: FfiAdhkarSessionState?,
        adhkarPlace: Pair<Int, Int>? = null,
    ): LockScreenMetadata {
        if (metadata.source == AudioSourceKind.ADHKAR) {
            return adhkar?.let { adhkarLockScreen(metadata, it, adhkarPlace) } ?: metadata
        }
        if (track == null || track.source != metadata.source) return metadata
        // The digits of a verse stay as they are here, as in `mushafLockScreenTitle`.
        val shown = withNames(track.copy(title = metadata.title))
        // A car adds the ayah after the reciter: "Name · Ayah 3 of 7".
        val artist = if (track.artist.isNotEmpty() && metadata.artist.startsWith(track.artist)) {
            shown.artist + metadata.artist.substring(track.artist.length)
        } else {
            metadata.artist
        }
        return metadata.copy(title = shown.title, artist = artist)
    }

    /** [place] is the dhikr's number in its whole list and the list's length; the queue holds only clips. */
    private fun adhkarLockScreen(
        metadata: LockScreenMetadata,
        session: FfiAdhkarSessionState,
        place: Pair<Int, Int>?,
    ): LockScreenMetadata {
        val (current, total) = place ?: (session.currentIndex.toInt() + 1 to session.totalItems.toInt())
        val position = text("home", "adhkar.position", "{{current}} of {{total}}")
            .replace("{{current}}", repository.formatNumber(current.toLong()))
            .replace("{{total}}", repository.formatNumber(total.toLong()))
        return metadata.copy(
            title = if (session.categoryTitle.isBlank()) metadata.title else "${session.categoryTitle} · $position",
            artist = if (session.categoryId in ALAFASY_LISTS) {
                text("settings", "credits.items.alafasyTitle", "Mishary Rashid Alafasy")
            } else {
                appName()
            },
        )
    }

    /** [fromBeginning]: a surah without verse timings ignored the verse it was asked to start at. */
    fun notice(notice: AudioNotice, fromBeginning: Boolean = false): AudioNotice {
        val given = notice.message
        return when (notice.kind) {
            FfiAudioNoticeKind.PLAYBACK_FAILURE -> notice.copy(
                title = text("player", "playback.failedTitle", notice.title),
                message = given?.let { text("player", "playback.failedHint", it) },
            )
            FfiAudioNoticeKind.PLAYING_REWAYAH_SWITCH -> notice.copy(
                title = text("content", "toasts.nowReading", notice.title),
                message = notice.rewayah?.let(::rewayahName) ?: given,
            )
            FfiAudioNoticeKind.PLAYING_REWAYAH_FALLBACK_TO_HAFS -> notice.copy(
                title = text("content", "toasts.showingInHafs", notice.title),
            )
            FfiAudioNoticeKind.SAVED_REWAYAH_FALLBACK -> notice.copy(
                title = notice.rewayah?.let {
                    text("reader", "savedRewayah.unavailable", notice.title).replace("{{rewayah}}", rewayahName(it))
                } ?: notice.title,
                message = given?.let {
                    text("reader", "savedRewayah.showingInstead", it)
                        .replace("{{rewayah}}", rewayahName(RewayahId.HAFS))
                },
            )
            FfiAudioNoticeKind.MUSHAF_UNTRACKED_SURAH -> notice.copy(
                title = text("reader", "playback.trackingUnavailable", notice.title),
                message = given?.let {
                    val key = if (fromBeginning) "playback.fromBeginning" else "playback.untracked"
                    text("reader", key, it).replace("{{surah}}", surahName(notice.surah))
                },
            )
        }
    }

    private fun text(namespace: String, key: String, fallback: String): String =
        repository.localizedString(namespace, key, fallback)

    private fun rewayahName(rewayah: RewayahId): String =
        text("content", "rewayah.short.${rewayah.canonicalSlug}", rewayah.shortLabel)

    private fun surahName(surah: Int?): String {
        val meta = surah?.let(RustQuranMetadata::surahById)
        val name = if (isArabic()) meta?.nameArabic else meta?.name
        return name?.takeIf { it.isNotBlank() } ?: text("reader", "playback.surah", "")
    }

    private fun surahTitle(track: AudioTrack, surah: Int, arabic: Boolean): String {
        val meta = RustQuranMetadata.surahById(surah) ?: return track.title
        val name = if (arabic) meta.nameArabic else meta.name
        val other = if (arabic) meta.name else meta.nameArabic
        val title = track.title
        return when {
            name.isBlank() || title == name || title.startsWith("$name$SEPARATOR") -> title
            other.isNotBlank() && title.startsWith("$other$SEPARATOR") -> name + title.substring(other.length)
            title == other -> name
            // Verse audio adds the verse to the title; every other surah is shown by its name alone.
            arabic && !(track.source == AudioSourceKind.MUSHAF && SEPARATOR in title) -> name
            else -> title
        }
    }

    private fun artistName(track: AudioTrack, arabic: Boolean): String {
        val names = track.reciterId?.let { reciters[it] } ?: return track.artist
        return if (arabic) {
            names.arabic ?: track.artist
        } else {
            names.english?.takeIf { track.artist == names.arabic } ?: track.artist
        }
    }

    /** Uploads carry the names their owner gave them; adhkar are titled where they are started. */
    private fun isShownAsQueued(track: AudioTrack): Boolean =
        track.uploadId != null ||
            (track.source != AudioSourceKind.MAIN && track.source != AudioSourceKind.MUSHAF)

    private fun hasArabicLetters(text: String): Boolean = text.any { it in '\u0600'..'\u06FF' }

    private companion object {
        const val SEPARATOR = " · "

        /** Recited by Alafasy (the credits); the other lists show the app's name. */
        val ALAFASY_LISTS = setOf("morning-adhkar", "evening-adhkar", "quranic-duas")
    }
}
