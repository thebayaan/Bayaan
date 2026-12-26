package com.bayaan.nativeapp.core

import android.content.Context
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAssetLoadReport
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.DataOutputStream
import java.io.File
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers

/**
 * Shared live host-JNI test harness mounting the real staged parity assets directory
 * (`BAYAAN_TEST_ASSETS_DIR`, `/cache/staged-assets/bayaan_data` on Modal, or the app module's own
 * `src/main/assets` filled by `scripts/stage-android-assets.sh`) into a real [BayaanEngine] +
 * [RustBayaanRepository] with an isolated temporary WAL `UserDb`.
 */
class StagedRustSession(
    val assetsDir: File,
    val userDbFile: File,
    val documentsDir: File,
    val nativeEngine: UniFfiBayaanNativeEngine,
    val repository: RustBayaanRepository,
    val hydrationReport: FfiAssetLoadReport,
) : Closeable {
    override fun close() {
        runCatching { repository.close() }
        runCatching { nativeEngine.close() }
    }
}

object StagedRustTestHarness {

    /** Resolves the staged assets: an explicit override, the Modal mount, then this checkout. */
    fun resolveStagedAssetsDir(): File {
        val candidates = listOfNotNull(
            System.getenv("BAYAAN_TEST_ASSETS_DIR")?.takeIf { it.isNotBlank() }?.let(::File),
            File("/cache/staged-assets/bayaan_data"),
            File("src/main/assets"),
        )
        return candidates.firstOrNull { it.isDirectory && File(it, "databases").isDirectory }
            ?: error(
                "Staged parity assets not found! Checked: ${candidates.map { it.absolutePath }}. " +
                    "Run ./scripts/stage-android-assets.sh or set BAYAAN_TEST_ASSETS_DIR to a staged copy.",
            )
    }

    /**
     * Opens a live [BayaanEngine.openFast], runs full [BayaanEngine.hydrateBackground], hydrates
     * [RustQuranMetadata], and optionally seeds bundled translation/tafseer editions via Rust
     * `importTranslationJson` / `importTafseerChapterJson` if not already loaded on disk.
     */
    fun openHydratedSession(
        tempRoot: File,
        ioDispatcher: CoroutineDispatcher = Dispatchers.Unconfined,
        scope: CoroutineScope? = null,
        seedSampleTranslationsAndTafseer: Boolean = true,
    ): StagedRustSession {
        val assetsDir = resolveStagedAssetsDir()
        val docsDir = File(tempRoot, "docs").apply { mkdirs() }
        val userDbFile = File(docsDir, "bayaan_user.db")

        val rawEngine = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        val nativeEngine = UniFfiBayaanNativeEngine(
            initialEngine = rawEngine,
            assetsRootDir = assetsDir,
        )
        val report = nativeEngine.hydrateBackground(null)
        RustQuranMetadata.hydrate(nativeEngine)

        if (seedSampleTranslationsAndTafseer) {
            ensureSampleTranslationsAndTafseerImported(rawEngine)
        }

        val repository = RustBayaanRepository(
            nativeEngine = nativeEngine,
            documentsDir = docsDir,
            ioDispatcher = ioDispatcher,
            scope = scope,
        )
        return StagedRustSession(
            assetsDir = assetsDir,
            userDbFile = userDbFile,
            documentsDir = docsDir,
            nativeEngine = nativeEngine,
            repository = repository,
            hydrationReport = report,
        )
    }

    /**
     * Copies real staged Mushaf & reading fonts (`DigitalKhattFont.otf`, `DigitalKhattQuranicV1.otf`,
     * `DigitalKhattIndoPak.otf`, `UthmanicHafs1Ver18.ttf`, `ScheherazadeNew-*.ttf`, `surah_names.ttf`,
     * etc.) from [assetsDir] into Robolectric's `context.filesDir/bayaan_data/fonts` so Compose &
     * Android `Canvas` render genuine calligraphy in Roborazzi snapshots.
     */
    fun stageFontsIntoContext(context: Context, assetsDir: File = resolveStagedAssetsDir()) {
        val srcFonts = File(assetsDir, "fonts")
        if (!srcFonts.isDirectory) return
        val dstFonts = File(context.filesDir, "bayaan_data/fonts").apply { mkdirs() }
        srcFonts.listFiles()?.forEach { font ->
            if (font.isFile && font.length() > 0L) {
                val target = File(dstFonts, font.name)
                if (!target.isFile || target.length() != font.length()) {
                    font.copyTo(target, overwrite = true)
                }
            }
        }
    }

