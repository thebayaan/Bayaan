package com.bayaan.nativeapp.data.bootstrap

import androidx.compose.runtime.Immutable
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import java.io.File
import kotlinx.serialization.Serializable

/** Top-level category directory inside APK `assets/` and `filesDir/bayaan_data/`. */
@Serializable
enum class AssetCategory(val dirName: String) {
    DATABASES("databases"),
    FONTS("fonts"),
    LOCALES("locales"),
    DATA("data"),
}

/**
 * Logical asset packs staged into the APK by `scripts/stage-android-assets.sh` and extracted
 * into `filesDir/bayaan_data/`.
 *
 * All on-demand downloads (QCF V4 per-page fonts, Surah MP3s, Translations, Tafaseer,
 * and dormant opt-in Tilawa models) are planned and verified exclusively by Rust's
 * `DownloadCoordinator` (`crates/bayaan-content/src/downloads.rs`).
 */
@Serializable
enum class AssetPackId(
    val displayName: String,
    val description: String,
    val isCoreRequired: Boolean,
) {
    CORE_BUNDLE(
        displayName = "Core Catalogs",
        description = "Surah index, Hisnul Muslim Adhkar (412 items & 425 MP3s), and bundled reciter catalog.",
        isCoreRequired = true,
    ),
    FONTS_CORE(
        displayName = "UI Typography",
        description = "Manrope and IBM Plex Sans Arabic UI typefaces.",
        isCoreRequired = true,
    ),
    LOCALES_ALL(
        displayName = "Shipped UI Locales (en / ar)",
        description = "English and Arabic UI localization bundles hydrated into Rust bayaan-i18n.",
        isCoreRequired = true,
    ),
    MUSHAF_HAFS(
        displayName = "Hafs Digital Khatt Mushaf & Search",
        description = "Core 604-page Hafs Mushaf layout, readings metadata, and Quran full-text search index.",
        isCoreRequired = true,
    ),
    FONTS_MUSHAF(
        displayName = "Mushaf Calligraphy Fonts",
        description = "Digital Khatt, IndoPak, Uthmanic Hafs, Scheherazade New, and Surah name fonts.",
        isCoreRequired = false,
    ),
    MUSHAF_REWAYAT_PACK(
        displayName = "Additional Rewayat (Warsh, Qalun, Duri, Susi, Shu'bah, Qunbul, Bazzi)",
        description = "Complete Digital Khatt word stores for all 7 non-Hafs Qira'at rewayat.",
        isCoreRequired = false,
    ),
    MUSHAF_INDOPAK(
        displayName = "Indo-Pak 15-Line Mushaf",
        description = "604-page Hafs-only Indo-Pak Mushaf word database and Digital Khatt IndoPak font.",
        isCoreRequired = false,
    ),
    MUSHAF_QCF(
        displayName = "QCF Madani Mushaf Pack",
        description = "604-page QCF layout metadata and page mapping catalog.",
        isCoreRequired = false,
    ),
    WORD_STUDY_CORE(
        displayName = "Word Study (Gharib, Rasm, Matching Ayahs, Mutashabihat, Themes)",
        description = "Offline lexical glosses, Uthmani orthography notes, similar verses, and ayah themes.",
        isCoreRequired = false,
    ),
    WORD_STUDY_IRAB(
        displayName = "I'rab Grammatical Analysis",
        description = "Complete Arabic grammatical analysis database for all 6,236 verses.",
        isCoreRequired = false,
    ),
    WBW_ENGLISH(
        displayName = "Word-by-Word (English)",
        description = "Offline English word-by-word translations and transliterations.",
        isCoreRequired = false,
    ),
    WBW_URDU(
        displayName = "Word-by-Word (Urdu)",
        description = "Offline Urdu word-by-word translation pack.",
        isCoreRequired = false,
    ),
    WBW_INDONESIAN(
        displayName = "Word-by-Word (Indonesian)",
        description = "Offline Indonesian word-by-word translation pack.",
        isCoreRequired = false,
    ),
    WBW_BENGALI(
        displayName = "Word-by-Word (Bengali)",
        description = "Offline Bengali word-by-word translation pack.",
        isCoreRequired = false,
    ),
    WBW_TURKISH(
        displayName = "Word-by-Word (Turkish)",
        description = "Offline Turkish word-by-word translation pack.",
        isCoreRequired = false,
    ),
    WBW_PERSIAN(
        displayName = "Word-by-Word (Persian)",
        description = "Offline Persian word-by-word translation pack.",
        isCoreRequired = false,
    ),
    WBW_HINDI(
        displayName = "Word-by-Word (Hindi)",
        description = "Offline Hindi word-by-word translation pack.",
        isCoreRequired = false,
    ),
    WBW_TAMIL(
        displayName = "Word-by-Word (Tamil)",
        description = "Offline Tamil word-by-word translation pack.",
        isCoreRequired = false,
    ),
    TIMESTAMPS(
        displayName = "Follow-Along Timestamps Archive",
        description = "Offline pre-packaged ayah recitation timing database.",
        isCoreRequired = false,
    ),
    HIFZ_ASR_TILAWA(
        displayName = "Live Recitation Model (Tilawa v1)",
        description = "Dormant opt-in on-device INT8 ONNX Quran recitation tracker and reference corpus.",
        isCoreRequired = false,
    ),
    HIFZ_ASR_JUDGE(
        displayName = "Second-Look Judge Model",
        description = "Dormant opt-in on-device Quran ASR verification model for recitation mistakes.",
        isCoreRequired = false,
    );

    companion object {
        fun forWbwLanguage(language: LanguageCode): AssetPackId? = when (language) {
            LanguageCode.EN -> WBW_ENGLISH
            LanguageCode.UR -> WBW_URDU
            LanguageCode.ID -> WBW_INDONESIAN
            LanguageCode.BN -> WBW_BENGALI
            LanguageCode.TR -> WBW_TURKISH
            LanguageCode.FA -> WBW_PERSIAN
            LanguageCode.HI -> WBW_HINDI
            LanguageCode.TA -> WBW_TAMIL
            else -> null
        }

        fun forNameOrNull(raw: String): AssetPackId? =
            entries.firstOrNull { it.name.equals(raw, ignoreCase = true) }
    }
}

