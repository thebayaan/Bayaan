package com.bayaan.nativeapp.core.model

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.parseVerseKey as ffiParseVerseKey
import com.bayaan.core.models.BayaanException

/**
 * Pure, Compose-stable Kotlin UI projection models mirroring Rust's `bayaan-models` crate
 * (`crates/bayaan-models/src/`).
 *
 * Portable Quran catalogs, verse bounds, digit formatting, and page validation live
 * exclusively in the shared Rust core (`com.bayaan.core.ffi.*` / `com.bayaan.core.models.*`).
 */

const val TOTAL_SURAHS: Int = 114
const val TOTAL_VERSES: Int = 6236
const val TOTAL_MUSHAF_PAGES: Int = 604

/** Canonical 1-based verse coordinate `(surah, ayah)` in Hafs Kufic numbering. */
@Immutable
data class VerseKey(
    val surah: Int,
    val ayah: Int,
) : Comparable<VerseKey> {
    fun asKeyString(): String = "$surah:$ayah"

    fun isValid(): Boolean = ofOrNull(surah, ayah) != null

    override fun compareTo(other: VerseKey): Int =
        compareValuesBy(this, other, VerseKey::surah, VerseKey::ayah)

    override fun toString(): String = asKeyString()

    companion object {
        /** Validates `(surah, ayah)` via canonical Rust `bayaan-quran::parse_verse_key`. */
        fun ofOrNull(surah: Int, ayah: Int): VerseKey? {
            if (surah !in 1..TOTAL_SURAHS || ayah <= 0) return null
            return parse("$surah:$ayah")
        }

        /** Parses and validates `"<surah>:<ayah>"` via canonical Rust `parseVerseKey`. */
        fun parse(input: String): VerseKey? {
            val trimmed = input.trim()
            if (trimmed.isEmpty()) return null
            return try {
                val parsed = ffiParseVerseKey(trimmed)
                VerseKey(surah = parsed.surah.toInt(), ayah = parsed.ayah.toInt())
            } catch (_: BayaanException) {
                null
            }
        }
    }
}

enum class RevelationPlace {
    MAKKAH,
    MADINAH,
}

@Immutable
data class SurahMeta(
    val id: Int,
    val name: String,
    val nameArabic: String,
    val translatedNameEnglish: String,
    val revelationPlace: RevelationPlace,
    val revelationOrder: Int,
    val bismillahPre: Boolean,
    val versesCount: Int,
    val startPage: Int,
    val endPage: Int,
)

/** All 8 Mushaf Rewayat supported natively by Bayaan's Digital Khatt stores & `dk_readings.db`. */
enum class RewayahId(
    val canonicalSlug: String,
    val displayName: String,
    val shortLabel: String,
    val arabicName: String,
    val wordsDbFilename: String,
    val countsFatihahBasmala: Boolean,
) {
    HAFS("hafs", "Hafs 'an 'Asim", "Hafs", "حفص عن عاصم", "digital-khatt-v2.db", true),
    WARSH("warsh", "Warsh 'an Nafi'", "Warsh", "ورش عن نافع", "dk_words_warsh.db", false),
    QALUN("qalun", "Qalun 'an Nafi'", "Qalun", "قالون عن نافع", "dk_words_qaloon.db", false),
    DURI("al-duri-abi-amr", "Al-Duri 'an Abi 'Amr", "Al-Duri (Abu Amr)", "الدوري عن أبي عمرو", "dk_words_doori.db", false),
    SUSI("al-susi", "Al-Susi 'an Abi 'Amr", "Al-Susi", "السوسي عن أبي عمرو", "dk_words_soosi.db", false),
    SHUBAH("shubah", "Shu'bah 'an 'Asim", "Shu'bah", "شعبة عن عاصم", "dk_words_shouba.db", true),
    QUNBUL("qunbul", "Qunbul 'an Ibn Kathir", "Qunbul", "قنبل عن ابن كثير", "dk_words_qumbul.db", true),
    BAZZI("al-bazzi", "Al-Bazzi 'an Ibn Kathir", "Al-Bazzi", "البزي عن ابن كثير", "dk_words_bazzi.db", true),
}

