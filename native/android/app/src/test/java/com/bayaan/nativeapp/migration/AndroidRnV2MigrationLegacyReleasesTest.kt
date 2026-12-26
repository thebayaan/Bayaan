// @ai-generated
package com.bayaan.nativeapp.migration

import android.app.Application
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Fresh installs and the data of the older React Native releases. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class AndroidRnV2MigrationLegacyReleasesTest : AndroidRnV2MigrationTestBase() {

    // ── 4. Fresh-Install Probe Ignores Bundled/Retired DBs, Caches & Pinned Configs ─

    @Test
    fun freshInstallDetectionIgnoresBundledRetiredDbsDisposableMmkvCachesAndPinnedWidgetConfigs() = runBlocking {
        val sqliteDir = File(context.filesDir, "SQLite").apply { mkdirs() }
        val mmkvDir = File(context.filesDir, "mmkv").apply { mkdirs() }

        for (ignored in listOf("quran-search-v1.db", "timestamps_v3.db", "timestamps_v4.db", "dk_words.v2.db", "irab-v1.db")) {
            executeSqlite(File(sqliteDir, ignored), "CREATE TABLE dummy (id INTEGER PRIMARY KEY);")
        }
        MmkvV4TestFixtureWriter().putString("k", "v").writeToDir(mmkvDir, "mushaf-layouts")
        MmkvV4TestFixtureWriter().putString("k", "v").writeToDir(mmkvDir, "mushaf-line-fits")

        // Only pinned config.42 in bayaan_widgets (no pendingTasbeeh/pendingEvents)
        context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString("config.42", CONFIG_42_JSON)
            .commit()

        val assetsDir = tempFolder.newFolder("bayaan_data_fresh")
        val userDbFile = File(tempFolder.newFolder("v4_db_fresh"), "bayaan_user.db")

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            val discovery = AndroidLegacyMigrationDiscovery(context)
            val migrator = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(engine),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
            )

            assertEquals(AndroidMigrationRequirement.NotNeeded, migrator.evaluateRequirement())
            assertEquals(AndroidMigrationRequirement.NotNeeded, migrator.probeAndPrepareOnColdLaunch())
            assertEquals(AndroidUpgradeState.NotNeeded, migrator.state.value)
            assertFalse(migrator.isBlockingAppStartup())
            assertEquals(AndroidUpgradeResult.NotNeeded, migrator.migrateIfNeeded())
            assertEquals(AndroidUpgradeState.NotNeeded, migrator.state.value)
            // Pinned config.42 untouched!
            assertEquals(
                CONFIG_42_JSON,
                context.getSharedPreferences(AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME, Context.MODE_PRIVATE)
                    .getString("config.42", null),
            )
        }
    }

    // ── 5. Legacy v2.1.2 Minimal Schema + I18nUtil Fallback + Directory XML Discovery ─

    @Test
    fun v212MinimalSchemaAndDirectoryXmlDiscoveryPreserveEveryLegacyFileHash() = runBlocking {
        val sandboxRoot = tempFolder.newFolder("android_v212_sandbox")
        val filesDir = File(sandboxRoot, "files").apply { mkdirs() }
        val sqliteDir = File(filesDir, "SQLite").apply { mkdirs() }
        val databasesDir = File(sandboxRoot, "databases").apply { mkdirs() }
        val sharedPrefsDir = File(sandboxRoot, "shared_prefs").apply { mkdirs() }

        // v2.1.2-era minimal schemas (no rewayah_id column, no user_recitation_id column)
        val annotationsDb = File(sqliteDir, "verse-annotations.db")
        executeSqlite(
            annotationsDb,
            """
            CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL);
            INSERT INTO bookmarks VALUES ('v212-bm-1', '1:1', 1, 1, 1700000000);
            INSERT INTO notes VALUES ('v212-note-1', '2:255', 2, 255, 'v2.1.2 note', 1700000100, 1700000200);
            INSERT INTO highlights VALUES ('v212-hl-1', '18:1', 18, 1, 'green', 1700000300);
            """.trimIndent(),
        )

        val playlistsDb = File(sqliteDir, "playlists.db")
        executeSqlite(
            playlistsDb,
            """
            CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL);
            INSERT INTO user_playlists VALUES ('v212-pl-1', 'Classic', NULL, '#4CAF50', 1700000400, 1700000400);
            INSERT INTO playlist_items VALUES ('v212-pi-1', 'v212-pl-1', '36', '$MERGED_FROM_ID', 'hafs', 0, 1700000500);
            """.trimIndent(),
        )

        // Raw Android shared_prefs XML files on disk (testing read-only XmlPullParser fallback!)
        val widgetsXml = File(sharedPrefsDir, "${AndroidLegacyMigrationDiscovery.WIDGETS_PREFS_NAME}.xml")
        widgetsXml.writeText(
            """
            <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
            <map>
                <string name="pendingTasbeeh">[{&quot;dhikrId&quot;:&quot;91&quot;,&quot;count&quot;:11,&quot;day&quot;:&quot;2026-11-19&quot;,&quot;reset&quot;:false}]</string>
                <string name="config.42">{&quot;dhikrId&quot;:&quot;91&quot;}</string>
                <long name="commandsHandledThrough" value="1730019000000" />
            </map>
            """.trimIndent(),
        )

        // Authentic RN I18nUtil.xml containing ONLY real React Native RCTI18nUtil_* boolean keys
        // (matching `develop-ref/modules/bayaan-restart/.../BayaanRestartModule.kt:49-60`), paired
        // with legacy RKStorage `app-language` = "ar" to verify real v2.1.2 language precedence!
        val i18nXml = File(sharedPrefsDir, "${AndroidLegacyMigrationDiscovery.I18N_UTIL_PREFS_NAME}.xml")
        i18nXml.writeText(
            """
            <?xml version='1.0' encoding='utf-8' standalone='yes' ?>
            <map>
                <boolean name="RCTI18nUtil_allowRTL" value="true" />
                <boolean name="RCTI18nUtil_forceRTL" value="true" />
                <boolean name="RCTI18nUtil_makeRTLFlipLeftAndRightStyles" value="true" />
            </map>
            """.trimIndent(),
        )

        val rkFile = File(databasesDir, AndroidLegacyMigrationDiscovery.RK_STORAGE_DB_NAME)
        writeAndroidRkStorage(rkFile, mapOf("app-language" to "ar"))

        val allFiles = listOf(annotationsDb, playlistsDb, rkFile, widgetsXml, i18nXml)
        val hashesBefore = computeSha256Map(allFiles)

        val discovery = AndroidLegacyMigrationDiscovery(
            AndroidSandboxRoots.fromDirectories(
                filesDir = filesDir,
                databasesDir = databasesDir,
                sharedPrefsDir = sharedPrefsDir,
                systemLocales = listOf("en-US"),
            ),
        )

        val assetsDir = tempFolder.newFolder("bayaan_data_v212")
        val userDbFile = File(tempFolder.newFolder("v4_db_v212"), "bayaan_user.db")

        withEngine(
            BayaanEngine.openFast(
                assetsDir = assetsDir.absolutePath,
                userDbPath = userDbFile.absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
        ) { engine ->
            val migrator = AndroidUpgradeMigrator(
                engine = UniFfiAndroidMigrationBridge(engine),
                discovery = discovery,
                ioDispatcher = Dispatchers.Unconfined,
                mainDispatcher = Dispatchers.Unconfined,
                localeApplier = {},
            )

            val result = migrator.migrateIfNeeded()
            assertTrue("Expected Completed for v2.1.2, got $result", result is AndroidUpgradeResult.Completed)
            val outcome = (result as AndroidUpgradeResult.Completed).outcome
            assertTrue(outcome.verification.passed)
            assertEquals(1u, outcome.report.bookmarksImported)
            assertEquals(1u, outcome.report.notesImported)
            assertEquals(1u, outcome.report.highlightsImported)
            assertEquals(1u, outcome.report.playlistsImported)
            assertEquals(1u, outcome.report.playlistItemsImported)
            assertEquals(1u, outcome.report.widgetPendingTasbeehDrained)
            assertEquals(listOf("config.42"), outcome.widgetDrain.preservedConfigKeys)

            // Authentic RKStorage `app-language` = "ar" + authentic RCTI18nUtil_* XML resolved Arabic!
            assertEquals(FfiLanguageCode.AR, engine.getAppSettings().language)
            assertEquals(AppLanguageChoice.AR, outcome.localeSync.choice)
            assertEquals("ar", engine.getPreference(AndroidUpgradeMigrator.PREF_I18N_LANGUAGE_PREFERENCE))

            // RECITER_MERGES applied on v2.1.2 playlist_items
            val tracks = engine.listPlaylistTracks("v212-pl-1")
            assertEquals(1, tracks.size)
            assertEquals(MERGED_TO_ID, tracks.first().reciterId)

            // Every single file including raw XML files remained 100% byte-identical!
            assertEquals(hashesBefore, computeSha256Map(allFiles))
        }
    }

    // ── 6. Authentic `develop-ref/test-fixtures/golden/{v2.1.2..v2.3.0}` DBs ──

    @Test
    fun goldenReleaseFixturesV212ThroughV230MigrateLosslesslyWithByteImmutabilityAndIdempotency() = runBlocking {
        val variants = listOf("v2.1.2", "v2.2.1-first-launch", "v2.2.1", "v2.3.0")
        for (variant in variants) {
            val sandboxRoot = tempFolder.newFolder("golden_sandbox_${variant.replace('.', '_')}")
            val filesDir = File(sandboxRoot, "files").apply { mkdirs() }
            val sqliteDir = File(filesDir, AndroidLegacyMigrationDiscovery.SQLITE_SUBDIR).apply { mkdirs() }
            val databasesDir = File(sandboxRoot, "databases").apply { mkdirs() }
            val sharedPrefsDir = File(sandboxRoot, "shared_prefs").apply { mkdirs() }

            val goldenDbFiles = stageGoldenFixtureSqliteDbs(variant = variant, targetSqliteDir = sqliteDir)
            assertEquals("Expected all 6 golden SQLite DBs for $variant", 6, goldenDbFiles.size)
            val hashesBefore = computeSha256Map(goldenDbFiles)

            val assetsDir = tempFolder.newFolder("golden_assets_${variant.replace('.', '_')}")
            val userDbFile = File(tempFolder.newFolder("golden_v4_${variant.replace('.', '_')}"), "bayaan_user.db")

            withEngine(
                BayaanEngine.openFast(
                    assetsDir = assetsDir.absolutePath,
                    userDbPath = userDbFile.absolutePath,
                    initialLanguage = FfiLanguageCode.EN,
                    memoryTier = FfiMemoryTier.STANDARD4_GB,
                ),
            ) { engine ->
                val discovery = AndroidLegacyMigrationDiscovery(
                    AndroidSandboxRoots.fromDirectories(
                        filesDir = filesDir,
                        databasesDir = databasesDir,
                        sharedPrefsDir = sharedPrefsDir,
                        systemLocales = listOf("en-US"),
                    ),
                )
                val migrator = AndroidUpgradeMigrator(
                    engine = UniFfiAndroidMigrationBridge(engine),
                    discovery = discovery,
                    ioDispatcher = Dispatchers.Unconfined,
                    mainDispatcher = Dispatchers.Unconfined,
                    localeApplier = {},
                )

                val first = migrator.migrateIfNeeded()
                assertTrue("[$variant] expected Completed, got $first", first is AndroidUpgradeResult.Completed)
                val outcome = (first as AndroidUpgradeResult.Completed).outcome
                val report = outcome.report
                val ver = outcome.verification

                // Exact row parity against `develop-ref/test-fixtures/golden/<variant>/manifest.json`
                assertEquals("[$variant] bookmarks", 15u, report.bookmarksImported)
                assertEquals("[$variant] highlights", 5u, report.highlightsImported)
                assertEquals("[$variant] notes", 6u, report.notesImported)
                assertEquals("[$variant] playlists", 2u, report.playlistsImported)
                assertEquals("[$variant] playlist_items", 6u, report.playlistItemsImported)
                assertEquals("[$variant] custom_reciters", 1u, report.customRecitersImported)
                assertEquals("[$variant] uploaded_recitations", 3u, report.userUploadsImported)
                assertEquals("[$variant] tafseer_editions", 2u, report.tafaseerEditionsImported)
                assertEquals("[$variant] tafaseer_verses", 12u, report.tafaseerVersesImported)
                assertEquals("[$variant] translation_editions", 1u, report.translationEditionsImported)
                assertEquals("[$variant] translation_verses", 10u, report.translationVersesImported)
                assertEquals("[$variant] favorite_adhkar", 2u, report.favoriteAdhkarImported)
                assertEquals("[$variant] tasbih_counts", 2u, report.tasbihCountsImported)

                assertTrue("[$variant] verification mismatches: ${ver.mismatches}", ver.passed)
                assertEquals("[$variant] journal stages", 10u, ver.journalStagesCompleted)
                assertEquals("[$variant] journal total", 10u, ver.journalStagesTotal)

                // Verify long 5000-char note, Arabic + emoji note, and multi-verse note survived losslessly
                val notes = engine.listNotes()
                assertEquals("[$variant] live UserDb notes count", 6, notes.size)
                assertTrue("[$variant] 5000-char note", notes.any { it.body.length == 5000 })
                assertTrue(
                    "[$variant] Arabic+emoji note",
                    notes.any { it.body.contains("قُلْ أَعُوذُ بِرَبِّ") && it.body.contains("🕋") },
                )
                assertTrue(
                    "[$variant] multi-verse note",
                    notes.any { it.body == "Multi verse note" },
                )

                // Verify live Tafseer (including grouped 2:1-3) and Translation engines serve migrated rows
                val taf22 = engine.getVerseTafaseer(2u, 2u, listOf("169"))
                assertEquals("[$variant] grouped tafseer 2:2", 1, taf22.size)
                assertTrue(taf22.first().plainText.contains("synthetic group 2:1-3"))
                val tr11 = engine.getVerseTranslations(1u, 1u, listOf("en.itani"))
                assertEquals("[$variant] translation 1:1", 1, tr11.size)
                assertTrue(tr11.first().text.contains("synthetic translation 1:1"))

                // @ai-start
                // A verified import is final: neither entry point runs it again. Rust itself stays
                // idempotent when called directly.
                assertEquals(AndroidUpgradeResult.NotNeeded, migrator.migrateIfNeeded())
                assertEquals("[$variant] rerun", AndroidUpgradeResult.NotNeeded, migrator.rerunMigration())
                val rerunReport = engine.migrateAndroidRnV2(outcome.paths, null)
                assertEquals("[$variant] rerun duplicate bookmarks", 0u, rerunReport.bookmarksImported)
                assertEquals("[$variant] rerun duplicate notes", 0u, rerunReport.notesImported)
                assertEquals("[$variant] rerun duplicate playlists", 0u, rerunReport.playlistsImported)
                assertEquals(
                    "[$variant] checksum stability",
                    ver.verificationChecksum,
                    engine.verifyAndroidRnV2Migration(outcome.paths).verificationChecksum,
                )
                // @ai-end

                // 100% SHA-256 byte-exact immutability of every golden SQLite DB
                assertEquals("[$variant] golden DB hashes unchanged", hashesBefore, computeSha256Map(goldenDbFiles))
            }
        }
    }

    private fun stageGoldenFixtureSqliteDbs(
        variant: String,
        targetSqliteDir: File,
    ): List<File> {
        val dbNames = listOf(
            "verse-annotations.db",
            "playlists.db",
            "uploads.db",
            "tafaseer.db",
            "translations.db",
            "adhkar.db",
        )
        val goldenSourceDir = locateDevelopRefGoldenDir(variant)
        if (goldenSourceDir != null && dbNames.all { File(goldenSourceDir, it).isFile }) {
            return dbNames.map { name ->
                val dest = File(targetSqliteDir, name)
                File(goldenSourceDir, name).copyTo(dest, overwrite = true)
                dest
            }
        }
        return materializeVerbatimGoldenSqliteDbs(variant = variant, targetSqliteDir = targetSqliteDir)
    }

    private fun locateDevelopRefGoldenDir(variant: String): File? {
        val candidates = buildList {
            System.getenv("BAYAAN_DEVELOP_REF_DIR")?.takeIf { it.isNotBlank() }?.let {
                add(File(it, "test-fixtures/golden/$variant"))
            }
            var ancestor: File? = File(System.getProperty("user.dir") ?: ".").absoluteFile
            repeat(6) {
                val dir = ancestor ?: return@repeat
                add(File(dir, "develop-ref/test-fixtures/golden/$variant"))
                add(File(dir, "Bayaan/develop-ref/test-fixtures/golden/$variant"))
                ancestor = dir.parentFile
            }
        }
        return candidates.firstOrNull { it.isDirectory }
    }

    /**
     * Deterministically materializes the exact 1:1 DDL schemas and rows from
     * `develop-ref/test-fixtures/golden/{v2.1.2,v2.2.1-first-launch,v2.2.1,v2.3.0}` when running
     * in isolated cloud/CI containers (such as Modal) that pack only `bayaan-native`.
     */
    private fun materializeVerbatimGoldenSqliteDbs(
        variant: String,
        targetSqliteDir: File,
    ): List<File> {
        val hasRewayahColumn = variant != "v2.1.2"
        val hasNotesNewTable = variant != "v2.2.1-first-launch"
        val usesPreCanonicalSlugs = variant == "v2.2.1-first-launch"
        val tsBase = 1791410422591L
        val longNote = "x".repeat(5000)

        // 1. verse-annotations.db
        val verseAnnotationsDb = File(targetSqliteDir, "verse-annotations.db")
        val bookmarkKeys = listOf(
            Triple("1:1", 1, 1),
            Triple("2:2", 2, 2),
            Triple("18:3", 18, 3),
            Triple("114:4", 114, 4),
            Triple("1:5", 1, 5),
            Triple("2:6", 2, 6),
            Triple("18:7", 18, 7),
            Triple("114:8", 114, 8),
            Triple("1:9", 1, 9),
            Triple("2:10", 2, 10),
            Triple("18:11", 18, 11),
            Triple("114:12", 114, 12),
            Triple("1:13", 1, 13),
            Triple("2:14", 2, 14),
            Triple("18:15", 18, 15),
        )
        val bookmarkRewayat: List<String?> = if (usesPreCanonicalSlugs) {
            listOf(
                "hafs", "warsh", "shubah", "al-bazzi", "qunbul", "qalun", "al-duri-abi-amr",
                "al-susi", "shouba", "bazzi", "qumbul", "qaloon", "doori", "soosi", null,
            )
        } else {
            listOf(
                "hafs", "warsh", "shubah", "al-bazzi", "qunbul", "qalun", "al-duri-abi-amr",
                "al-susi", "shubah", "al-bazzi", "qunbul", "qalun", "al-duri-abi-amr", "al-susi", "hafs",
            )
        }
        val highlightColors = listOf("yellow", "green", "blue", "orange", "purple")
        val highlightRewayat: List<String?> = if (usesPreCanonicalSlugs) {
            listOf("hafs", null, "hafs", null, "hafs")
        } else {
            listOf("hafs", "hafs", "hafs", "hafs", "hafs")
        }
        val noteRows = listOf(
            arrayOf<Any?>("g-note-1", "1:1", 1, 1, "Edited note body", null, if (usesPreCanonicalSlugs) "hafs" else "hafs"),
            arrayOf<Any?>("g-note-2", "2:255", 2, 255, "Ayat al-Kursi reflection", null, "warsh"),
            arrayOf<Any?>("g-note-3", "2:1", 2, 1, "Multi verse note", "2:1,2:2,2:3", if (usesPreCanonicalSlugs) "shouba" else "shubah"),
            arrayOf<Any?>("g-note-4", "18:10", 18, 10, longNote, null, if (usesPreCanonicalSlugs) null else "hafs"),
            arrayOf<Any?>("g-note-5", "114:1", 114, 1, "قُلْ أَعُوذُ بِرَبِّ ٱلنَّاسِ 🕋✨", null, if (usesPreCanonicalSlugs) "doori" else "al-duri-abi-amr"),
            arrayOf<Any?>("g-note-6", "1:2", 1, 2, "Original text", null, if (usesPreCanonicalSlugs) "qaloon" else "qalun"),
        )

        val vaDdl = buildString {
            if (hasRewayahColumn) {
                appendLine("CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL, rewayah_id TEXT);")
                appendLine("CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL, rewayah_id TEXT);")
                appendLine("CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, verse_keys TEXT, rewayah_id TEXT);")
            } else {
                appendLine("CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);")
                appendLine("CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL);")
                appendLine("CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, verse_keys TEXT);")
            }
            if (hasNotesNewTable) {
                appendLine("CREATE TABLE notes_new (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);")
            }
        }
        executeSqlite(verseAnnotationsDb, vaDdl)
        val vaDb = SQLiteDatabase.openDatabase(
            verseAnnotationsDb.absolutePath,
            null,
            SQLiteDatabase.OPEN_READWRITE or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        )
        try {
            vaDb.beginTransaction()
            try {
                bookmarkKeys.forEachIndexed { idx, (vk, s, a) ->
                    if (hasRewayahColumn) {
                        vaDb.execSQL(
                            "INSERT INTO bookmarks VALUES (?, ?, ?, ?, ?, ?)",
                            arrayOf<Any?>("g-bm-$idx", vk, s, a, tsBase + idx, bookmarkRewayat[idx]),
                        )
                    } else {
                        vaDb.execSQL(
                            "INSERT INTO bookmarks VALUES (?, ?, ?, ?, ?)",
                            arrayOf<Any?>("g-bm-$idx", vk, s, a, tsBase + idx),
                        )
                    }
                }
                highlightColors.forEachIndexed { idx, color ->
                    val ayah = idx + 1
                    if (hasRewayahColumn) {
                        vaDb.execSQL(
                            "INSERT INTO highlights VALUES (?, ?, ?, ?, ?, ?, ?)",
                            arrayOf<Any?>("g-hl-$idx", "1:$ayah", 1, ayah, color, tsBase + 100 + idx, highlightRewayat[idx]),
                        )
                    } else {
                        vaDb.execSQL(
                            "INSERT INTO highlights VALUES (?, ?, ?, ?, ?, ?)",
                            arrayOf<Any?>("g-hl-$idx", "1:$ayah", 1, ayah, color, tsBase + 100 + idx),
                        )
                    }
                }
                noteRows.forEachIndexed { idx, row ->
                    if (hasRewayahColumn) {
                        vaDb.execSQL(
                            "INSERT INTO notes VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                            arrayOf(row[0], row[1], row[2], row[3], row[4], tsBase + 200 + idx, tsBase + 200 + idx, row[5], row[6]),
                        )
                    } else {
                        vaDb.execSQL(
                            "INSERT INTO notes VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                            arrayOf(row[0], row[1], row[2], row[3], row[4], tsBase + 200 + idx, tsBase + 200 + idx, row[5]),
                        )
                    }
                }
                vaDb.setTransactionSuccessful()
            } finally {
                vaDb.endTransaction()
            }
        } finally {
            vaDb.close()
        }

        // 2. playlists.db
        val playlistsDb = File(targetSqliteDir, "playlists.db")
        executeSqlite(
            playlistsDb,
            """
            CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL, user_recitation_id TEXT);
            INSERT INTO user_playlists VALUES ('playlist-1', 'Golden playlist 1', 'First golden playlist', '#FF0000', $tsBase, $tsBase);
            INSERT INTO user_playlists VALUES ('playlist-2', 'Golden playlist 2', NULL, '#0000FF', $tsBase, $tsBase);
            INSERT INTO playlist_items VALUES ('item-1-0', 'playlist-1', '1', 'reciter-1', 'hafs', 0, $tsBase, NULL);
            INSERT INTO playlist_items VALUES ('item-1-1', 'playlist-1', '2', 'reciter-1', NULL, 1, $tsBase, NULL);
            INSERT INTO playlist_items VALUES ('item-1-2', 'playlist-1', '3', 'reciter-1', NULL, 2, $tsBase, NULL);
            INSERT INTO playlist_items VALUES ('item-2-0', 'playlist-2', '1', 'reciter-2', 'hafs', 0, $tsBase, NULL);
            INSERT INTO playlist_items VALUES ('item-2-1', 'playlist-2', '2', 'reciter-2', NULL, 1, $tsBase, 'user-recitation-1');
            INSERT INTO playlist_items VALUES ('item-2-2', 'playlist-2', '3', 'reciter-2', NULL, 2, $tsBase, NULL);
            """.trimIndent(),
        )

        // 3. uploads.db
        val uploadsDb = File(targetSqliteDir, "uploads.db")
        executeSqlite(
            uploadsDb,
            """
            CREATE TABLE custom_reciters (id TEXT PRIMARY KEY, name TEXT NOT NULL, image_uri TEXT, created_at INTEGER NOT NULL);
            CREATE TABLE uploaded_recitations (id TEXT PRIMARY KEY, file_path TEXT NOT NULL, original_filename TEXT NOT NULL, duration INTEGER, date_added INTEGER NOT NULL, type TEXT, surah_number INTEGER, start_verse INTEGER, end_verse INTEGER, title TEXT, category TEXT, reciter_id TEXT, custom_reciter_id TEXT, is_personal INTEGER DEFAULT 0, rewayah TEXT, style TEXT, recording_type TEXT);
            INSERT INTO custom_reciters VALUES ('custom-reciter-1', 'Synthetic Reciter', NULL, $tsBase);
            INSERT INTO uploaded_recitations VALUES ('user-recitation-1', 'user-recitation-1.mp3', 'fatiha.m4a', 123, $tsBase, 'surah', 1, NULL, NULL, NULL, NULL, 'reciter-1', NULL, 0, 'hafs', 'murattal', 'studio');
            INSERT INTO uploaded_recitations VALUES ('user-recitation-2', 'user-recitation-2.mp3', 'dua.mp3', 45, ${tsBase + 1}, 'other', NULL, NULL, NULL, 'Synthetic dua', 'dua', NULL, 'custom-reciter-1', 1, NULL, NULL, 'salah');
            INSERT INTO uploaded_recitations VALUES ('user-recitation-3', 'user-recitation-3.mp3', 'untagged.wav', NULL, ${tsBase + 2}, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0, NULL, NULL, NULL);
            """.trimIndent(),
        )

        // 4. tafaseer.db
        val tafaseerDb = File(targetSqliteDir, "tafaseer.db")
        executeSqlite(
            tafaseerDb,
            """
            CREATE TABLE schema_version (id INTEGER PRIMARY KEY CHECK (id = 1), version INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE tafseer_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT NOT NULL DEFAULT 'rtl', downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE tafaseer (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL, group_verse_key TEXT, from_ayah INTEGER, to_ayah INTEGER, PRIMARY KEY (identifier, verse_key));
            INSERT INTO schema_version VALUES (1, 1);
            INSERT INTO tafseer_metadata VALUES ('169', 'Synthetic Tafsir', 'Synthetic Tafsir', 'ar', 'rtl', $tsBase, 7);
            INSERT INTO tafseer_metadata VALUES ('16', 'Synthetic Tafsir B', 'Synthetic Tafsir B', 'ar', 'rtl', ${tsBase + 1}, 5);
            INSERT INTO tafaseer VALUES ('169', '1:1', 1, 1, 'synthetic 1:1', '1:1', 1, 1);
            INSERT INTO tafaseer VALUES ('169', '1:2', 1, 2, 'synthetic 1:2', '1:2', 2, 2);
            INSERT INTO tafaseer VALUES ('169', '1:3', 1, 3, 'synthetic 1:3', '1:3', 3, 3);
            INSERT INTO tafaseer VALUES ('169', '2:1', 2, 1, 'synthetic group 2:1-3', '2:1', 1, 3);
            INSERT INTO tafaseer VALUES ('169', '2:2', 2, 2, 'synthetic group 2:1-3', '2:1', 1, 3);
            INSERT INTO tafaseer VALUES ('169', '2:3', 2, 3, 'synthetic group 2:1-3', '2:1', 1, 3);
            INSERT INTO tafaseer VALUES ('169', '2:4', 2, 4, 'synthetic 2:4', '2:4', 4, 4);
            INSERT INTO tafaseer VALUES ('16', '1:1', 1, 1, 'synthetic B 1:1', '1:1', 1, 1);
            INSERT INTO tafaseer VALUES ('16', '1:2', 1, 2, 'synthetic B 1:2', '1:2', 2, 2);
            INSERT INTO tafaseer VALUES ('16', '1:3', 1, 3, 'synthetic B 1:3', '1:3', 3, 3);
            INSERT INTO tafaseer VALUES ('16', '1:4', 1, 4, 'synthetic B 1:4', '1:4', 4, 4);
            INSERT INTO tafaseer VALUES ('16', '1:5', 1, 5, 'synthetic B 1:5', '1:5', 5, 5);
            """.trimIndent(),
        )

        // 5. translations.db
        val translationsDb = File(targetSqliteDir, "translations.db")
        val trSql = buildString {
            appendLine("CREATE TABLE translation_metadata (identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL, language TEXT NOT NULL, direction TEXT NOT NULL DEFAULT 'ltr', downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL DEFAULT 0);")
            appendLine("CREATE TABLE translations (identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, text TEXT NOT NULL, PRIMARY KEY (identifier, verse_key));")
            appendLine("INSERT INTO translation_metadata VALUES ('en.itani', 'Synthetic Translation', 'Synthetic Translation', 'en', 'ltr', $tsBase, 10);")
            for (ayah in 1..10) {
                appendLine("INSERT INTO translations VALUES ('en.itani', '1:$ayah', 1, $ayah, 'synthetic translation 1:$ayah');")
            }
        }
        executeSqlite(translationsDb, trSql)

        // 6. adhkar.db
        val adhkarDb = File(targetSqliteDir, "adhkar.db")
        executeSqlite(
            adhkarDb,
            """
            CREATE TABLE adhkar_meta (key TEXT PRIMARY KEY, value TEXT);
            CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER DEFAULT 0, last_updated INTEGER);
            CREATE TABLE dhikr_favorites (dhikr_id TEXT PRIMARY KEY, created_at INTEGER DEFAULT (strftime('%s', 'now')));
            INSERT INTO adhkar_meta VALUES ('data_version', '5');
            INSERT INTO dhikr_counts VALUES ('1', 33, $tsBase);
            INSERT INTO dhikr_counts VALUES ('3', 7, $tsBase);
            INSERT INTO dhikr_favorites VALUES ('1', $tsBase);
            INSERT INTO dhikr_favorites VALUES ('2', $tsBase);
            """.trimIndent(),
        )

        return listOf(verseAnnotationsDb, playlistsDb, uploadsDb, tafaseerDb, translationsDb, adhkarDb)
    }
}
