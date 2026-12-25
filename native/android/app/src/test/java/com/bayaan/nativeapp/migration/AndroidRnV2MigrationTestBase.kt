// @ai-generated
package com.bayaan.nativeapp.migration

import android.app.Application
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.zip.CRC32
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Before
import org.junit.Rule
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Builds the files that the React Native app leaves on a device. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
abstract class AndroidRnV2MigrationTestBase {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    protected lateinit var context: Context

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
            .edit().clear().commit()
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.I18N_UTIL_PREFS_NAME, Context.MODE_PRIVATE)
            .edit().clear().commit()
    }

    protected data class SeededAndroidSandbox(
        val rkStorageFile: File,
        val mergedMp3File: File,
        val allImmutableLegacyFiles: List<File>,
    )

    protected fun seedFullAndroidSandbox(context: Context): SeededAndroidSandbox {
        val filesDir = context.filesDir.apply { mkdirs() }
        val sqliteDir = File(filesDir, AndroidLegacyMigrationDiscovery.SQLITE_SUBDIR).apply { mkdirs() }
        val mmkvDir = File(filesDir, AndroidLegacyMigrationDiscovery.MMKV_SUBDIR).apply { mkdirs() }
        val rkFile = context.getDatabasePath(AndroidLegacyMigrationDiscovery.RK_STORAGE_DB_NAME)
        rkFile.parentFile?.mkdirs()

        val immutableFiles = mutableListOf<File>()

        // ── A. All 8 legacy Expo SQLite DBs in <filesDir>/SQLite/ ──

        // 1. verse-annotations.db (pre-v2.3 schema without rewayah_id + orphan notes_new with 'shouba')
        val verseAnnotationsDb = File(sqliteDir, "verse-annotations.db")
        executeSqlite(
            verseAnnotationsDb,
            """
            CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, verse_keys TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE notes_new (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, verse_keys TEXT, rewayah_id TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL);
            INSERT INTO bookmarks VALUES ('bm-1', '2:255', 2, 255, 1730000000);
            INSERT INTO bookmarks VALUES ('bm-2', '18:10:2', 18, 10, 1730000001000);
            INSERT INTO notes VALUES ('note-1', '2:255', 2, 255, 'Ayat al-Kursi reflection', '2:255,2:256', 1730000100, 1730000200);
            INSERT INTO notes_new VALUES ('note-orphan', '36:1', 36, 1, 'Recovered orphan note', NULL, 'shouba', 1730000300000, 1730000300000);
            INSERT INTO highlights VALUES ('hl-1', '1:1', 1, 1, 'yellow', 1730000400000);
            INSERT INTO highlights VALUES ('hl-2', '112:1', 112, 1, 'purple', 1730000405000);
            """.trimIndent(),
        )
        immutableFiles += verseAnnotationsDb

        // 2. playlists.db (with RECITER_MERGES source ID)
        val playlistsDb = File(sqliteDir, "playlists.db")
        executeSqlite(
            playlistsDb,
            """
            CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL, user_recitation_id TEXT);
            INSERT INTO user_playlists VALUES ('pl-1', 'Fajr Favorites', 'Calm recitations', '#2E7D32', 1730001000000, 1730001000000);
            INSERT INTO playlist_items VALUES ('pi-1', 'pl-1', '18', '$MERGED_FROM_ID', 'rw-hafs', 0, 1730001001000, NULL);
            INSERT INTO playlist_items VALUES ('pi-2', 'pl-1', '67', 'rec-alafasy', 'rw-alafasy', 1, 1730001002000, NULL);
            """.trimIndent(),
        )
        immutableFiles += playlistsDb

        // 3. adhkar.db
        val adhkarDb = File(sqliteDir, "adhkar.db")
        executeSqlite(
            adhkarDb,
            """
            CREATE TABLE dhikr_favorites (dhikr_id TEXT PRIMARY KEY, created_at INTEGER);
            CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER NOT NULL, last_updated INTEGER);
            INSERT INTO dhikr_favorites VALUES ('morning-1', 1730002000000);
            INSERT INTO dhikr_counts VALUES ('morning:morning-1', 33, 1730002000000);
            """.trimIndent(),
        )
        immutableFiles += adhkarDb

        // 4. uploads.db (older schema without style/recording_type + merged reciter + legacy 'qaloon')
        val uploadsDb = File(sqliteDir, "uploads.db")
        executeSqlite(
            uploadsDb,
            """
            CREATE TABLE custom_reciters (id TEXT PRIMARY KEY, name TEXT NOT NULL, image_uri TEXT, created_at INTEGER NOT NULL);
            CREATE TABLE uploaded_recitations (id TEXT PRIMARY KEY, file_path TEXT NOT NULL, original_filename TEXT NOT NULL, duration REAL, date_added INTEGER NOT NULL, type TEXT, surah_number INTEGER, start_verse INTEGER, end_verse INTEGER, title TEXT, category TEXT, reciter_id TEXT, custom_reciter_id TEXT, is_personal INTEGER, rewayah TEXT);
            INSERT INTO custom_reciters VALUES ('cr-1', 'Local Imam', NULL, 1730003000000);
            INSERT INTO uploaded_recitations VALUES ('up-1', 'file:///data/user/0/com.bayaan.app/files/user-recitations/taraweeh_01.m4a', 'taraweeh_01.m4a', 185.5, 1730003005000, 'surah', 1, 1, 7, 'Al-Fatihah Live', NULL, '$MERGED_FROM_ID', 'cr-1', 0, 'qaloon');
            """.trimIndent(),
        )
        immutableFiles += uploadsDb

        // 5. recitation-log.db (v4 schema with `added` discriminator)
        val recitationLogDb = File(sqliteDir, "recitation-log.db")
        executeSqlite(
            recitationLogDb,
            """
            CREATE TABLE takes (id TEXT PRIMARY KEY, purpose TEXT NOT NULL, started_at INTEGER NOT NULL, ended_at INTEGER NOT NULL, hidden INTEGER NOT NULL, stop_reason TEXT NOT NULL, ayat_count INTEGER NOT NULL, flag_count INTEGER NOT NULL, peek_count INTEGER NOT NULL, stall_count INTEGER NOT NULL, payload TEXT NOT NULL);
            CREATE TABLE take_ayat (take_id TEXT NOT NULL, ordinal INTEGER NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, recited INTEGER NOT NULL, hidden INTEGER NOT NULL, flags INTEGER NOT NULL, peeks INTEGER NOT NULL, stalls INTEGER NOT NULL, recited_at INTEGER NOT NULL);
            CREATE TABLE word_results (take_id TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, word INTEGER NOT NULL, result TEXT NOT NULL, kind TEXT, hidden INTEGER NOT NULL, at INTEGER NOT NULL, added INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE dismissed_flags (key TEXT PRIMARY KEY, kind TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, word INTEGER NOT NULL, dismissed_at INTEGER NOT NULL);
            INSERT INTO takes VALUES ('take-1', 'practice', 1730004000000, 1730004060000, 1, 'completed', 1, 1, 0, 0, '{}');
            INSERT INTO take_ayat VALUES ('take-1', 0, 1, 1, 1, 1, 1, 0, 0, 1730004010000);
            INSERT INTO word_results VALUES ('take-1', 1, 1, 1, 'ok', NULL, 1, 1730004011000, 0);
            INSERT INTO word_results VALUES ('take-1', 1, 1, 1, 'flag', 'addition', 1, 1730004012000, 1);
            INSERT INTO dismissed_flags VALUES ('1:1:1:addition', 'addition', 1, 1, 1, 1730004020000);
            """.trimIndent(),
        )
        immutableFiles += recitationLogDb

        // 6. timestamps_v5.db (ayah 0 pre-roll + orphan surah 2 without cached_surahs)
        val timestampsV5Db = File(sqliteDir, "timestamps_v5.db")
        executeSqlite(
            timestampsV5Db,
            """
            CREATE TABLE cached_surahs (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, source TEXT NOT NULL, fetched_at INTEGER NOT NULL, data_version INTEGER NOT NULL DEFAULT 5, PRIMARY KEY (rewayat_id, surah_number));
            CREATE TABLE ayah_timestamps (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, timestamp_from INTEGER NOT NULL, timestamp_to INTEGER NOT NULL, duration_ms INTEGER NOT NULL);
            INSERT INTO cached_surahs VALUES ('rw-alafasy', 1, 'cdn', 1730005000000, 5);
            INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 1, 0, 0, 4200, 4200);
            INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 1, 1, 4200, 9100, 4900);
            INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 2, 1, 0, 3000, 3000);
            """.trimIndent(),
        )
        immutableFiles += timestampsV5Db

        // 7. tafaseer.db (legacy schema_version=0 without group_verse_key)
        val tafaseerDb = File(sqliteDir, "tafaseer.db")
        executeSqlite(
            tafaseerDb,
            """
            CREATE TABLE tafseer_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT, downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL);
            CREATE TABLE tafaseer (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL);
            INSERT INTO tafseer_metadata VALUES ('169', 'تفسير ابن كثير', 'Ibn Kathir', 'en', 'ltr', 1730006000000, 2);
            INSERT INTO tafaseer VALUES ('169', '1:1', 1, 1, '<p>Bismillah commentary</p>');
            INSERT INTO tafaseer VALUES ('169', '1:2', 1, 2, '<p>Alhamdulillah commentary</p>');
            """.trimIndent(),
        )
        immutableFiles += tafaseerDb

        // 8. translations.db
        val translationsDb = File(sqliteDir, "translations.db")
        executeSqlite(
            translationsDb,
            """
            CREATE TABLE translation_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT, downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL);
            CREATE TABLE translations (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL);
            INSERT INTO translation_metadata VALUES ('en.pickthall', 'Pickthall', 'Pickthall', 'en', 'ltr', 1730007000000, 1);
            INSERT INTO translations VALUES ('en.pickthall', '1:1', 1, 1, 'In the name of Allah, the Beneficent, the Merciful.');
            """.trimIndent(),
        )
        immutableFiles += translationsDb

        // Retired & bundled DBs that MUST be ignored completely
        for (ignoredName in listOf("timestamps_v3.db", "timestamps_v4.db", "irab-v1.db", "quran-search-v1.db", "dk_words.v2.db")) {
            val f = File(sqliteDir, ignoredName)
            executeSqlite(f, "CREATE TABLE dummy (id INTEGER PRIMARY KEY); INSERT INTO dummy VALUES (1);")
            immutableFiles += f
        }

        // ── B. <databasesDir>/RKStorage (all 17 persisted Zustand stores + 14 raw/legacy keys) ──
        writeAndroidRkStorage(rkFile, buildAll31RkStorageEntries())
        immutableFiles += rkFile

        // ── C. All 8 MMKVCore 2.4.0 Meta v4 stores (<filesDir>/mmkv/<id> + <id>.crc) ──
        // 1. i18n (overwrite + tombstone -> authoritative "ar")
        immutableFiles += MmkvV4TestFixtureWriter(pageSizePad = 4096)
            .putString("language_preference", "en")
            .putString("obsolete_key", "delete_me")
            .putTombstone("obsolete_key")
            .putString("language_preference", "ar")
            .writeToDir(mmkvDir, "i18n")

        // 2. tablet-sidebar
        immutableFiles += MmkvV4TestFixtureWriter(pageSizePad = 4096)
            .putBool("collapsed", true)
            .writeToDir(mmkvDir, "tablet-sidebar")

        // 3. analytics (checkpoint + truncated corrupt tail -> recovers cleanly!)
        immutableFiles += MmkvV4TestFixtureWriter()
            .putString("device_id", "dev-uuid-android-m10")
            .markLastConfirmedCheckpoint()
            .appendRawTail(byteArrayOf(0x05, 'b'.code.toByte(), 'a'.code.toByte(), 'd'.code.toByte()))
            .writeToDir(mmkvDir, "analytics")

        // 4. analytics-aggregation (daily reciters w/ RECITER_MERGES + khatmah:current + goal)
        immutableFiles += MmkvV4TestFixtureWriter(pageSizePad = 4096)
            .putString(
                "analytics:daily:2026-11-10",
                """{"listeningMs":90000,"reciters":{"$MERGED_FROM_ID":30000,"$MERGED_TO_ID":40000}}""",
            )
            .putString(
                "analytics:khatmah:current",
                """{"id":"khatmah-mmkv-1","startedAt":"2026-11-01T00:00:00Z","surahsCompleted":[1,2,3,4,5]}""",
            )
            .putString("analytics:goal", "45")
            .writeToDir(mmkvDir, "analytics-aggregation")

        // 5. mushaf-session (lastReadPage = 293.0, lastScreenWasMushaf = true)
        immutableFiles += MmkvV4TestFixtureWriter(pageSizePad = 4096)
            .putBool("lastScreenWasMushaf", true)
            .putF64("lastReadPage", 293.0)
            .putF64("lastReadSurahId", 18.0)
            .putF64("lastReadSurahPage", 293.0)
            .putF64("lastOpeningPage", 293.0)
            .putString("lastOpeningText", "الْحَمْدُ لِلَّهِ الَّذِي أَنزَلَ عَلَىٰ عَبْدِهِ الْكِتَابَ")
            .writeToDir(mmkvDir, "mushaf-session")

        // 6. timing-set-rewayah (legacy 'shouba' -> canonical 'shubah')
        immutableFiles += MmkvV4TestFixtureWriter()
            .putString("rw-shubah-reciter", "shouba")
            .writeToDir(mmkvDir, "timing-set-rewayah")

        // 7 & 8. Disposable MMKV caches (MUST be skipped!)
        immutableFiles += MmkvV4TestFixtureWriter()
            .putString("cached_layout_p1", """{"disposable":true}""")
            .writeToDir(mmkvDir, "mushaf-layouts")
        immutableFiles += MmkvV4TestFixtureWriter()
            .putString("cached_fit_p1", """{"disposable":true}""")
            .writeToDir(mmkvDir, "mushaf-line-fits")

        // ── D. On-disk media & fonts (<filesDir>/001_*.mp3, qcf-fonts/p*-v4.ttf, user-recitations/) ──
        val mergedMp3 = File(filesDir, "001_${MERGED_FROM_ID}_hafs.mp3")
        mergedMp3.writeBytes(ByteArray(4096) { 0xAA.toByte() })
        immutableFiles += mergedMp3

        val otherMp3 = File(filesDir, "018_rec-alafasy_rw-alafasy.mp3")
        otherMp3.writeBytes(ByteArray(8192) { 0xBB.toByte() })
        immutableFiles += otherMp3

        val qcfDir = File(filesDir, AndroidLegacyMigrationDiscovery.QCF_FONTS_SUBDIR).apply { mkdirs() }
        val p1V4 = File(qcfDir, "p1-v4.ttf").apply { writeBytes("qcf-v4-font-1".toByteArray()) }
        val p2V4 = File(qcfDir, "p2-v4.ttf").apply { writeBytes("qcf-v4-font-2".toByteArray()) }
        val legacyQcf = File(qcfDir, "QCF2001.ttf").apply { writeBytes("legacy-v2".toByteArray()) }
        immutableFiles += listOf(p1V4, p2V4, legacyQcf)

        val uploadsDir = File(filesDir, AndroidLegacyMigrationDiscovery.USER_RECITATIONS_SUBDIR).apply { mkdirs() }
        val uploadAudio = File(uploadsDir, "taraweeh_01.m4a").apply { writeBytes("audio-upload-bytes".toByteArray()) }
        immutableFiles += uploadAudio

        // ── E. Live SharedPreferences: bayaan_widgets & I18nUtil ──
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString("pendingTasbeeh", PENDING_TASBEEH_JSON)
            .putString("adhkarSession", ADHKAR_SESSION_JSON)
            .putString("pendingEvents", PENDING_EVENTS_JSON)
            .putString("config.42", CONFIG_42_JSON)
            .putString("config.101", CONFIG_101_JSON)
            .commit()

        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.I18N_UTIL_PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean("RCTI18nUtil_allowRTL", false)
            .putBoolean("RCTI18nUtil_forceRTL", false)
            .putBoolean("RCTI18nUtil_makeRTLFlipLeftAndRightStyles", true)
            .commit()

        return SeededAndroidSandbox(
            rkStorageFile = rkFile,
            mergedMp3File = mergedMp3,
            allImmutableLegacyFiles = immutableFiles,
        )
    }

    protected fun buildAll31RkStorageEntries(): Map<String, String> {
        val kv = LinkedHashMap<String, String>()

        // 17 Persisted Zustand Stores (exact keys from origin/develop)
        kv["settings-storage"] = """{"state":{"askEveryTime":false,"defaultReciterSelection":"useDefault","browseViewMode":"list","browseSortOption":"revelation","reciterProfileViewMode":"card","reciterProfileSortOption":"desc","reciterPreferences":{"$MERGED_FROM_ID":"warsh-rewayat-id"},"recitersViewOpenCount":7},"version":0}"""
        kv["downloads-store"] = """{"state":{"downloads":[{"reciterId":"$MERGED_FROM_ID","surahId":1,"rewayatId":"hafs","filePath":"file:///data/user/0/com.bayaan.app/files/001_${MERGED_FROM_ID}_hafs.mp3","fileSize":0,"downloadDate":1730008000000,"status":"completed"},{"reciterId":"rec-alafasy","surahId":18,"rewayatId":"rw-alafasy","filePath":"018_rec-alafasy_rw-alafasy.mp3","fileSize":0,"downloadDate":1730008100000,"status":"completed"}],"playlists":[]},"version":0}"""
        kv["player-favorite-reciters-storage"] = """{"state":{"favoriteReciterIds":["$MERGED_FROM_ID","rec-alafasy"],"favoriteReciters":{"$MERGED_FROM_ID":{"id":"$MERGED_FROM_ID","favoritedAt":1730009000000},"rec-alafasy":{"id":"rec-alafasy","favoritedAt":1730009100000}}},"version":0}"""
        kv["loved-tracks-store"] = """{"state":{"tracks":[{"reciterId":"$MERGED_FROM_ID","surahId":67,"rewayatId":"hafs","timestamp":1730009500000}]},"version":0}"""
        kv["player-recently-played-storage"] = """{"state":{"recentTracks":[{"reciter":{"id":"$MERGED_FROM_ID","name":"Yaser Salamah"},"surah":{"id":18},"rewayatId":"hafs","progress":0.5,"duration":200.0,"timestamp":1730010000000}]},"version":0}"""
        kv["player-store"] = """{"state":{"settings":{"sleepTimerInterval":30},"playback":{"state":"playing","buffering":true,"rate":1.25}},"version":0}"""
        kv["adhkar-settings"] = """{"state":{"showTranslation":true,"showTransliteration":false,"arabicFontSize":30,"translationFontSize":22,"transliterationFontSize":18},"version":0}"""
        kv["ambient-store"] = """{"state":{"isEnabled":true,"currentSound":"rain","volume":0.65},"version":0}"""
        kv["analytics-consent-store"] = """{"state":{"analyticsEnabled":true},"version":0}"""
        kv["dev-settings-store"] = """{"state":{"debugOverlay":false},"version":0}"""
        kv["mushaf-player-store"] = """{"state":{"verseRepeatCount":3,"rangeRepeatCount":2,"reciterId":"$MERGED_FROM_ID"},"version":0}"""
        kv["mushaf-settings"] = JsonObject(
            mapOf(
                "state" to JsonObject(
                    mapOf(
                        "rewayah" to JsonPrimitive("warsh"),
                        "showTajweed" to JsonPrimitive(true),
                        "showThemes" to JsonPrimitive(true),
                        "showWBW" to JsonPrimitive(true),
                        "mushafRenderer" to JsonPrimitive("dk_v2"),
                        "arabicFontSize" to JsonPrimitive(34),
                        "translationFontSize" to JsonPrimitive(22),
                        "transliterationFontSize" to JsonPrimitive(18),
                        "viewMode" to JsonPrimitive("reading"),
                        "scrollDirection" to JsonPrimitive("vertical"),
                        "pageLayout" to JsonPrimitive("fullscreen"),
                        "arabicTextWeight" to JsonPrimitive("medium"),
                        "lightThemeId" to JsonPrimitive("sand"),
                        "darkThemeId" to JsonPrimitive("dark-amber"),
                        "selectedTranslationId" to JsonPrimitive("en.pickthall"),
                        "showAllahNameHighlight" to JsonPrimitive(true),
                        "allahNameHighlightColor" to JsonPrimitive("emerald"),
                        "recitationHideText" to JsonPrimitive(true),
                        "readingAidsByLanguage" to JsonObject(
                            mapOf(
                                "en" to JsonObject(
                                    mapOf(
                                        "showTranslation" to JsonPrimitive(true),
                                        "showTransliteration" to JsonPrimitive(true),
                                        "wbwShowTranslation" to JsonPrimitive(true),
                                        "wbwShowTransliteration" to JsonPrimitive(false),
                                    ),
                                ),
                                "ar" to JsonObject(
                                    mapOf(
                                        "showTranslation" to JsonPrimitive(false),
                                        "showTransliteration" to JsonPrimitive(false),
                                        "wbwShowTranslation" to JsonPrimitive(false),
                                        "wbwShowTransliteration" to JsonPrimitive(false),
                                    ),
                                ),
                            ),
                        ),
                    ),
                ),
                "version" to JsonPrimitive(22),
            ),
        ).toString()
        kv["play-count-storage"] = """{"state":{"counts":{"1":12}},"version":0}"""
        kv["reciter-storage"] = """{"state":{"defaultReciter":{"id":"$MERGED_FROM_ID"}},"version":0}"""
        kv["tafseer-store"] = JsonObject(
            mapOf(
                "state" to JsonObject(mapOf("selectedTafseerId" to JsonNull)),
                "version" to JsonPrimitive(2),
            ),
        ).toString()
        kv["theme-storage"] = """{"state":{"themeMode":"dark","primaryColor":"Teal"},"version":0}"""
        kv["follow-along-store"] = """{"state":{"preferredMode":"mushaf"},"version":0}"""

        // 14 Raw / Legacy AsyncStorage Keys (+ legacy app-language)
        kv["mushaf-search-history"] = JsonArray(listOf(JsonPrimitive("الكرسي"), JsonPrimitive("الرحمن"))).toString()
        kv["recentSearches"] = """[{"type":"reciter","item":{"id":"$MERGED_FROM_ID","name":"Yaser Salamah"},"timestamp":1730011000000},{"type":"verse","verseKey":"2:255","positions":[1,2],"timestamp":1730011100000}]"""
        kv["adhkar-session-v1"] = """{"listId":"morning-adhkar","listTitle":"Morning Adhkar","mode":"all","loop":false,"dhikrId":"1","positionSec":3.5,"lastActiveAt":1730011500000}"""
        kv["bayaan:lastSeenCatalogVersion"] = "42"
        kv["bayaan_reciter_merges_applied"] = "$MERGED_FROM_ID->$MERGED_TO_ID"
        kv["uploads_last_orphan_check"] = "1730012000000"
        kv["@Bayaan:hasRated"] = "true"
        kv["@bayaan_last_seen_version"] = "2.3.0"
        kv["favoriteReciters"] = """["legacy-ignored-reciter"]"""
        kv["favoriteRecitersTimestamps"] = """{"legacy-ignored-reciter":1700000000000}"""
        kv["@bayaan/last_track"] = """{"reciterId":"$MERGED_FROM_ID","surahId":1}"""
        kv["@bayaan/last_position"] = "42"
        kv["bayaan_reciters"] = """[{"id":"cached-only"}]"""
        kv["bayaan_reciter_servers"] = """{"cached":"https://example.invalid"}"""
        kv["app-language"] = "en"

        return kv
    }

    protected fun executeSqlite(dbFile: File, sqlBatch: String) {
        dbFile.parentFile?.mkdirs()
        if (dbFile.exists()) dbFile.delete()
        val db = SQLiteDatabase.openDatabase(
            dbFile.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or
                SQLiteDatabase.CREATE_IF_NECESSARY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            db.rawQuery("PRAGMA journal_mode=DELETE;", null).use { it.moveToFirst() }
            db.beginTransaction()
            try {
                for (stmt in sqlBatch.split(';')) {
                    val trimmed = stmt.trim()
                    if (trimmed.isNotEmpty()) {
                        db.execSQL(trimmed)
                    }
                }
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
        } finally {
            db.close()
        }
    }

    protected fun writeAndroidRkStorage(dbFile: File, entries: Map<String, String>) {
        dbFile.parentFile?.mkdirs()
        if (dbFile.exists()) dbFile.delete()
        val db = SQLiteDatabase.openDatabase(
            dbFile.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or
                SQLiteDatabase.CREATE_IF_NECESSARY or
                SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            db.rawQuery("PRAGMA journal_mode=DELETE;", null).use { it.moveToFirst() }
            db.execSQL(
                "CREATE TABLE IF NOT EXISTS catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT NOT NULL)",
            )
            db.beginTransaction()
            try {
                val stmt = db.compileStatement(
                    "INSERT OR REPLACE INTO catalystLocalStorage (key, value) VALUES (?, ?)",
                )
                for ((k, v) in entries) {
                    stmt.clearBindings()
                    stmt.bindString(1, k)
                    stmt.bindString(2, v)
                    stmt.executeInsert()
                }
                stmt.close()
                db.setTransactionSuccessful()
            } finally {
                db.endTransaction()
            }
        } finally {
            db.close()
        }
    }

    protected inline fun <T> withEngine(engine: BayaanEngine, block: (BayaanEngine) -> T): T =
        try {
            block(engine)
        } finally {
            engine.close()
        }

    protected fun computeSha256Map(files: List<File>): Map<String, String> =
        files.sortedBy { it.absolutePath }.associate { file ->
            file.absolutePath to sha256Hex(file)
        }

    protected fun sha256Hex(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(file.readBytes())
        return digest.joinToString("") { "%02x".format(it) }
    }

    /**
     * Byte-exact Kotlin synthesizer for MMKVCore 2.4.0 Meta v4 binary stores (`<id>` + `<id>.crc`),
     * matching `crates/bayaan-db/src/mmkv_v4.rs` (`data[0..4] == 0x00000000`, authoritative
     * `m_actualSize` u32 LE at `.crc[28..32]`, IEEE CRC32 at `.crc[0..4]`, `m_version = 4` at
     * `.crc[4..8]`, `m_lastConfirmedMetaInfo` at `.crc[32..40]`, leading varint32 at offset 4,
     * double-length strings, 8-byte f64 LE, 1-byte bool, tombstones, and optional page padding).
     */
    protected class MmkvV4TestFixtureWriter(
        private val pageSizePad: Int? = null,
    ) {
        private val recordsBuf = ByteArrayOutputStream()
        private val rawTail = ByteArrayOutputStream()
        private var lastConfirmedActualSize: Int = 0
        private var lastConfirmedCrcDigest: Int = 0

        fun putString(key: String, value: String): MmkvV4TestFixtureWriter {
            val utf8 = value.toByteArray(Charsets.UTF_8)
            val inner = ByteArrayOutputStream()
            writeVarint32(utf8.size, inner)
            inner.write(utf8)
            appendRawRecord(key, inner.toByteArray())
            return this
        }

        fun putF64(key: String, value: Double): MmkvV4TestFixtureWriter {
            val bytes = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putDouble(value).array()
            appendRawRecord(key, bytes)
            return this
        }

        fun putBool(key: String, value: Boolean): MmkvV4TestFixtureWriter {
            appendRawRecord(key, byteArrayOf(if (value) 1 else 0))
            return this
        }

        fun putTombstone(key: String): MmkvV4TestFixtureWriter {
            appendRawRecord(key, ByteArray(0))
            return this
        }

        fun markLastConfirmedCheckpoint(): MmkvV4TestFixtureWriter {
            val payload = assemblePayload()
            lastConfirmedActualSize = payload.size
            lastConfirmedCrcDigest = crc32Ieee(payload)
            return this
        }

        fun appendRawTail(bytes: ByteArray): MmkvV4TestFixtureWriter {
            rawTail.write(bytes)
            return this
        }

        fun writeToDir(dir: File, storeId: String): List<File> {
            dir.mkdirs()
            val payload = assemblePayload()
            val crcDigest = crc32Ieee(payload)

            // Meta v4: data[0..4] == 0x00000000, payload starts at byte 4
            var data = ByteArray(4 + payload.size)
            System.arraycopy(payload, 0, data, 4, payload.size)

            // 112-byte MMKVMetaInfo header
            var crc = ByteArray(112)
            val crcBuf = ByteBuffer.wrap(crc).order(ByteOrder.LITTLE_ENDIAN)
            crcBuf.putInt(0, crcDigest) // m_crcDigest
            crcBuf.putInt(4, 4) // m_version = 4 (MMKVCore 2.4.0 Meta v4)
            crcBuf.putInt(8, 1) // m_sequence = 1
            // [12..28] m_vector = [0; 16] (unencrypted)
            crcBuf.putInt(28, payload.size) // m_actualSize (authoritative!)
            crcBuf.putInt(32, lastConfirmedActualSize) // m_lastConfirmedMetaInfo.lastActualSize
            crcBuf.putInt(36, lastConfirmedCrcDigest) // m_lastConfirmedMetaInfo.lastCRCDigest
            crcBuf.putLong(104, 0L) // m_flags = 0

            pageSizePad?.takeIf { it > 0 }?.let { pad ->
                data = padToMultiple(data, pad)
                crc = padToMultiple(crc, pad)
            }

            val dataFile = File(dir, storeId).apply { writeBytes(data) }
            val crcFile = File(dir, "$storeId.crc").apply { writeBytes(crc) }
            return listOf(dataFile, crcFile)
        }

        private fun appendRawRecord(key: String, rawVal: ByteArray) {
            val keyBytes = key.toByteArray(Charsets.UTF_8)
            writeVarint32(keyBytes.size, recordsBuf)
            recordsBuf.write(keyBytes)
            writeVarint32(rawVal.size, recordsBuf)
            recordsBuf.write(rawVal)
        }

        private fun assemblePayload(): ByteArray {
            if (recordsBuf.size() == 0 && rawTail.size() == 0) return ByteArray(0)
            val out = ByteArrayOutputStream()
            writeVarint32(0, out) // leading protobuf varint32 at file offset 4
            out.write(recordsBuf.toByteArray())
            out.write(rawTail.toByteArray())
            return out.toByteArray()
        }

        private fun writeVarint32(value: Int, out: ByteArrayOutputStream) {
            var v = value
            while ((v and 0x7F.inv()) != 0) {
                out.write((v and 0x7F) or 0x80)
                v = v ushr 7
            }
            out.write(v and 0x7F)
        }

        private fun crc32Ieee(bytes: ByteArray): Int =
            CRC32().apply { update(bytes) }.value.toInt()

        private fun padToMultiple(bytes: ByteArray, multiple: Int): ByteArray {
            val rem = bytes.size % multiple
            if (rem == 0 && bytes.isNotEmpty()) return bytes
            val target = if (bytes.isEmpty()) multiple else bytes.size + (multiple - rem)
            return bytes.copyOf(target)
        }
    }

    companion object {
        const val MERGED_FROM_ID = "37761060-bd83-4b46-8fec-e71627eb0531"
        const val MERGED_TO_ID = "b5312425-cc6b-4e53-b862-5b389c5dea94"
        const val PENDING_TASBEEH_JSON = """[{"dhikrId":"91","count":33,"day":"2026-11-18","reset":false}]"""
        const val ADHKAR_SESSION_JSON = """{"period":"evening","index":1}"""
        const val PENDING_EVENTS_JSON = """[{"name":"glance_tap","ts":1730030000000}]"""
        const val CONFIG_42_JSON = """{"dhikrId":"91","label":"SubhanAllah"}"""
        const val CONFIG_101_JSON = """{"reciterId":"rec-alafasy"}"""
    }
}
