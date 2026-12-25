package com.bayaan.nativeapp.ui.settings

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCategoryVerification
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiMediaContinuityReport
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiMigrationVerificationReport
import com.bayaan.core.ffi.FfiTafseerCatalogEntry
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.TextDirection
import com.bayaan.nativeapp.core.BUILT_IN_DEFAULT_RECITER_ID
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RecitationStyle
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.migration.AndroidLegacyMigrationDiscovery
import com.bayaan.nativeapp.migration.AndroidUpgradeFailure
import com.bayaan.nativeapp.migration.formatMigrationCountTransition
import com.bayaan.nativeapp.migration.localizedMigrationFailureMessage
import com.bayaan.nativeapp.migration.localizedMigrationJournalStatus
import com.bayaan.nativeapp.migration.localizedMigrationStageLabel
import com.bayaan.nativeapp.migration.localizedVerificationCategoryLabel
import com.bayaan.nativeapp.ui.theme.PrimaryAccent
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SettingsLogicTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test fun categorizesFiles() {
        fun c(p: String, cache: Boolean = false) = StorageCalculator.categorize(FileEntry(p, 1, cache))
        assertEquals(StorageCategory.AUDIO, c("/data/files/audio/001_alafasy.mp3"))
        assertEquals(StorageCategory.MUSHAF, c("/data/files/qcf-fonts/p1-v4.ttf"))
        assertEquals(StorageCategory.MUSHAF, c("/data/files/dk_words_warsh.db"))
        assertEquals(StorageCategory.TRANSLATIONS, c("/data/files/SQLite/translations.db"))
        assertEquals(StorageCategory.STUDY, c("/data/files/timestamps_v5.db"))
        assertEquals(StorageCategory.HIFZ, c("/data/files/hifz/models/whisper.onnx"))
        assertEquals(StorageCategory.CACHE, c("/data/cache/x.mp3", cache = true))
        assertEquals(StorageCategory.OTHER, c("/data/files/misc.bin"))
    }

    @Test fun breakdownTotalsAndRanking() {
        val b = StorageCalculator.breakdown(
            listOf(
                FileEntry("/a/x.mp3", 3000),
                FileEntry("/a/y.mp3", 1000),
                FileEntry("/a/translations.db", 500),
                FileEntry("/a/n.bin", -5),
            ),
        )
        assertEquals(4500, b.totalBytes)
        assertEquals(4000, b.bytes(StorageCategory.AUDIO))
        assertEquals(StorageCategory.AUDIO, b.ranked.first().first)
        assertEquals(4000f / 4500f, b.fraction(StorageCategory.AUDIO), 0.0001f)
        assertEquals(0f, StorageCalculator.breakdown(emptyList()).fraction(StorageCategory.AUDIO), 0f)
    }

    @Test fun formatsBytes() {
        assertEquals("512 B", StorageCalculator.formatBytes(512))
        assertEquals("1.0 KB", StorageCalculator.formatBytes(1024))
        assertEquals("1.5 MB", StorageCalculator.formatBytes(1_572_864))
        assertEquals("2.0 GB", StorageCalculator.formatBytes(2L * 1024 * 1024 * 1024))
    }

    @Test fun rustReadingThemesAndPrimaryAccentsParity() {
        val assetsDir = tempFolder.newFolder("themes_assets")
        val userDb = File(tempFolder.root, "themes_user.db")
        BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDb.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        ).use { engine ->
            val catalog = ReadingThemeCatalog.fromFfi(engine.getReadingThemes())
            assertEquals(14, catalog.all.size)
            assertEquals(7, catalog.lightThemes.size)
            assertEquals(7, catalog.darkThemes.size)
            assertEquals("dark-default", engine.pairedReadingThemeId("default"))
            assertEquals("parchment", engine.pairedReadingThemeId("dark-sepia"))
            assertEquals(14, catalog.all.map { it.id }.toSet().size)
        }
        assertEquals(18, PrimaryAccent.entries.size)
        assertEquals(PrimaryAccent.Blue, PrimaryAccent.fromId("nope") ?: PrimaryAccent.Default) // @ai
    }

    @Test fun normalizesContentManagerLanguageCodesAndPrefixedDownloadTaskIds() {
        assertEquals("ar", normalizeEditionLanguageCode("Arabic"))
        assertEquals("en", normalizeEditionLanguageCode("English"))
        assertEquals("ur", normalizeEditionLanguageCode("Urdu"))
        assertEquals("bn", normalizeEditionLanguageCode("Bengali"))
        assertEquals("fa", normalizeEditionLanguageCode("Persian"))
        assertEquals("ar", normalizeEditionLanguageCode("ar"))

        val activeTasks = setOf(
            "translation:en.sahih",
            "translation:en_yusufali",
            "tafseer_group:ar-tafsir-ibn-kathir",
        )
        assertTrue(isEditionDownloading("en.sahih", isTafseer = false, activeTaskIds = activeTasks))
        assertTrue(isEditionDownloading("en:yusufali", isTafseer = false, activeTaskIds = activeTasks))
        assertTrue(isEditionDownloading("ar-tafsir-ibn-kathir", isTafseer = true, activeTaskIds = activeTasks))
        assertFalse(isEditionDownloading("ar-tafsir-ibn-kathir", isTafseer = false, activeTaskIds = activeTasks))
        assertFalse(isEditionDownloading("saheeh", isTafseer = false, activeTaskIds = activeTasks))
        assertEquals("saheeh", DEFAULT_TRANSLATION_ID)
    }

    @Test fun detectsAllMigratableAndroidRnV2StoresViaCanonicalDiscovery() {
        val tmp = java.nio.file.Files.createTempDirectory("legacy").toFile()
        val files = File(tmp, "files").also {
            File(it, "SQLite").mkdirs()
            File(it, "mmkv").mkdirs()
        }
        val dbs = File(tmp, "databases").also { it.mkdirs() }
        val prefs = File(tmp, "shared_prefs").also { it.mkdirs() }

        // Seed all 8 canonical migratable SQLite DBs (including recitation-log.db)
        AndroidLegacyMigrationDiscovery.LEGACY_USER_SQLITE_DBS.forEach { dbName ->
            File(files, "SQLite/$dbName").writeText("sqlite")
        }
        // Seed 2 migratable MMKV stores + 1 disposable cache store (must be excluded)
        File(files, "mmkv/mushaf-session").writeText("abc")
        File(files, "mmkv/i18n").writeText("ar")
        File(files, "mmkv/mushaf-layouts").writeText("cache-only")
        // Seed RKStorage & SharedPreferences XMLs
        File(dbs, "RKStorage").writeText("rk")
        File(prefs, "bayaan_widgets.xml").writeText("<map/>")
        File(prefs, "com.facebook.react.modules.i18nmanager.I18nUtil.xml").writeText("<map/>")

        val found = LegacyInventory.detect(files, dbs, prefs)
        val labels = found.map { it.label }.toSet()

        // 8 SQLite + RKStorage + 2 non-cache MMKV + 2 SharedPrefs XML = 13 migratable stores
        assertEquals(13, found.size)
        assertTrue("All discovered non-cache legacy stores must be migratable", found.all { it.migratable })
        assertTrue("recitation-log.db must be discovered", "recitation-log.db" in labels)
        assertTrue("RKStorage must be discovered and migratable", "RKStorage" in labels)
        assertTrue("mushaf-session MMKV must be discovered", "MMKV (mushaf-session)" in labels)
        assertTrue("i18n MMKV must be discovered", "MMKV (i18n)" in labels)
        assertFalse("Disposable mushaf-layouts cache must be excluded", "MMKV (mushaf-layouts)" in labels)
        assertTrue("bayaan_widgets.xml must be discovered", "bayaan_widgets.xml" in labels)
        assertTrue(
            "I18nUtil.xml must be discovered",
            "com.facebook.react.modules.i18nmanager.I18nUtil.xml" in labels,
        )
        assertTrue(found.first { it.label == "RKStorage" }.localizedDescription(isArabic = true).isNotBlank())
        val annotationsAr = found.first { it.label == "verse-annotations.db" }.localizedDescription(isArabic = true)
        assertTrue("verse-annotations.db must align with canonical bayaan-i18n العلامات المرجعية", "العلامات المرجعية" in annotationsAr)
        assertFalse("verse-annotations.db must not use divergent الإشارات المرجعية", "الإشارات المرجعية" in annotationsAr)
        val uploadsAr = found.first { it.label == "uploads.db" }.localizedDescription(isArabic = true)
        assertTrue("uploads.db must align with canonical الملفات المستوردة", "الملفات المستوردة" in uploadsAr)
        val translationsAr = found.first { it.label == "translations.db" }.localizedDescription(isArabic = true)
        assertTrue("translations.db must align with canonical الترجمات", "الترجمات" in translationsAr)
        assertFalse("translations.db must not use divergent التراجم", "التراجم" in translationsAr)
        tmp.deleteRecursively()
    }

    @Test fun readingThemePreviewScriptNeverSelectsPuaQcfFontAndModerateScaleMatchesDevelopRef() {
        assertEquals(MushafScript.MADANI_1421, resolveUnicodePreviewScript(MushafScript.QCF_V2))
        assertEquals(MushafScript.MADANI_1421, resolveUnicodePreviewScript(MushafScript.QCF_V1))
        assertEquals(MushafScript.MADANI_1421, resolveUnicodePreviewScript(MushafScript.MADANI_1421))
        assertEquals(MushafScript.MADANI_1421, resolveUnicodePreviewScript(MushafScript.MADANI_1441))
        assertEquals(MushafScript.MADANI_1405, resolveUnicodePreviewScript(MushafScript.MADANI_1405))
        assertEquals(MushafScript.INDO_PAK, resolveUnicodePreviewScript(MushafScript.INDO_PAK))

        val phone411Factor = readingThemeModerateScaleFactor(widthDp = 411, heightDp = 915)
        assertEquals(1.08714f, phone411Factor, 0.005f)
        val tablet1280Factor = readingThemeModerateScaleFactor(widthDp = 1280, heightDp = 800)
        assertEquals(1.11428f, tablet1280Factor, 0.005f)
    }

    @Test fun mushafFontScaleConversionsMatchRustAndDevelopRefBijectively() {
        // Default Arabic scale 1.0f MUST map to display level 5 (26sp preview, matching develop-ref & Rust).
        assertEquals(5, arabicScaleToLevel(1.0f))
        assertEquals(1.0f, arabicLevelToScale(5), 0.0001f)
        assertEquals(26f, mushafActualFontSizeSp(5), 0.0001f)
        assertEquals(0.75f, arabicLevelToScale(1), 0.0001f)
        assertEquals(1.32f, arabicLevelToScale(7), 0.0001f)
        assertEquals(1.80f, arabicLevelToScale(10), 0.0001f)
        for (level in 1..10) {
            assertEquals("Arabic level $level must round-trip", level, arabicScaleToLevel(arabicLevelToScale(level)))
        }

        // Default Translation/Transliteration scale 1.0f (18pt) MUST map to display level 3 (18sp preview).
        assertEquals(3, translationScaleToLevel(1.0f))
        assertEquals(1.0f, translationLevelToScale(3), 0.0001f)
        assertEquals(18f, mushafActualFontSizeSp(3), 0.0001f)
        for (level in 1..10) {
            assertEquals("Translation level $level must round-trip", level, translationScaleToLevel(translationLevelToScale(level)))
        }
        // Even after Rust's 2.5f update_app_settings clamp at level 10, display level stays 10.
        assertEquals(10, translationScaleToLevel(2.5f))
    }

    @Test fun migrationDiagnosticsLocalizeAllRustCategoriesStagesAndStatusesInArabic() {
        val assetsDir = tempFolder.newFolder("mig_i18n_assets")
        val userDb = File(tempFolder.root, "mig_i18n_user.db")
        BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDb.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        ).use { engine ->
            val controller = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialLanguage = LanguageCode.EN,
                initialChoice = AppLanguageChoice.EN,
            )
            val enStrings = controller.strings.value

            val rustCategories = listOf(
                "bookmarks", "notes", "highlights", "playlists", "playlist_items",
                "favorite_adhkar", "tasbih_daily_counts", "custom_reciters", "user_uploads",
                "recitation_takes", "recitation_take_ayat", "recitation_word_results",
                "recitation_dismissed_flags", "timestamps_cached_surahs", "timestamps_ayahs",
                "tafaseer_editions", "tafaseer_verses", "translation_editions", "translation_verses",
                "favorite_reciters", "favorite_surahs", "listening_history", "downloaded_surahs",
                "khatmah_plans",
            )
            val rustStages = listOf(
                "prepare", "verse_annotations", "playlists", "adhkar", "uploads",
                "recitation_log", "timestamps_cache", "offline_editions", "key_value_and_mmkv",
                "widgets_and_app_group", "finalize",
            )
            val rustStatuses = listOf("completed", "in_progress", "pending", "skipped", "failed", "cancelled")

            rustCategories.forEach { cat ->
                val en = localizedVerificationCategoryLabel(cat, enStrings)
                assertTrue("Category '$cat' English must be non-blank", en.isNotBlank() && '_' !in en)
            }
            assertEquals("12 → 12", formatMigrationCountTransition(12L, 12L, enStrings))

            controller.setLanguageChoice(AppLanguageChoice.AR, syncSystemLocale = false)
            val arStrings = controller.strings.value

            rustCategories.forEach { cat ->
                val ar = localizedVerificationCategoryLabel(cat, arStrings)
                assertTrue("Category '$cat' must localize to Arabic (got: $ar)", ar.any { it in '\u0600'..'\u06FF' })
                assertFalse("Category '$cat' Arabic must not contain raw snake_case key", ar.contains('_'))
                assertTrue("Category '$cat' Arabic must not leak ASCII letters (got: $ar)", ar.none { it in 'a'..'z' || it in 'A'..'Z' })
            }
            // Canonical Rust bayaan-i18n glossary alignment
            assertEquals(arStrings.get("common:terms.bookmarks"), localizedVerificationCategoryLabel("bookmarks", arStrings))
            assertEquals(arStrings.get("collection:collectionScreen.loved"), localizedVerificationCategoryLabel("favorite_surahs", arStrings))
            assertEquals(arStrings.get("common:terms.uploads"), localizedVerificationCategoryLabel("user_uploads", arStrings))
            assertEquals(arStrings.get("common:terms.translations"), localizedVerificationCategoryLabel("translation_editions", arStrings))
            assertEquals(arStrings.get("common:terms.downloads"), localizedVerificationCategoryLabel("downloaded_surahs", arStrings))

            rustStages.forEach { stage ->
                val ar = localizedMigrationStageLabel(stage, arStrings)
                assertTrue("Stage '$stage' must localize to Arabic (got: $ar)", ar.any { it in '\u0600'..'\u06FF' })
                assertFalse("Stage '$stage' Arabic must not contain raw snake_case key", ar.contains('_'))
            }

            rustStatuses.forEach { status ->
                val ar = localizedMigrationJournalStatus(status, isArabic = true)
                assertTrue("Status '$status' must localize to Arabic (got: $ar)", ar.any { it in '\u0600'..'\u06FF' })
                assertFalse("Status '$status' Arabic must not echo raw English", ar.equals(status, ignoreCase = true))
            }

            val arTransition = formatMigrationCountTransition(5L, 5L, arStrings)
            assertTrue("Arabic transition must use ← and Arabic-Indic digits (got: $arTransition)", "←" in arTransition && "→" !in arTransition && "٥" in arTransition)

            val arCancelled = localizedMigrationFailureMessage(AndroidUpgradeFailure.Cancelled(5, 10), arStrings)
            assertTrue("AR Cancelled must use Arabic-Indic ٥ and ١٠ (got: $arCancelled)", "٥" in arCancelled && "١٠" in arCancelled && arCancelled.none { it in 'a'..'z' || it in 'A'..'Z' })

            val failReport = FfiMigrationVerificationReport(
                passed = false,
                migrationCompleted = true,
                journalStagesCompleted = 10u,
                journalStagesTotal = 10u,
                categories = emptyList(),
                mediaContinuity = FfiMediaContinuityReport(0u, 0uL, 0u, 0u, 0u, 0u, 0u, emptyList()),
                verificationChecksum = "abc",
                mismatches = listOf("bm mismatch", "notes mismatch"),
            )
            val arVerFail = localizedMigrationFailureMessage(AndroidUpgradeFailure.VerificationFailed(failReport), arStrings)
            assertTrue("AR VerificationFailed must use Arabic-Indic mismatch count ٢ (got: $arVerFail)", "٢" in arVerFail && "بياناتك السابقة محفوظة بأمان" in arVerFail)
            assertTrue("AR MigrationFailed must localize cleanly", localizedMigrationFailureMessage(AndroidUpgradeFailure.MigrationFailed("SQLiteException: locked"), arStrings).any { it in '\u0600'..'\u06FF' })

            assertNull(localizeMigrationNote("technical ok note", passed = true, isArabic = true))
            val arFailNote = localizeMigrationNote("source=3, migrated=2", passed = false, isArabic = true)
            assertTrue(arFailNote != null && arFailNote.any { it in '\u0600'..'\u06FF' })
            assertEquals("source=3, migrated=2", localizeMigrationNote("source=3, migrated=2", passed = false, isArabic = false))
        }
    }

    @Test fun everySettingsI18nKeyResolvesInBothEnglishAndArabicViaLiveRustEngine() {
        val assetsDir = tempFolder.newFolder("i18n_audit_assets")
        val userDb = File(tempFolder.root, "i18n_audit_user.db")
        BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDb.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        ).use { engine ->
            val requiredKeys = mutableListOf(
                // MushafSettingsPage canonical keys (zero invented keys!)
                "settings:mushafSettings.title",
                "settings:mushafSettings.viewTypeHeader",
                "settings:mushafSettings.viewMushaf",
                "settings:mushafSettings.viewList",
                "settings:mushafSettings.scrollDirectionHeader",
                "settings:mushafSettings.horizontal",
                "settings:mushafSettings.vertical",
                "settings:mushafSettings.pageDesignHeader",
                "settings:mushafSettings.fullscreen",
                "settings:mushafSettings.book",
                "settings:mushafSettings.readingThemeHeader",
                "settings:mushafSettings.system",
                "settings:mushafSettings.wordByWordHeader",
                "settings:mushafSettings.wordByWord",
                "settings:mushafSettings.englishMeanings",
                "settings:mushafSettings.transliteration",
                "settings:mushafSettings.arabicFontSize",
                "settings:mushafSettings.fontSize",
                "settings:mushafSettings.translation",
                "settings:mushafSettings.translationSource",
                "settings:mushafSettings.textThicknessHeader",
                "settings:mushafSettings.weights.normal.label",
                "settings:mushafSettings.weights.normal.description",
                "settings:mushafSettings.weights.medium.label",
                "settings:mushafSettings.weights.medium.description",
                "settings:mushafSettings.weights.bold.label",
                "settings:mushafSettings.weights.bold.description",
                "settings:mushafSettings.divineNamesHeader",
                "settings:mushafSettings.highlightAllah",
                "settings:mushafSettings.highlightAllahHelper",
                "settings:mushafSettings.thematicHighlighting",
                "settings:mushafSettings.thematicHelper",
                "settings:mushafSettings.fontHeader",
                "settings:mushafSettings.tajweedColoring",
                "settings:mushafSettings.tajweedDescription",
                "settings:mushafSettings.hafsOnlyTajweed",
                "settings:mushafSettings.hafsOnlyFont",
                "settings:mushafSettings.fonts.dkV1.label",
                "settings:mushafSettings.fonts.dkV1.description",
                "settings:mushafSettings.fonts.dkV2.label",
                "settings:mushafSettings.fonts.dkV2.description",
                "settings:mushafSettings.fonts.indopak.label",
                "settings:mushafSettings.fonts.indopak.description",
                "settings:mushafSettings.fonts.qcfV2.label",
                "settings:mushafSettings.fonts.qcfV2.description",
                "settings:mushafSettings.rewayahHeader",
                "settings:mushafSettings.showDifferences",
                "settings:mushafSettings.colorLegend",
                "settings:mushafSettings.legendV2.summary.words",
                "settings:mushafSettings.legendV2.summary.wordsAndSilah",
                "settings:mushafSettings.legendV2.labels.wordVariant",
                "settings:mushafSettings.legendV2.descriptions.wordVariant",
                "settings:mushafSettings.legendV2.labels.silah",
                "settings:mushafSettings.legendV2.descriptions.silah",
                "settings:mushafSettings.currentlyReading",
                "settings:mushafSettings.nowReading",
                "settings:mushafSettings.rewayahExpandLabel",
                "settings:mushafSettings.rewayahCollapseLabel",
                "settings:mushafSettings.previewUnavailableHeader",
                "settings:mushafSettings.previewUnavailableLabel",
                "settings:mushafSettings.indopakHafsOnly",
                "settings:mushafSettings.qcfOtherRewayat",
                "settings:mushafSettings.on",
                "settings:mushafSettings.off",
                // Storage, ReadingTheme, Language, ContentManager, Hub core keys
                "settings:storage.breakdownHeader",
                "settings:storage.manageHeader",
                "settings:storage.removeDownloadsTitle",
                "settings:storage.clearCacheTitle",
                "content:errors.storageLoadFailed",
                "content:units.bytes",
                "content:units.kb",
                "content:units.mb",
                "content:units.gb",
                "common:terms.tafseer",
                "settings:readingTheme.disclosure",
                "settings:readingTheme.system",
                "settings:readingTheme.light",
                "settings:readingTheme.dark",
                "common:language.title",
                "common:language.system",
                "common:language.restartNote",
            )
            // Every taxonomy rewayah slug must resolve long + description keys in EN and AR.
            engine.rewayahTaxonomy().forEach { entry ->
                requiredKeys += "content:rewayah.long.${entry.slug}"
                requiredKeys += "content:rewayah.description.${entry.slug}"
            }

            for (lang in listOf(FfiLanguageCode.EN, FfiLanguageCode.AR)) {
                engine.setLanguage(lang)
                for (key in requiredKeys) {
                    val resolved = engine.translate(key)
                    assertFalse(
                        "i18n key '$key' missing in $lang (returned raw key)",
                        resolved == key || resolved.isBlank(),
                    )
                }
            }
        }
    }

    // @ai-start
    private fun reciter(id: String, vararg rewayat: Pair<RewayahId, Int>) = Reciter(
        id = id,
        name = id,
        nameArabic = null,
        imageUrl = null,
        rewayat = rewayat.mapIndexed { index, (rewayah, total) ->
            ReciterRewayah(
                id = "$id-$index",
                reciterId = id,
                name = rewayah.shortLabel,
                rewayahId = rewayah,
                style = RecitationStyle.MURATTAL,
                serverUrl = "",
                surahTotal = total,
                surahList = (1..total).toList(),
            )
        },
    )

    @Test fun defaultRewayahIsHafsThenTheFirstCompleteOne() {
        fun pick(vararg rewayat: Pair<RewayahId, Int>) = reciter("r", *rewayat).defaultRewayah()?.id
        assertEquals("r-1", pick(RewayahId.WARSH to 114, RewayahId.HAFS to 114))
        assertEquals("r-0", pick(RewayahId.HAFS to 5, RewayahId.WARSH to 114))
        assertEquals("r-0", pick(RewayahId.WARSH to 114))
        assertEquals("r-1", pick(RewayahId.SUSI to 30, RewayahId.WARSH to 114))
        assertEquals("r-0", pick(RewayahId.SUSI to 30))
        assertNull(pick())
    }

    @Test fun defaultReciterFallsBackToTheBuiltInOneThenToHafs() {
        val warsh = reciter("warsh", RewayahId.WARSH to 114)
        val hafs = reciter("hafs", RewayahId.HAFS to 114)
        val builtIn = reciter(BUILT_IN_DEFAULT_RECITER_ID, RewayahId.HAFS to 114)
        val all = listOf(warsh, hafs, builtIn)
        assertEquals(builtIn, resolveDefaultReciter(all, null))
        assertEquals(builtIn, resolveDefaultReciter(all, "left-the-catalogue"))
        assertEquals(warsh, resolveDefaultReciter(all, "warsh"))
        assertEquals(hafs, resolveDefaultReciter(listOf(warsh, hafs), null))
        assertEquals(warsh, resolveDefaultReciter(listOf(warsh), null))
        assertNull(resolveDefaultReciter(emptyList(), "warsh"))
    }
    // @ai-end

    // @ai-start
    @Test fun deletingATranslationLeavesTheOtherActiveOnesAlone() {
        val active = listOf("saheeh", "en.asad")
        assertEquals(active, activeTranslationsAfterDelete(active, "pickthall", "saheeh"))
        assertEquals(listOf("saheeh"), activeTranslationsAfterDelete(active, "en.asad", "saheeh"))
        assertEquals(listOf("saheeh"), activeTranslationsAfterDelete(listOf("en.asad"), "en.asad", "saheeh"))
        assertEquals(emptyList<String>(), activeTranslationsAfterDelete(emptyList(), "en.asad", "saheeh"))
    }

    private fun task(id: String, state: DownloadState) = DownloadTask(
        id = id,
        title = id,
        subtitle = "",
        category = StorageCategory.TRANSLATIONS,
        bytesDownloaded = 0,
        totalBytes = 1,
        state = state,
    )

    @Test fun editionTasksAreFoundByPrefixedAndSanitisedIds() {
        val tasks = listOf(
            task("translation:en_yusufali", DownloadState.FAILED),
            task("tafseer_group:16", DownloadState.PAUSED),
            task("tafseer_group:169", DownloadState.COMPLETED),
        )
        assertEquals(tasks[0], editionTask("en:yusufali", isTafseer = false, tasks = tasks))
        assertEquals(tasks[1], editionTask("16", isTafseer = true, tasks = tasks))
        assertNull(editionTask("16", isTafseer = false, tasks = tasks))
        assertEquals(setOf("16"), incompleteTafseerIds(listOf("16", "169", "14"), tasks))
    }

    // @ai-start
    @Test fun aDeletedTafseerIsReplacedByTheLatestDownload() {
        fun entry(id: String, downloadedAtMs: Long?) = FfiTafseerCatalogEntry(
            identifier = id,
            language = "en",
            name = id,
            englishName = id,
            authorName = null,
            direction = TextDirection.LTR,
            installState = FfiEditionInstallState.INSTALLED,
            isRecommended = false,
            verseCount = 6236u,
            downloadedAtMs = downloadedAtMs,
        )
        assertEquals(
            listOf("new", "old", "unknown"),
            tafseerIdsNewestFirst(listOf(entry("unknown", null), entry("old", 1L), entry("new", 2L))),
        )
    }
    // @ai-end

    @Test fun aRequestedDownloadFailsOnlyAfterItWasSeenUnderway() {
        val edition = RequestedEdition("16", isTafseer = true)
        fun step(seen: Boolean, state: DownloadState?, installed: Set<String> = emptySet()) =
            trackRequestedDownloads(
                requested = mapOf(edition to seen),
                tasks = listOfNotNull(state?.let { task("tafseer_group:16", it) }),
                installedIds = installed,
            )
        // A task left FAILED by an earlier attempt must not raise the message at the tap.
        assertEquals(RequestedDownloads(mapOf(edition to false), null), step(false, DownloadState.FAILED))
        assertEquals(RequestedDownloads(mapOf(edition to false), null), step(false, null))
        assertEquals(RequestedDownloads(mapOf(edition to true), null), step(false, DownloadState.RUNNING))
        assertEquals(RequestedDownloads(emptyMap(), edition), step(true, DownloadState.FAILED))
        assertEquals(RequestedDownloads(emptyMap(), null), step(true, DownloadState.COMPLETED))
        // Cancelled elsewhere, or imported from files already on disk.
        assertEquals(RequestedDownloads(emptyMap(), null), step(true, null))
        assertEquals(RequestedDownloads(emptyMap(), null), step(false, null, installed = setOf("16")))
        // @ai-start
        // A tap on a paused row keeps waiting until the resume takes hold.
        assertEquals(RequestedDownloads(mapOf(edition to false), null), step(false, DownloadState.PAUSED))
        assertEquals(RequestedDownloads(mapOf(edition to true), null), step(true, DownloadState.PAUSED))
        // @ai-end
    }

    @Test fun onlyLowerCountsCountAsRemovedSinceTheImport() {
        fun category(source: UInt, migrated: UInt, passed: Boolean) =
            FfiCategoryVerification("bookmarks", source, migrated, passed, null)
        fun report(categories: List<FfiCategoryVerification>, mismatches: List<String>) =
            FfiMigrationVerificationReport(
                passed = mismatches.isEmpty(),
                migrationCompleted = true,
                journalStagesCompleted = 10u,
                journalStagesTotal = 10u,
                categories = categories,
                mediaContinuity = FfiMediaContinuityReport(0u, 0uL, 0u, 0u, 0u, 0u, 0u, emptyList()),
                verificationChecksum = "abc",
                mismatches = mismatches,
            )
        val lower = category(5u, 4u, passed = false)
        assertTrue(onlyItemsRemovedSinceImport(report(listOf(lower), listOf("bookmarks"))))
        assertFalse(onlyItemsRemovedSinceImport(report(listOf(lower), listOf("bookmarks", "journal"))))
        assertFalse(onlyItemsRemovedSinceImport(report(emptyList(), listOf("journal"))))
        assertFalse(onlyItemsRemovedSinceImport(report(listOf(category(5u, 5u, true)), emptyList())))
        assertEquals(
            "أُزيلت عناصر منذ الاستيراد",
            localizeMigrationNote("rows removed after the import", passed = true, isArabic = true),
        )
    }
    // @ai-end
}