/**
 * Authoritative 4 `origin/develop` Mushaf renderers (ALL strictly 604 pages).
 * Mirrors Rust `com.bayaan.core.models.MushafRenderer`.
 */
enum class MushafRenderer(
    val id: String,
    val label: String,
    val description: String,
    val isHafsOnly: Boolean,
    val totalPages: Int = TOTAL_MUSHAF_PAGES,
) {
    DK_V1("dk_v1", "Madani 1405", "Classic King Fahd Complex", false),
    DK_V2("dk_v2", "Madani 1421", "Modern King Fahd Complex", false),
    DK_INDOPAK("dk_indopak", "IndoPak", "Subcontinent Nastaliq style", true),
    QCF_V2("qcf_v2", "Mushaf 1440", "The 1441H Madinah print, glyph for glyph", false);

    /** Resolves the effective renderer for [rewayah] (non-Hafs `dk_indopak` falls back to `dk_v2`). */
    fun effectiveFor(rewayah: RewayahId): MushafRenderer =
        if (this == DK_INDOPAK && rewayah != RewayahId.HAFS) DK_V2 else this

    /** True iff this renderer draws QCF V4 COLR/CPAL glyph fonts (`qcf_v2` on Hafs only). */
    fun usesQcfGlyphs(rewayah: RewayahId): Boolean =
        this == QCF_V2 && rewayah == RewayahId.HAFS

    /** Maps cleanly onto persisted [MushafScript] inside Rust `UserDb`. */
    fun toMushafScript(): MushafScript = when (this) {
        DK_V1 -> MushafScript.MADANI_1405
        DK_V2 -> MushafScript.MADANI_1421
        DK_INDOPAK -> MushafScript.INDO_PAK
        QCF_V2 -> MushafScript.QCF_V2
    }

    companion object {
        fun fromScript(script: MushafScript): MushafRenderer = when (script) {
            MushafScript.MADANI_1405 -> DK_V1
            MushafScript.MADANI_1421, MushafScript.MADANI_1441 -> DK_V2
            MushafScript.INDO_PAK -> DK_INDOPAK
            MushafScript.QCF_V1, MushafScript.QCF_V2 -> QCF_V2
        }
    }
}

/** QCF V4 OpenType COLR/CPAL font variant matching Rust `patchQcfFontVariant` (`v4` / `v4-dark` / `v4-mono`). */
enum class QcfFontVariant(val id: String) {
    V4("v4"),
    V4_DARK("v4-dark"),
    V4_MONO("v4-mono");

    companion object {
        fun resolve(tajweedEnabled: Boolean, isDark: Boolean): QcfFontVariant = when {
            !tajweedEnabled -> V4_MONO
            isDark -> V4_DARK
            else -> V4
        }
    }
}

/** Mushaf script and print-edition layout variant (strictly 604 pages across all variants). */
enum class MushafScript(
    val displayName: String,
    val totalPages: Int = TOTAL_MUSHAF_PAGES,
    val linesPerPage: Int = 15,
) {
    MADANI_1405("Madani 1405H", TOTAL_MUSHAF_PAGES),
    MADANI_1421("Madani 1421H", TOTAL_MUSHAF_PAGES),
    MADANI_1441("Madani 1441H", TOTAL_MUSHAF_PAGES),
    INDO_PAK("Indo-Pak 15-Line", TOTAL_MUSHAF_PAGES),
    QCF_V1("QCF V1", TOTAL_MUSHAF_PAGES),
    QCF_V2("QCF V2", TOTAL_MUSHAF_PAGES),
}

enum class MushafLineType {
    AYAH,
    BASMALLAH,
    SURAH_NAME,
}

@Immutable
data class WordPosition(
    val verseKey: VerseKey,
    val position: Int,
    val wordId: Long? = null,
)

@Immutable
data class MushafWord(
    val id: Long,
    val location: String,
    val verseKey: VerseKey,
    val position: Int,
    val text: String,
    val isAyahEnd: Boolean,
    val pageNumber: Int,
    val lineNumber: Int,
)