    /**
     * Ensures real Rust `TranslationEngine` (`saheeh`, `clear-quran`) and `TafseerEngine`
     * (`169` Ibn Kathir, `16` Al-Muyassar) have real SQLite rows populated through Rust's
     * own JSON importers & HTML AST section parser (`parse_tafseer_sections`).
     */
    fun ensureSampleTranslationsAndTafseerImported(engine: BayaanEngine) {
        val existingSaheeh = runCatching {
            engine.getVerseTranslations(1u, 1u, listOf("saheeh"))
        }.getOrDefault(emptyList())
        if (existingSaheeh.isEmpty()) {
            val saheehJson = """
                {
                  "1:1": {
                    "t": "In the name of Allah, the Entirely Merciful, the Especially Merciful.<sup foot_note=1>1</sup>",
                    "f": {"1": "Ar-Rahman and Ar-Rahim are two names derived from ar-Rahmah (mercy)."}
                  },
                  "1:2": {
                    "t": "[All] praise is [due] to Allah, Lord of the worlds -",
                    "f": {}
                  },
                  "1:3": {
                    "t": "The Entirely Merciful, the Especially Merciful,",
                    "f": {}
                  },
                  "1:4": {
                    "t": "Sovereign of the Day of Recompense.",
                    "f": {}
                  },
                  "1:5": {
                    "t": "It is You we worship and You we ask for help.",
                    "f": {}
                  },
                  "1:6": {
                    "t": "Guide us to the straight path -",
                    "f": {}
                  },
                  "1:7": {
                    "t": "The path of those upon whom You have bestowed favor, not of those who have evoked [Your] anger or of those who are astray.",
                    "f": {}
                  },
                  "2:1": {
                    "t": "Alif, Lam, Meem.",
                    "f": {}
                  },
                  "2:2": {
                    "t": "This is the Book about which there is no doubt, a guidance for those conscious of Allah -",
                    "f": {}
                  },
                  "2:255": {
                    "t": "Allah - there is no deity except Him, the Ever-Living, the Self-Sustaining. Neither drowsiness overtakes Him nor sleep.",
                    "f": {"1": "Ayat al-Kursi, the greatest verse of the Quran."}
                  }
                }
            """.trimIndent()
            engine.importTranslationJson("saheeh", saheehJson)
        }

        val existingClear = runCatching {
            engine.getVerseTranslations(1u, 1u, listOf("clear-quran"))
        }.getOrDefault(emptyList())
        if (existingClear.isEmpty()) {
            val clearJson = """
                {
                  "translations": [
                    {"text": "In the Name of Allah—the Most Compassionate, Most Merciful."},
                    {"text": "All praise is for Allah—Lord of all worlds,"},
                    {"text": "the Most Compassionate, Most Merciful,"},
                    {"text": "Master of the Day of Judgment."},
                    {"text": "You alone we worship and You alone we ask for help."},
                    {"text": "Guide us along the Straight Path,"},
                    {"text": "the Path of those You have blessed—not those You are displeased with, or those who are astray."},
                    {"text": "Alif-Lam-Meem."},
                    {"text": "This is the Book! There is no doubt about it—a guide for those mindful of Allah."}
                  ]
                }
            """.trimIndent()
            engine.importTranslationJson("clear-quran", clearJson)
        }

        val existingIbnKathir1 = runCatching {
            engine.getVerseTafaseer(1u, 1u, listOf("169"))
        }.getOrDefault(emptyList())
        if (existingIbnKathir1.isEmpty()) {
            val chapter1Json = """
                [
                  {
                    "s": 1,
                    "f": 1,
                    "t": 1,
                    "text": "<h2>The Virtue of Al-Fatihah</h2><p><span class=\"blue\">Narrated Abu Sa'id Al-Mu'alla:</span> The Prophet said: <span class=\"red\">Al-Fatihah is the Mother of the Quran.</span> <span class=\"arabic qpc-hafs\">بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ</span> <span class=\"brown\">(Sahih al-Bukhari)</span></p><p>Every important matter begins in the name of Allah.</p>"
                  },
                  {
                    "s": 1,
                    "f": 2,
                    "t": 4,
                    "text": "<h2>Praise Belongs to Allah</h2><p>Al-Hamd encompasses gratitude and praise for Allah, Lord of all creation, Sovereign of the Day of Recompense.</p>"
                  }
                ]
            """.trimIndent()
            engine.importTafseerChapterJson("169", 1u, chapter1Json)

            val chapter2Json = """
                [
                  {
                    "s": 2,
                    "f": 255,
                    "t": 255,
                    "text": "<h2>The Virtues of Ayat Al-Kursi</h2><p>Narrated Ubayy ibn Ka'b that the Messenger of Allah affirmed Ayat al-Kursi is the greatest Ayah in the Book of Allah.</p><blockquote>ٱللَّهُ لَآ إِلَٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ</blockquote>"
                  }
                ]
            """.trimIndent()
            engine.importTafseerChapterJson("169", 2u, chapter2Json)

            val muyassarCh1 = """
                [
                  {
                    "s": 1,
                    "f": 1,
                    "t": 1,
                    "text": "<p>أبتدئ قراءة القرآن باسم الله مستعيناً به، الله علم على الرب تبارك وتعالى.</p>"
                  }
                ]
            """.trimIndent()
            engine.importTafseerChapterJson("16", 1u, muyassarCh1)
        }
    }