/** Single extractable file entry described by `asset-manifest.json`. */
@Immutable
@Serializable
data class AssetEntry(
    val relativePath: String,
    val category: AssetCategory,
    val sha256: String? = null,
    val sizeBytes: Long = 0L,
    val packId: String = AssetPackId.CORE_BUNDLE.name,
    val required: Boolean = true,
    val remoteUrl: String? = null,
) {
    fun resolvedPackId(): AssetPackId =
        AssetPackId.forNameOrNull(packId) ?: AssetPackId.CORE_BUNDLE
}

/** Bundled APK asset manifest generated by `scripts/stage-android-assets.sh`. */
@Immutable
@Serializable
data class BundledAssetManifest(
    val bundleVersion: Int,
    val generatedAtIso: String? = null,
    val entries: List<AssetEntry> = emptyList(),
)

/** Persistent stamp written atomically after bundled extraction completes cleanly. */
@Immutable
@Serializable
data class BootstrapStamp(
    val bundleVersion: Int,
    val completedAtMs: Long,
    val verifiedFiles: Map<String, String> = emptyMap(),
)

/** Lifecycle phases reported via [AssetBootstrapManager.state]. */
enum class BootstrapPhase {
    IDLE,
    CHECKING_STORAGE,
    EXTRACTING_BUNDLED,
    VERIFYING,
    DOWNLOADING_PACK,
    READY,
    ERROR,
}