@Immutable
data class MushafLine(
    val pageNumber: Int,
    val lineNumber: Int,
    val lineType: MushafLineType,
    val isCentered: Boolean,
    val surahNumber: Int?,
    val firstWordId: Long?,
    val lastWordId: Long?,
    val words: List<MushafWord>,
)

@Immutable
data class PageLayout(
    val pageNumber: Int,
    val script: MushafScript,
    val rewayah: RewayahId,
    val juzNumber: Int?,
    val hizbNumber: Int?,
    val lines: List<MushafLine>,
)

@Immutable
data class MushafHitResult(
    val verseKey: VerseKey,
    val wordPosition: Int?,
    val wordId: Long?,
    val lineNumber: Int,
)

// ── Localization (bayaan-i18n) ────────────────────────────────────────────────

enum class TextDirection {
    LTR,
    RTL,
}

/**
 * Mirrors Rust `bayaan_models::NumberingSystem`.
 * Actual localized number formatting is executed strictly in Rust (`BayaanEngine.formatNumber`).
 */
enum class NumberingSystem {
    LATN,
    ARAB,
    ARAB_EXT,
    DEVA,
    BENG,
}

/** Mirrors Rust `bayaan_models::LanguageCode`; full config metadata comes from Rust `languageConfigs()`. */
enum class LanguageCode(
    val bcp47: String,
    val nativeName: String,
    val englishName: String,
    val textDirection: TextDirection,
    val numberingSystem: NumberingSystem,
    val allowsLetterSpacing: Boolean,
) {
    EN("en", "English", "English", TextDirection.LTR, NumberingSystem.LATN, true),
    AR("ar", "العربية", "Arabic", TextDirection.RTL, NumberingSystem.ARAB, false),
    ID("id", "Bahasa Indonesia", "Indonesian", TextDirection.LTR, NumberingSystem.LATN, true),
    UR("ur", "اردو", "Urdu", TextDirection.RTL, NumberingSystem.LATN, false),
    TR("tr", "Türkçe", "Turkish", TextDirection.LTR, NumberingSystem.LATN, true),
    FR("fr", "Français", "French", TextDirection.LTR, NumberingSystem.LATN, true),
    BN("bn", "বাংলা", "Bengali", TextDirection.LTR, NumberingSystem.BENG, false),
    MS("ms", "Bahasa Melayu", "Malay", TextDirection.LTR, NumberingSystem.LATN, true),
    FA("fa", "فارسی", "Persian", TextDirection.RTL, NumberingSystem.ARAB_EXT, false),
    ES("es", "Español", "Spanish", TextDirection.LTR, NumberingSystem.LATN, true),
    DE("de", "Deutsch", "German", TextDirection.LTR, NumberingSystem.LATN, true),
    RU("ru", "Русский", "Russian", TextDirection.LTR, NumberingSystem.LATN, true),
    HI("hi", "हिन्दी", "Hindi", TextDirection.LTR, NumberingSystem.DEVA, false),
    SW("sw", "Kiswahili", "Swahili", TextDirection.LTR, NumberingSystem.LATN, true),
    HA("ha", "Hausa", "Hausa", TextDirection.LTR, NumberingSystem.LATN, true),
    UZ("uz", "Oʻzbek", "Uzbek", TextDirection.LTR, NumberingSystem.LATN, true),
    BS("bs", "Bosanski", "Bosnian", TextDirection.LTR, NumberingSystem.LATN, true),
    NL("nl", "Nederlands", "Dutch", TextDirection.LTR, NumberingSystem.LATN, true),
    ML("ml", "മലയാളം", "Malayalam", TextDirection.LTR, NumberingSystem.LATN, false),
    TA("ta", "தமிழ்", "Tamil", TextDirection.LTR, NumberingSystem.LATN, false);

    val isRtl: Boolean get() = textDirection == TextDirection.RTL
    val usesArabicScript: Boolean get() = this == AR || this == UR || this == FA

    companion object {
        /** Authoritative `origin/develop` shipped Android languages (`en`, `ar`). */
        val SHIPPED: List<LanguageCode> = listOf(EN, AR)

        fun fromBcp47(tag: String): LanguageCode {
            val primary = tag.trim().split('-', '_').firstOrNull()?.lowercase().orEmpty()
            return when (primary) {
                "in" -> ID
                else -> entries.firstOrNull { it.bcp47 == primary } ?: EN
            }
        }
    }
}