    /**
     * Builds a spec-compliant minimal TrueType (`0x00010000`) sfnt binary containing `COLR`,
     * `CPAL` (version 0, 1 palette with 4 BGRA colors including black ink & Tajweed hues),
     * and `head` tables (with valid table checksums and `checkSumAdjustment`) so Rust
     * `patchQcfFontVariant` can be tested across `"v4"`, `"v4-dark"`, and `"v4-mono"`.
     */
    fun buildSyntheticColrCpalTtfBytes(): ByteArray {
        // Minimal 54-byte head table (padded to 56)
        val headTable = ByteArray(54)
        // majorVersion=1, minorVersion=0
        headTable[1] = 1
        // magicNumber = 0x5F0F3CF5 at offset 12
        headTable[12] = 0x5F
        headTable[13] = 0x0F
        headTable[14] = 0x3C
        headTable[15] = 0xF5.toByte()
        // unitsPerEm = 1000 at offset 18
        headTable[18] = 0x03
        headTable[19] = 0xE8.toByte()

        // Minimal 14-byte COLR v0 header (0 base glyph records, 0 layer records)
        val colrTable = ByteArray(14)

        // Valid CPAL v0 table with 2 palettes (matching real QCF 1440 v4 light + dark palettes):
        // 12-byte header + 2 * 2-byte colorRecordIndices [0, 4] + 8 BGRA colors (32 bytes) = 48 bytes
        val cpalBaos = ByteArrayOutputStream()
        DataOutputStream(cpalBaos).use { dos ->
            dos.writeShort(0) // version = 0
            dos.writeShort(4) // numPaletteEntries = 4
            dos.writeShort(2) // numPalettes = 2 (palette 0 = light, palette 1 = dark)
            dos.writeShort(8) // numColorRecords = 8
            dos.writeInt(16) // offsetFirstColorRecord = 12 + 2*2
            dos.writeShort(0) // colorRecordIndices[0] = 0 (light palette)
            dos.writeShort(4) // colorRecordIndices[1] = 4 (dark palette)
            // Palette 0 (Light mode):
            // Color 0: dark ink (BGRA: B=0x00, G=0x00, R=0x00, A=0xFF)
            dos.write(byteArrayOf(0x00, 0x00, 0x00, 0xFF.toByte()))
            // Color 1: Tajweed Ghunnah (BGRA)
            dos.write(byteArrayOf(0x00, 0x6B, 0xD5.toByte(), 0xFF.toByte()))
            // Color 2: Tajweed Qalqalah (BGRA)
            dos.write(byteArrayOf(0xC8.toByte(), 0x5A, 0x00, 0xFF.toByte()))
            // Color 3: Tajweed Madd (BGRA)
            dos.write(byteArrayOf(0x1C, 0x1C, 0x90.toByte(), 0xFF.toByte()))
            // Palette 1 (Dark mode):
            // Color 4: crisp white ink (BGRA: B=0xFF, G=0xFF, R=0xFF, A=0xFF)
            dos.write(byteArrayOf(0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte()))
            // Color 5: bright Ghunnah (BGRA)
            dos.write(byteArrayOf(0x50, 0x9E.toByte(), 0xFF.toByte(), 0xFF.toByte()))
            // Color 6: bright Qalqalah (BGRA)
            dos.write(byteArrayOf(0xFF.toByte(), 0xB8.toByte(), 0x64, 0xFF.toByte()))
            // Color 7: bright Madd (BGRA)
            dos.write(byteArrayOf(0x6E, 0x6E, 0xFF.toByte(), 0xFF.toByte()))
        }
        val cpalTable = cpalBaos.toByteArray()

        // Tables sorted alphabetically by tag as required by OpenType spec: COLR, CPAL, head
        val tables = listOf(
            "COLR" to colrTable,
            "CPAL" to cpalTable,
            "head" to headTable,
        )
        val headerSize = 12 + tables.size * 16
        var offset = headerSize
        val tableMeta = tables.map { (tag, bytes) ->
            val paddedLen = (bytes.size + 3) and 3.inv()
            val entryOffset = offset
            offset += paddedLen
            Triple(tag, bytes, entryOffset)
        }

        val out = ByteArray(offset)
        // sfntVersion = 0x00010000
        out[0] = 0x00
        out[1] = 0x01
        out[2] = 0x00
        out[3] = 0x00
        // numTables = 3
        out[4] = 0x00
        out[5] = tables.size.toByte()
        // searchRange = 32, entrySelector = 1, rangeShift = 16
        out[7] = 32
        out[9] = 1
        out[11] = 16

        fun writeU32Be(buf: ByteArray, pos: Int, value: Long) {
            buf[pos] = ((value ushr 24) and 0xFF).toByte()
            buf[pos + 1] = ((value ushr 16) and 0xFF).toByte()
            buf[pos + 2] = ((value ushr 8) and 0xFF).toByte()
            buf[pos + 3] = (value and 0xFF).toByte()
        }

        fun calcChecksum(buf: ByteArray, start: Int, len: Int): Long {
            var sum = 0L
            val padded = (len + 3) and 3.inv()
            var i = 0
            while (i < padded) {
                val b0 = (buf.getOrElse(start + i) { 0 }.toInt() and 0xFF).toLong() shl 24
                val b1 = (buf.getOrElse(start + i + 1) { 0 }.toInt() and 0xFF).toLong() shl 16
                val b2 = (buf.getOrElse(start + i + 2) { 0 }.toInt() and 0xFF).toLong() shl 8
                val b3 = (buf.getOrElse(start + i + 3) { 0 }.toInt() and 0xFF).toLong()
                sum = (sum + (b0 or b1 or b2 or b3)) and 0xFFFF_FFFFL
                i += 4
            }
            return sum
        }

        var headOff = 0
        tableMeta.forEachIndexed { idx, (tag, bytes, tblOff) ->
            System.arraycopy(bytes, 0, out, tblOff, bytes.size)
            if (tag == "head") headOff = tblOff
            val rec = 12 + idx * 16
            for (c in 0 until 4) out[rec + c] = tag[c].code.toByte()
            val csum = calcChecksum(out, tblOff, bytes.size)
            writeU32Be(out, rec + 4, csum)
            writeU32Be(out, rec + 8, tblOff.toLong())
            writeU32Be(out, rec + 12, bytes.size.toLong())
        }

        // Write head.checkSumAdjustment at headOff + 8
        val wholeChecksum = calcChecksum(out, 0, out.size)
        val adjustment = (0xB1B0_AFBAL - wholeChecksum) and 0xFFFF_FFFFL
        writeU32Be(out, headOff + 8, adjustment)
        return out
    }
}