/** Immutable progress snapshot for first-launch extraction and warm-launch verification. */
@Immutable
data class BootstrapState(
    val phase: BootstrapPhase = BootstrapPhase.IDLE,
    val progress: Float = 0f,
    val currentAsset: String? = null,
    val extractedCount: Int = 0,
    val totalCount: Int = 0,
    val bytesProcessed: Long = 0L,
    val totalBytes: Long = 0L,
    val activePackId: AssetPackId? = null,
    val installedPacks: Set<AssetPackId> = emptySet(),
    val missingOptionalPacks: Set<AssetPackId> = emptySet(),
    val errorMessage: String? = null,
    /**
     * True strictly when this bootstrap run extracted one or more new/updated files onto disk,
     * including a run that then ended in [BootstrapPhase.ERROR].
     */
    val didExtractNewFiles: Boolean = false,
) {
    val isReady: Boolean get() = phase == BootstrapPhase.READY
    val isBusy: Boolean
        get() = phase == BootstrapPhase.CHECKING_STORAGE ||
            phase == BootstrapPhase.EXTRACTING_BUNDLED ||
            phase == BootstrapPhase.VERIFYING ||
            phase == BootstrapPhase.DOWNLOADING_PACK
}

/** Describes an optional pack and its constituent files inside `bayaan_data/`. */
@Immutable
data class OptionalPackDescriptor(
    val id: AssetPackId,
    val estimatedBytes: Long,
    val files: List<AssetEntry>,
)

/**
 * Strongly-typed directory layout separating read-only extracted APK assets (`filesDir/bayaan_data/`)
 * from user-writable `origin/develop` RN v2 compatible `documentsDir` (`context.filesDir`):
 *
 * - Read-only APK bundle (`rootDir` = `filesDir/bayaan_data/`): `databases/`, `fonts/`, `locales/`,
 *   `data/`, `audio/ambient/`, `audio/adhkar/`, `reciter-images/`, `adhkar-images/`.
 * - Writable user storage (`documentsDir` = `filesDir/`): `qcf-fonts/p{page}-v4.ttf`,
 *   `user-recitations/`, `<padded3>_<reciterId>[_<rewayatId>].mp3`, `bayaan_user.db`.
 */
class BayaanDataPaths(
    val rootDir: File,
    val documentsDir: File = rootDir.parentFile ?: rootDir,
) {
    val databasesDir: File get() = File(rootDir, AssetCategory.DATABASES.dirName)
    val mushafDir: File get() = File(databasesDir, "mushaf")
    val digitalKhattDir: File get() = File(mushafDir, "digitalkhatt")
    val legacyIndoPakDir: File get() = File(File(mushafDir, "legacy"), "indopak")
    val qcfDir: File get() = File(mushafDir, "qcf")
    val wbwDir: File get() = File(databasesDir, "wbw")
    val wbwOverlayDir: File get() = File(databasesDir, "wbw_overlays")
    val fontsDir: File get() = File(rootDir, AssetCategory.FONTS.dirName)
    val localesDir: File get() = File(rootDir, AssetCategory.LOCALES.dirName)
    val dataDir: File get() = File(rootDir, AssetCategory.DATA.dirName)

    /** Top-level staged media/image directories produced by `scripts/stage-android-assets.sh`. */
    val audioDir: File get() = File(rootDir, "audio")
    val ambientAudioDir: File get() = File(audioDir, "ambient")
    val adhkarAudioDir: File get() = File(audioDir, "adhkar")
    val reciterImagesDir: File get() = File(rootDir, "reciter-images")
    val adhkarImagesDir: File get() = File(rootDir, "adhkar-images")

    /** Canonical RN v2 compatible writable paths under `documentsDir` (`context.filesDir`). */
    val qcfFontsDir: File get() = File(documentsDir, "qcf-fonts")
    val userRecitationsDir: File get() = File(documentsDir, "user-recitations")

    /** Alias for [qcfFontsDir] preserving compatibility with font loaders. */
    val qcfFontCacheDir: File get() = qcfFontsDir

    val stampFile: File get() = File(rootDir, "bootstrap_stamp.json")

    fun resolve(relativePath: String): File {
        val sanitized = sanitizeRelativePath(relativePath)
        return File(rootDir, sanitized)
    }

    fun databaseFile(filename: String): File = File(databasesDir, filename)

    fun rewayahWordsDb(rewayah: RewayahId): File =
        File(digitalKhattDir, rewayah.wordsDbFilename)

    fun wbwDb(language: LanguageCode): File =
        File(wbwDir, "wbw-${language.bcp47}.db")

    fun fontFile(filename: String): File = File(fontsDir, filename)

    fun localeFile(language: LanguageCode, namespace: String): File =
        File(File(localesDir, language.bcp47), "$namespace.json")

    fun dataFile(filename: String): File = File(dataDir, filename)

    fun ambientAudioFile(filename: String): File = File(ambientAudioDir, filename)

    fun adhkarAudioFile(filename: String): File = File(adhkarAudioDir, filename)

    fun reciterImageFile(filename: String): File = File(reciterImagesDir, filename)

    fun adhkarImageFile(filename: String): File = File(adhkarImagesDir, filename)

    fun ensureBaseDirectories() {
        listOf(
            rootDir,
            databasesDir,
            mushafDir,
            digitalKhattDir,
            legacyIndoPakDir,
            qcfDir,
            wbwDir,
            wbwOverlayDir,
            fontsDir,
            localesDir,
            dataDir,
            audioDir,
            ambientAudioDir,
            adhkarAudioDir,
            reciterImagesDir,
            adhkarImagesDir,
            qcfFontsDir,
            userRecitationsDir,
        ).forEach { dir ->
            if (!dir.exists()) {
                dir.mkdirs()
            }
        }
    }

    companion object {
        const val ROOT_DIR_NAME: String = "bayaan_data"

        /**
         * Guards against path traversal (`..`, absolute paths, backslashes) when resolving
         * manifest paths inside `bayaan_data/`.
         */
        fun sanitizeRelativePath(relativePath: String): String {
            val normalized = relativePath.replace('\\', '/').trimStart('/')
            require(normalized.isNotBlank()) { "Asset relative path must not be blank" }
            val segments = normalized.split('/')
            require(segments.none { it.isEmpty() || it == "." || it == ".." }) {
                "Unsafe asset relative path: $relativePath"
            }
            return segments.joinToString("/")
        }
    }
}