// ── Search & Word Study (bayaan-db) ───────────────────────────────────────────

enum class SearchQueryKind {
    TEXT,
    ROOT,
    SURAH_REF,
    PAGE_REF,
}

@Immutable
data class SearchQuery(
    val raw: String,
    val normalized: String,
    val kind: SearchQueryKind,
    val limit: Int = 30,
    val offset: Int = 0,
)

@Immutable
data class SearchMatchSpan(
    val position: Int,
    val length: Int,
)

@Immutable
data class SearchHit(
    val verseKey: VerseKey,
    val verseIndex: Int,
    val score: Int,
    val matches: List<SearchMatchSpan>,
    val snippet: String?,
)

@Immutable
sealed interface SearchJumpTarget {
    @Immutable
    data class Page(val pageNumber: Int) : SearchJumpTarget

    @Immutable
    data class Verse(
        val verseKey: VerseKey,
        val pageNumber: Int,
        /** The verse by its number in the rewayah that was searched; [verseKey] is its Hafs number. */
        val rewayahVerse: VerseKey = verseKey,
    ) : SearchJumpTarget

    @Immutable
    data class Surah(val surah: SurahMeta) : SearchJumpTarget

    @Immutable
    data class Juz(val juzNumber: Int, val startPage: Int) : SearchJumpTarget
}

enum class IrabEntryKind {
    PREFIX,
    STEM,
    SUFFIX,
    IMPLIED,
    PHRASE,
    ALT,
}

@Immutable
data class IrabEntry(
    val kind: IrabEntryKind,
    val label: String,
    val text: String,
    val spanFrom: String? = null,
    val spanTo: String? = null,
)

@Immutable
data class MorphFact(
    val label: String,
    val value: String,
)

@Immutable
data class IrabWord(
    val verseKey: VerseKey,
    val position: Int,
    val entries: List<IrabEntry>,
    val agreed: Boolean,
    val morph: List<MorphFact>,
)

@Immutable
data class IrabPassage(
    val id: Long,
    val bookId: Long,
    val bookNameAr: String,
    val authorAr: String,
    val part: String?,
    val page: String?,
    val text: String,
)

@Immutable
data class WordStudySource(
    val id: Long,
    val ord: Int,
    val nameAr: String,
    val nameEn: String,
    val authorAr: String,
    val authorEn: String,
    val viaAr: String,
    val viaEn: String,
    val url: String,
    val version: String,
)

@Immutable
data class GharibEntry(
    val verseKey: VerseKey,
    val sourceId: Long,
    val ord: Int,
    val wordFrom: Int?,
    val wordTo: Int?,
    val tier: Int,
    val headword: String,
    val gloss: String,
    val note: String,
    val part: String,
    val page: String,
)

enum class RasmKind {
    HADHF,
    ZIYADA,
    BADAL,
    HAMZ,
    WASL,
    FASL,
}

enum class RasmBasis {
    SIGN,
    RULE,
    REVIEWED,
    UNCONFIRMED;

    val isShown: Boolean get() = this != UNCONFIRMED
}

@Immutable
data class RasmNote(
    val verseKey: VerseKey,
    val wordFrom: Int,
    val wordTo: Int,
    val imlaei: String,
    val kind: RasmKind,
    val standard: String,
    val mushaf: String,
    val markFrom: Int?,
    val markTo: Int?,
    val basis: RasmBasis,
    val reviewed: Boolean,
)

@Immutable
data class WordRange(
    val from: Int,
    val to: Int,
)

@Immutable
data class SimilarVerseMatch(
    val matchedVerseKey: VerseKey,
    val matchedWordsCount: Int,
    val coverage: Int,
    val score: Int,
    val wordRanges: List<WordRange>,
)

@Immutable
data class SimilarVerseGroup(
    val sourceVerseKey: VerseKey,
    val phraseId: Long?,
    val sourceFrom: Int?,
    val sourceTo: Int?,
    val surahsCount: Int,
    val ayahsCount: Int,
    val matches: List<SimilarVerseMatch>,
)

@Immutable
data class WbwWord(
    val id: Long,
    val verseKey: VerseKey,
    val position: Int,
    val textUthmani: String?,
    val textIndoPak: String?,
    val translation: String,
    val transliteration: String?,
    val audioUrl: String?,
)

@Immutable
data class TranslationEdition(
    val identifier: String,
    val language: String,
    val name: String,
    val englishName: String,
    val format: String,
    val direction: TextDirection,
)

@Immutable
data class TafseerEdition(
    val identifier: String,
    val language: String,
    val name: String,
    val englishName: String,
    val authorName: String,
    val format: String,
    val direction: TextDirection,
)

@Immutable
data class VerseTranslation(
    val verseKey: VerseKey,
    val editionId: String,
    val editionName: String,
    val text: String,
    val direction: TextDirection,
    val footnotes: Map<String, String> = emptyMap(),
    val rawText: String = text,
)

@Immutable
data class VerseTafseer(
    val verseKey: VerseKey,
    val editionId: String,
    val editionName: String,
    val authorName: String,
    val text: String,
    val direction: TextDirection,
    val rawHtml: String = "",
    val groupVerseKey: String = verseKey.asKeyString(),
    val fromAyah: Int = verseKey.ayah,
    val toAyah: Int = verseKey.ayah,
)

@Immutable
data class WordStudyBundle(
    val verseKey: VerseKey,
    val irabWords: List<IrabWord>,
    val irabPassages: List<IrabPassage>,
    val gharibEntries: List<GharibEntry>,
    val rasmNotes: List<RasmNote>,
    val sources: List<WordStudySource>,
)

// ── User Collection & Adhkar (bayaan-models::content) ─────────────────────────

@Immutable
data class AdhkarCategory(
    val id: String,
    val title: String,
    val audioUrl: String?,
    val broadTags: List<String>,
    val dhikrCount: Int,
)

@Immutable
data class DhikrItem(
    val id: String,
    val categoryId: String,
    val categoryName: String,
    val arabic: String,
    val translation: String,
    val transliteration: String,
    val instruction: String,
    val repeatCount: Int,
    val audioUrl: String?,
    val audioFile: String?,
    val orderIndex: Int,
)

@Immutable
data class Bookmark(
    val id: String,
    val verseKey: VerseKey,
    val pageNumber: Int?,
    val folderId: String? = null,
    val label: String?,
    val createdAtMs: Long,
    val updatedAtMs: Long,
    /** The rewayah it was saved in. */
    val rewayah: RewayahId = RewayahId.HAFS,
    /** `S:A`, or `S:A:W` for a verse unit that starts inside a Hafs verse. */
    val anchor: String = verseKey.asKeyString(),
)

@Immutable
data class VerseNote(
    val id: String,
    val verseKey: VerseKey,
    val body: String,
    val tags: List<String>,
    val createdAtMs: Long,
    val updatedAtMs: Long,
    /** The rewayah it was saved in. */
    val rewayah: RewayahId = RewayahId.HAFS,
    /** Where it starts, as [Bookmark.anchor]. */
    val anchor: String = verseKey.asKeyString(),
    /** Every verse or verse unit it covers, each as [Bookmark.anchor]. */
    val anchors: List<String> = listOf(anchor),
)

@Immutable
data class VerseHighlight(
    val id: String,
    val verseKey: VerseKey,
    val wordFrom: Int?,
    val wordTo: Int?,
    val colorHex: String,
    val createdAtMs: Long,
    val updatedAtMs: Long,
    /** The rewayah it was saved in. */
    val rewayah: RewayahId = RewayahId.HAFS,
    /** As [Bookmark.anchor]. */
    val anchor: String = verseKey.asKeyString(),
)

// ── Audio & Reciters (bayaan-models::audio) ───────────────────────────────────