/**
 * Local file layout descriptors for verifying which APK-staged packs exist inside `bayaan_data/`.
 * Contains zero hardcoded download URLs or SHA-256 verification business logic — all network
 * downloads and integrity checks are owned by Rust `DownloadCoordinator`.
 */
object BayaanOptionalPackCatalog {
    fun buildCatalog(): Map<AssetPackId, OptionalPackDescriptor> {
        fun entry(
            relPath: String,
            category: AssetCategory,
            packId: AssetPackId,
            sizeBytes: Long,
        ): AssetEntry = AssetEntry(
            relativePath = relPath,
            category = category,
            sha256 = null,
            sizeBytes = sizeBytes,
            packId = packId.name,
            required = false,
            remoteUrl = null,
        )

        val packs = listOf(
            OptionalPackDescriptor(
                id = AssetPackId.FONTS_MUSHAF,
                estimatedBytes = 9_100_000L,
                files = listOf(
                    entry("fonts/DigitalKhattQuranicV1.otf", AssetCategory.FONTS, AssetPackId.FONTS_MUSHAF, 2_612_420L),
                    entry("fonts/DigitalKhattFont.otf", AssetCategory.FONTS, AssetPackId.FONTS_MUSHAF, 2_396_336L),
                    entry("fonts/UthmanicHafs1Ver18.ttf", AssetCategory.FONTS, AssetPackId.FONTS_MUSHAF, 242_000L),
                    entry("fonts/ScheherazadeNew-Regular.ttf", AssetCategory.FONTS, AssetPackId.FONTS_MUSHAF, 310_000L),
                    entry("fonts/ScheherazadeNew-Bold.ttf", AssetCategory.FONTS, AssetPackId.FONTS_MUSHAF, 570_000L),
                    entry("fonts/quran-common.ttf", AssetCategory.FONTS, AssetPackId.FONTS_MUSHAF, 125_444L),
                    entry("fonts/surah-name-v4.ttf", AssetCategory.FONTS, AssetPackId.FONTS_MUSHAF, 215_592L),
                    entry("fonts/surah-name-qcf.ttf", AssetCategory.FONTS, AssetPackId.FONTS_MUSHAF, 1_125_252L),
                    entry("fonts/surah-name-v2.ttf", AssetCategory.FONTS, AssetPackId.FONTS_MUSHAF, 580_388L),
                ),
            ),
            OptionalPackDescriptor(
                id = AssetPackId.MUSHAF_REWAYAT_PACK,
                estimatedBytes = 23_200_000L,
                files = listOf(
                    entry("databases/mushaf/digitalkhatt/dk_words_warsh.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_REWAYAT_PACK, 3_350_000L),
                    entry("databases/mushaf/digitalkhatt/dk_words_qaloon.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_REWAYAT_PACK, 3_350_000L),
                    entry("databases/mushaf/digitalkhatt/dk_words_doori.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_REWAYAT_PACK, 3_350_000L),
                    entry("databases/mushaf/digitalkhatt/dk_words_soosi.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_REWAYAT_PACK, 3_350_000L),
                    entry("databases/mushaf/digitalkhatt/dk_words_shouba.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_REWAYAT_PACK, 3_250_000L),
                    entry("databases/mushaf/digitalkhatt/dk_words_qumbul.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_REWAYAT_PACK, 3_350_000L),
                    entry("databases/mushaf/digitalkhatt/dk_words_bazzi.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_REWAYAT_PACK, 3_350_000L),
                ),
            ),
            OptionalPackDescriptor(
                id = AssetPackId.MUSHAF_INDOPAK,
                estimatedBytes = 6_321_496L,
                files = listOf(
                    entry("databases/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_INDOPAK, 241_664L),
                    entry("databases/mushaf/legacy/indopak/indopak-nastaleeq.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_INDOPAK, 3_510_272L),
                    entry("fonts/DigitalKhattIndoPak.otf", AssetCategory.FONTS, AssetPackId.MUSHAF_INDOPAK, 2_569_560L),
                ),
            ),
            OptionalPackDescriptor(
                id = AssetPackId.MUSHAF_QCF,
                estimatedBytes = 4_900_000L,
                files = listOf(
                    entry("databases/mushaf/qcf/qpc-mushaf-layout.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_QCF, 245_000L),
                    entry("databases/mushaf/qcf/qpc-quran-script.db", AssetCategory.DATABASES, AssetPackId.MUSHAF_QCF, 2_400_000L),
                    entry("data/qcf-pages.json", AssetCategory.DATA, AssetPackId.MUSHAF_QCF, 2_200_000L),
                ),
            ),
            OptionalPackDescriptor(
                id = AssetPackId.WORD_STUDY_CORE,
                estimatedBytes = 1_700_000L,
                files = listOf(
                    entry("databases/gharib-v1.db", AssetCategory.DATABASES, AssetPackId.WORD_STUDY_CORE, 650_000L),
                    entry("databases/rasm-v1.db", AssetCategory.DATABASES, AssetPackId.WORD_STUDY_CORE, 480_000L),
                    entry("databases/matching-ayah.db", AssetCategory.DATABASES, AssetPackId.WORD_STUDY_CORE, 130_000L),
                    entry("databases/mutashabihat.db", AssetCategory.DATABASES, AssetPackId.WORD_STUDY_CORE, 300_000L),
                    entry("databases/ayah-themes.db", AssetCategory.DATABASES, AssetPackId.WORD_STUDY_CORE, 130_000L),
                ),
            ),
            OptionalPackDescriptor(
                id = AssetPackId.WORD_STUDY_IRAB,
                estimatedBytes = 19_800_000L,
                files = listOf(
                    entry("databases/irab-v2.db", AssetCategory.DATABASES, AssetPackId.WORD_STUDY_IRAB, 19_800_000L),
                ),
            ),
            OptionalPackDescriptor(
                id = AssetPackId.WBW_ENGLISH,
                estimatedBytes = 8_500_000L,
                files = listOf(
                    entry("databases/wbw/wbw-en.db", AssetCategory.DATABASES, AssetPackId.WBW_ENGLISH, 8_500_000L),
                ),
            ),
            OptionalPackDescriptor(
                id = AssetPackId.TIMESTAMPS,
                estimatedBytes = 42_000_000L,
                files = listOf(
                    entry("databases/timestamps.db", AssetCategory.DATABASES, AssetPackId.TIMESTAMPS, 42_000_000L),
                ),
            ),
        )
        return packs.associateBy { it.id }
    }
}