enum class RecitationStyle {
    MURATTAL,
    MUJAWWAD,
    MUALLIM,
    HADR,
    UNKNOWN,
}

@Immutable
data class ReciterRewayah(
    val id: String,
    val reciterId: String,
    val name: String,
    val rewayahId: RewayahId?,
    val style: RecitationStyle,
    val serverUrl: String,
    val surahTotal: Int,
    val surahList: List<Int>,
    /** Whether the recitation has verse timings, which playing single verses needs. */
    val hasTimestamps: Boolean = false,
    val timestampsSurahList: List<Int> = emptyList(),
)

@Immutable
data class Reciter(
    val id: String,
    val name: String,
    val nameArabic: String?,
    val imageUrl: String?,
    val rewayat: List<ReciterRewayah>,
)

enum class AudioSourceKind {
    MAIN,
    MUSHAF,
    ADHKAR,
    AMBIENT,
}

@Immutable
data class AudioTrack(
    val id: String,
    val source: AudioSourceKind,
    val title: String,
    val subtitle: String,
    val artist: String,
    val url: String,
    val localPath: String? = null,
    val artworkUrl: String? = null,
    val durationMs: Long? = null,
    val surah: Int? = null,
    val ayah: Int? = null,
    val reciterId: String? = null,
    val rewayahId: String? = null,
)

enum class PlaybackStatus {
    IDLE,
    LOADING,
    BUFFERING,
    PLAYING,
    PAUSED,
    ENDED,
    ERROR,
}

enum class RepeatMode {
    OFF,
    ONE,
    ALL,
    AYAH_RANGE,
}

@Immutable
data class PlaybackState(
    val activeSource: AudioSourceKind? = null,
    val status: PlaybackStatus = PlaybackStatus.IDLE,
    val currentTrack: AudioTrack? = null,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val playbackRate: Float = 1.0f,
    val repeatMode: RepeatMode = RepeatMode.OFF,
    val queueIndex: Int = 0,
    val queueLen: Int = 0,
    val errorMessage: String? = null,
)

@Immutable
data class LockScreenMetadata(
    val source: AudioSourceKind,
    val title: String,
    val artist: String,
    val album: String,
    val artworkUrl: String?,
    val durationMs: Long,
    val positionMs: Long,
    val isPlaying: Boolean,
    val playbackRate: Float,
    val canSkipNext: Boolean,
    val canSkipPrevious: Boolean,
)

@Immutable
data class VerseTimestampHit(
    val verseKey: VerseKey,
    val wordPosition: Int?,
    val startMs: Long,
    val endMs: Long,
)

// ── Theme & App Preferences (Projected from Rust FfiAppSettingsSnapshot) ──────

enum class MushafThemeMode(val displayName: String) {
    LIGHT("Light"),
    DARK("Dark"),
    SEPIA("Sepia"),
    PARCHMENT("Parchment"),
}

@Immutable
data class UserPreferences(
    val language: LanguageCode = LanguageCode.EN,
    val mushafScript: MushafScript = MushafScript.MADANI_1421,
    val rewayah: RewayahId = RewayahId.HAFS,
    val mushafTheme: MushafThemeMode = MushafThemeMode.PARCHMENT,
    val readingThemeId: String = "default",
    val darkReadingThemeId: String = "dark-default",
    val translationEditionId: String = DEFAULT_TRANSLATION_ID,
    val activeTranslationIds: List<String> = listOf(DEFAULT_TRANSLATION_ID),
    val tafseerEditionId: String = "169",
    val reciterId: String = "",
    val defaultRewayatId: String? = null,
    val followAlongEnabled: Boolean = true,
    val tajweedEnabled: Boolean = false,
    val rewayahHighlightsEnabled: Boolean = true,
    val allahNameHighlightColorKey: String? = null,
    val keepScreenAwake: Boolean = false,
    val arabicFontScale: Float = 1.0f,
    val translationFontScale: Float = 1.0f,
    val playbackSpeed: Float = 1.0f,
    val hapticsEnabled: Boolean = true,
    val analyticsConsent: Boolean = true,
)
