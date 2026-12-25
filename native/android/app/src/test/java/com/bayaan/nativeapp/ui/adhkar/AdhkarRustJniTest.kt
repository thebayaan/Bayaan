package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiSuperCategorySection
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Authentic live host-JNI verification of the Rust-backed Adhkar & Tasbeeh domain:
 * - Verified v9 catalog: **29 super-categories** (13 Main + 16 Other), **134 subcategories**,
 *   **412 adhkar items**
 * - All **58 dark/light illustration PNGs** (`adhkar-images/<superId>-{dark,light}.png`)
 * - All **425 bundled MP3s** (`406` regular + `19` evening) and **13 active evening overrides**
 * - Tasbeeh increment / target completion / reset & Morning-vs-Evening count key isolation
 *   persisted strictly in Rust `UserDb` (zero `SharedPreferences`)
 * - Saved Adhkar toggle & Play-All queue persisted strictly in Rust `UserDb`
 * - Play-All & single-card audio session transitions, manual swipe switching, `PlaybackStatus.ENDED`,
 *   `LOADING -> PLAYING` transitions, seek persistence, per-dhikr repeat isolation, and live
 *   [BayaanPlaybackController] Quran vs Adhkar channel isolation
 * - Canonical Rust/iOS RN-v2 migration JSON schemas (`adhkar-settings-v1` & `adhkar-session-v1`)
 * - Multi-segment Arabic Quran block separation & Latin translation/transliteration spacing
 */
class AdhkarRustJniTest : AdhkarRustJniTestBase() {

    @Test
    fun catalogHydratesExact29SuperCategories134Subcategories412ItemsAnd58Illustrations() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_catalog_counts"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)

            assertTrue("Adhkar catalog must match verified v9 SHA-256", backend.isVerifiedV9())

            val allSuper = backend.listSuperCategories()
            val main = backend.bentoInterleaved(FfiSuperCategorySection.MAIN)
            val other = backend.bentoInterleaved(FfiSuperCategorySection.OTHER)

            assertEquals("Expected 29 super-categories", 29, allSuper.size)
            assertEquals("Expected 13 Main super-categories", 13, main.size)
            assertEquals("Expected 16 Other super-categories", 16, other.size)

            val uniqueSubcategoryIds = LinkedHashSet<String>()
            val uniqueDhikrIds = LinkedHashSet<String>()
            for (sc in allSuper) {
                val bundle = backend.getAdhkarForSuperCategory(sc.id)
                assertTrue("Super-category ${sc.id} must have items", bundle.totalItems > 0u)
                for (group in bundle.categoryGroups) {
                    uniqueSubcategoryIds += group.categoryId
                    for (item in group.adhkar) {
                        uniqueDhikrIds += item.id
                    }
                }
            }

            assertEquals("Expected exact 134 subcategories across 29 super-categories", 134, uniqueSubcategoryIds.size)
            assertEquals("Expected exact 412 unique adhkar items", 412, uniqueDhikrIds.size)

            val illustrations = backend.allIllustrations()
            assertEquals("Expected 29 illustration pairs (58 dark/light PNGs)", 29, illustrations.size)
            val allKeys = illustrations.flatMap { listOf(it.darkKey, it.lightKey) }.toSet()
            assertEquals("Expected 58 distinct dark/light illustration keys", 58, allKeys.size)

            val imagesDir = File(session.assetsDir, "adhkar-images")
            assertTrue("Staged adhkar-images directory must exist: ${imagesDir.absolutePath}", imagesDir.isDirectory)
            for (key in allKeys) {
                val png = File(imagesDir, "$key.png")
                assertTrue("Missing bundled Bento PNG: ${png.absolutePath}", png.isFile && png.length() > 0L)
            }
        }
    }

    @Test
    fun bundledAudioAuditCovers425Mp3sAnd13ActiveEveningOverrides() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_audio_audit"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)

            val audit = backend.auditBundledAudio()
            assertEquals("Expected 425 total bundled MP3s", 425u, audit.totalBundledMp3s)
            assertEquals("Expected 406 regular MP3s", 406u, audit.regularMp3s)
            assertEquals("Expected 19 evening MP3s", 19u, audit.eveningMp3s)
            assertEquals("Expected 13 active evening overrides", 13u, audit.activeEveningOverrides)
            assertTrue(
                "Zero unbundled referenced files expected: ${audit.unbundledReferencedFiles}",
                audit.unbundledReferencedFiles.isEmpty(),
            )

            val eveningBundle = backend.getAdhkarForSuperCategory("evening-adhkar")
            val eveningItems = eveningBundle.categoryGroups.flatMap { it.adhkar }
            assertEquals(21, eveningItems.size)

            var verifiedOverrides = 0
            val audioDir = File(session.assetsDir, "audio/adhkar")
            assertTrue("Staged audio/adhkar dir must exist", audioDir.isDirectory)

            for (item in eveningItems) {
                val detailedEvening = backend.resolveAudioDetailed("evening-adhkar", item.id)
                assertNotNull("Evening audio must resolve for ${item.id}", detailedEvening)
                val resolved = detailedEvening!!
                if (resolved.isOverride) {
                    verifiedOverrides += 1
                    assertTrue("Override must be flagged as evening file", resolved.isEveningFile)
                    assertTrue("Override must be bundled", resolved.isBundled)
                    val fileName = resolved.audioFile
                    assertNotNull(fileName)
                    assertTrue(
                        "Evening override must use adhkar_evening_*.mp3, got $fileName",
                        fileName!!.startsWith("adhkar_evening_"),
                    )
                    val morningRef = backend.resolveAudioDetailed("morning-adhkar", item.id)
                    assertNotEquals(
                        "Evening override audio must differ from Morning audio for ${item.id}",
                        morningRef?.audioFile,
                        fileName,
                    )
                    assertTrue(
                        "Evening override MP3 must be staged on disk: $fileName",
                        File(audioDir, fileName).isFile,
                    )
                }
            }
            assertEquals("Expected 13 active evening overrides resolved in evening-adhkar", 13, verifiedOverrides)
        }
    }

    @Test
    fun tasbeehCounterPersistsIncrementTargetCompletionResetAndWidgetCallbackInRustUserDb() = runBlocking {
        val fixedNowMs = 1_760_000_000_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_tasbeeh_userdb"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val bridge = RecordingPlayerBridge()
            val widgetUpdates = mutableListOf<Triple<String, Int, Int>>()
            val store = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                onWidgetProgressChanged = { superId, completed, total ->
                    widgetUpdates += Triple(superId, completed, total)
                },
                ioDispatcher = Dispatchers.Unconfined,
            )
            store.hydrate(LanguageCode.EN, heroSeed = 7L)

            val morningBundle = store.loadSuperCategory("morning-adhkar")
            assertNotNull(morningBundle)
            val multiRepeatDhikr = morningBundle!!.categoryGroups
                .flatMap { it.adhkar }
                .first { it.repeatCount.toInt() >= 3 }
            val target = multiRepeatDhikr.repeatCount.toInt()

            // Morning and Evening count keys must stay strictly isolated in Rust
            val morningKey = store.countKeyFor(multiRepeatDhikr.id, "morning-adhkar")
            val eveningKey = store.countKeyFor(multiRepeatDhikr.id, "evening-adhkar")
            assertNotEquals("Morning and evening must use distinct Rust count keys", morningKey, eveningKey)

            assertEquals(0, store.countFor(multiRepeatDhikr.id, "morning-adhkar"))

            // Increment all the way to target completion
            val firstCount = store.incrementTasbeeh(multiRepeatDhikr.id, "morning-adhkar", target)
            assertEquals(1, firstCount)
            for (step in 2..target) {
                val nextCount = store.incrementTasbeeh(multiRepeatDhikr.id, "morning-adhkar", target)
                assertEquals(step, nextCount)
            }
            assertEquals(target, store.countFor(multiRepeatDhikr.id, "morning-adhkar"))
            assertEquals(0, store.countFor(multiRepeatDhikr.id, "evening-adhkar"))
            assertTrue("Widget progress callback must fire for Morning Adhkar", widgetUpdates.isNotEmpty())
            assertTrue("Completed item count must reflect target completion", widgetUpdates.last().second >= 1)

            // Verify persisted completion in UserDb via fresh AdhkarStore instance
            val reloadedStore = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            reloadedStore.hydrate(LanguageCode.EN, heroSeed = 7L)
            assertEquals(
                "Persisted Tasbeeh count must survive reload from Rust UserDb",
                target,
                reloadedStore.countFor(multiRepeatDhikr.id, "morning-adhkar"),
            )
            val summaryCompleted = backend.getAdhkarDailySummary(AdhkarLocalTime.now(fixedNowMs))
            assertTrue(
                "Reaching target count must mark completed = true in UserDb",
                summaryCompleted.entries.firstOrNull { it.dhikrKey == morningKey }?.completed == true,
            )

            // Reset clears count to 0 in Rust UserDb
            reloadedStore.resetTasbeeh(multiRepeatDhikr.id, "morning-adhkar")
            assertEquals(0, reloadedStore.countFor(multiRepeatDhikr.id, "morning-adhkar"))
            val summary = backend.getAdhkarDailySummary(AdhkarLocalTime.now(fixedNowMs))
            val persistedRow = summary.entries.firstOrNull { it.dhikrKey == morningKey }
            assertEquals(0u, persistedRow?.count ?: 0u)

            store.disposeUiMirror()
            reloadedStore.disposeUiMirror()
        }
    }

    @Test
    fun savedAdhkarToggleAndPlayAllQueuePersistStrictlyInRustUserDb() = runBlocking {
        val fixedNowMs = 1_760_000_100_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_saved_userdb"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val bridge = RecordingPlayerBridge()
            val store = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            store.hydrate(LanguageCode.EN, heroSeed = 11L)

            val morningItems = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }
            val firstId = morningItems[0].id
            val secondId = morningItems[1].id

            assertEquals(0, store.state.value.savedCount)
            assertTrue(store.toggleFavorite(firstId))
            assertTrue(store.toggleFavorite(secondId))
            assertEquals(2, store.state.value.savedCount)
            assertTrue(backend.isFavoriteDhikr(firstId))
            assertTrue(backend.isFavoriteDhikr(secondId))

            val savedQueue = backend.buildPlayAllQueueForSaved()
            assertEquals(SAVED_ADHKAR_LIST_ID, savedQueue.listId)
            assertEquals(2, savedQueue.items.size)

            // Reload fresh store from UserDb
            val reloaded = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            reloaded.hydrate(LanguageCode.EN, heroSeed = 11L)
            assertEquals(2, reloaded.state.value.savedCount)
            assertEquals(2, reloaded.loadSavedAdhkar().size)

            // Toggle first off
            assertFalse(reloaded.toggleFavorite(firstId))
            assertEquals(1, reloaded.state.value.savedCount)
            assertFalse(backend.isFavoriteDhikr(firstId))

            store.disposeUiMirror()
            reloaded.disposeUiMirror()
        }
    }

    @Test
    fun rnV2MigratedJsonSchemasDecodeLosslesslyForAdhkarSettingsAndSession() = runBlocking {
        val fixedNowMs = 1_760_000_300_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_migration_schemas"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)

            // 1. Canonical Rust A10 migration JSON for `adhkar-settings-v1` (`engine_helpers.rs:1556-1643`)
            val migratedSettingsJson = """
                {
                  "readingAidsByLanguage": {
                    "en": {"showTranslation": false, "showTransliteration": true},
                    "ar": {"showTranslation": true, "showTransliteration": false}
                  },
                  "arabicFontSize": 34.0,
                  "translationFontSize": 22.0,
                  "transliterationFontSize": 18.0
                }
            """.trimIndent()
            backend.setPreference(AdhkarLayoutSettings.PREF_KEY, migratedSettingsJson, fixedNowMs)

            val enLoaded = AdhkarLayoutSettingsPersistence.load(backend, LanguageCode.EN)
            assertEquals(7, enLoaded.arabicFontStep)
            assertEquals(34f, enLoaded.arabicFontSizeSp, 0.01f)
            assertEquals(4, enLoaded.translationFontStep)
            assertEquals(3, enLoaded.transliterationFontStep)
            assertFalse("EN translation override from RN v2 migration must survive", enLoaded.showTranslation)
            assertTrue("EN transliteration override from RN v2 migration must survive", enLoaded.showTransliteration)

            val arLoaded = AdhkarLayoutSettingsPersistence.load(backend, LanguageCode.AR)
            assertTrue("AR translation override must stay isolated from EN", arLoaded.showTranslation)
            assertFalse("AR transliteration must stay OFF", arLoaded.showTransliteration)

            // Re-encoding emits canonical `arabicFontSize` & `readingAidsByLanguage` (never legacy `*FontStep`)
            val updatedEn = enLoaded.withShowTranslation(LanguageCode.EN, true)
            val reEncoded = Json.parseToJsonElement(updatedEn.toJson()).jsonObject
            assertEquals(34.0, reEncoded["arabicFontSize"]!!.jsonPrimitive.double, 0.01)
            assertEquals(22.0, reEncoded["translationFontSize"]!!.jsonPrimitive.double, 0.01)
            assertEquals(18.0, reEncoded["transliterationFontSize"]!!.jsonPrimitive.double, 0.01)
            assertTrue(reEncoded.containsKey("readingAidsByLanguage"))
            val arEntry = reEncoded["readingAidsByLanguage"]!!.jsonObject["ar"]!!.jsonObject
            assertTrue("Editing EN must never mutate AR entry", arEntry["showTranslation"]!!.jsonPrimitive.boolean)

            // 2. Canonical Rust A10 migration JSON for `adhkar-session-v1` (`user_migrate.rs:6294-6396`, lowercase enums!)
            val queue = backend.buildPlayAllQueueForSuperCategory("morning-adhkar")
            val firstItem = queue.items.first()
            val migratedSessionJson = """
                {
                  "listId": "morning-adhkar",
                  "listTitle": "Morning Adhkar",
                  "index": 0,
                  "mode": "all",
                  "loopSingle": false,
                  "status": "paused",
                  "positionSec": 12.5,
                  "durationSec": 45.0,
                  "lastActiveAtMs": $fixedNowMs,
                  "items": [
                    {
                      "index": 0,
                      "dhikrId": "${firstItem.dhikrId}",
                      "categoryId": "${firstItem.categoryId}",
                      "audioFile": "${firstItem.audioFile ?: ""}",
                      "playable": true,
                      "repeatCount": ${firstItem.repeatCount},
                      "preview": "Ayat al-Kursi"
                    }
                  ]
                }
            """.trimIndent()
            backend.setPreference(ADHKAR_SESSION_PREF_KEY, migratedSessionJson, fixedNowMs)

            val bridge = RecordingPlayerBridge()
            val coordinator = AdhkarSessionRuntime.forBridge(
                playerBridge = bridge,
                backend = backend,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            val restored = coordinator.hydrateSessionIfNeeded()
            assertNotNull("Lowercase RN v2 migrated adhkar-session-v1 must restore cleanly", restored)
            assertEquals("morning-adhkar", restored!!.listId)
            assertEquals(FfiAdhkarPlaybackMode.ALL, restored.mode)
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, restored.status)
            assertEquals(12.5, restored.positionSec, 0.01)

            // Re-encoding emits lowercase `"all"` / `"paused"` compatible with Rust & iOS
            val encodedJson = Json.parseToJsonElement(AdhkarSessionJson.encode(restored)).jsonObject
            assertEquals("all", encodedJson["mode"]!!.jsonPrimitive.content)
            assertEquals("paused", encodedJson["status"]!!.jsonPrimitive.content)

            // Resuming restored session dispatches StartAdhkarSession + SeekTo(12_500ms)
            coordinator.toggleSessionPlayback(artistLabel = "Adhkar", localizedListTitle = "Morning Adhkar")
            assertTrue(bridge.commands.any { it is AudioCommand.StartAdhkarSession && it.autoPlay })
            assertTrue(bridge.commands.any { it is AudioCommand.SeekTo && it.positionMs == 12_500L })
        }
    }

    @Test
    fun arabicAndTranslationSegmentationPreserveSpacesAndQuranBlockBoundaries() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_segmentation_parity"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val morningItems = backend.getAdhkarForSuperCategory("morning-adhkar")
                .categoryGroups
                .flatMap { it.adhkar }

            // 1. Dhikr #75 (Ayat al-Kursi) and #76 (Three Quls) must split prose & Quran into separate blocks
            for (targetId in listOf("75", "76")) {
                val dhikr = morningItems.firstOrNull { it.id == targetId }
                assertNotNull("Expected morning dhikr id=$targetId", dhikr)
                val passages = backend.resolvedQuranPassages(dhikr!!.id)
                assertNotNull("Expected resolved Quran passages for dhikr id=$targetId", passages)
                val segments = backend.parseArabicSegments(dhikr.arabic, passages!!.ranges)
                val blocks = buildAdhkarArabicBlocks(segments, passages.resolvedTexts)

                assertTrue(
                    "dhikr id=$targetId must contain at least one standalone QuranBlock",
                    blocks.any { it is AdhkarArabicBlock.QuranBlock },
                )
                assertTrue(
                    "dhikr id=$targetId must contain prose TextBlock(s) separated from QuranBlock",
                    blocks.any { it is AdhkarArabicBlock.TextBlock },
                )
                for (block in blocks) {
                    if (block is AdhkarArabicBlock.TextBlock) {
                        val joined = joinArabicTextBlockSegments(block.segments)
                        assertFalse("Joined prose must never concatenate Bismillah directly onto Qul", joined.contains("الرحيمقُلْ"))
                        assertFalse("Joined prose must never concatenate Isti'adhah directly onto Allahu", joined.contains("الرّجيمِاللَّهُ"))
                    }
                }
            }

            // 2. Multi-segment translation must insert ' ' between segments and '\n' before non-numeric REFERENCE labels
            val dhikr76 = morningItems.first { it.id == "76" }
            val trSegments = backend.segmentTranslation(dhikr76.translation)
            assertTrue("Expected multiple translation segments for dhikr 76", trSegments.size > 2)
            val joinedTranslation = joinAdhkarTranslationSegments(trSegments)
            assertFalse(
                "Translation segments must never glue without spaces (e.g. 'Al-Ikhlas112' or 'ofAl-Falaq')",
                joinedTranslation.contains(")In") || joinedTranslation.contains(".Say"),
            )
            val nonNumericRefIdx = trSegments.indexOfFirst { seg ->
                seg.kind == com.bayaan.core.ffi.FfiAdhkarTranslationSegmentKind.REFERENCE &&
                    !(seg.text.isNotEmpty() && seg.text.all { it in '0'..'9' })
            }
            if (nonNumericRefIdx > 0) {
                assertTrue(
                    "Non-numeric REFERENCE segment must start on a new line",
                    joinedTranslation.contains("\n${trSegments[nonNumericRefIdx].text}"),
                )
            }
        }
    }

    @Test
    fun all134SubcategoriesAnd412AdhkarLocalizeToArabicWithZeroEnglishLeaks() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_ar_all_short_titles"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val allSuperCategories = backend.listSuperCategories()
            val enStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            ).strings.value

            assertEquals(
                "Morning & Evening",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Words of remembrance for morning and evening",
                    shortTitle = "Morning & Evening",
                    strings = enStrings,
                ),
            )
            assertEquals(
                "Wedding Night",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "The groom\u2019s supplication on the wedding night or when buying an animal",
                    shortTitle = "Wedding Night",
                    strings = enStrings,
                ),
            )

            val arStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.AR,
            ).strings.value

            assertEquals(
                "أذكار الصباح والمساء",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Words of remembrance for morning and evening",
                    shortTitle = "Morning & Evening",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "دعاء الاستفتاح",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Invocations for the beginning of the prayer",
                    shortTitle = "Opening Prayer",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "في الركوع",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Invocations during Ruki' (bowing in prayer)",
                    shortTitle = "During Ruku",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "قبل النوم",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "What to say before sleeping",
                    shortTitle = "Before Sleep",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "دخول المنزل",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "What to say when entering the home",
                    shortTitle = "Entering Home",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "قبل الطعام",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Invocations before eating",
                    shortTitle = "Before Eating",
                    strings = arStrings,
                ),
            )
            assertEquals(
                "دعاء السفر",
                localizedAdhkarCategoryShortTitle(
                    rawTitle = "Invocation for traveling",
                    shortTitle = "Starting Travel",
                    strings = arStrings,
                ),
            )

            var checkedGroups = 0
            var checkedDhikrs = 0
            for (superCat in allSuperCategories) {
                val bundle = backend.getAdhkarForSuperCategory(superCat.id)
                for (group in bundle.categoryGroups) {
                    checkedGroups++
                    val arGroup = localizedAdhkarCategoryShortTitle(
                        rawTitle = group.categoryTitle,
                        shortTitle = group.shortTitle,
                        strings = arStrings,
                        categoryId = group.categoryId,
                        superCategory = superCat,
                        allCategories = allSuperCategories,
                    )
                    assertTrue(
                        "Arabic section title for super=${superCat.id} cat=${group.categoryId} ('${group.categoryTitle}') must contain Arabic script, got '$arGroup'",
                        arGroup.any { it in '\u0600'..'\u06FF' },
                    )
                    for (dhikr in group.adhkar) {
                        checkedDhikrs++
                        val englishShort = backend.shortenCategoryTitle(dhikr.categoryName)
                        val arHeader = localizedAdhkarCategoryShortTitle(
                            rawTitle = dhikr.categoryName,
                            shortTitle = englishShort,
                            strings = arStrings,
                            categoryId = dhikr.categoryId,
                            superCategory = superCat,
                            allCategories = allSuperCategories,
                        )
                        assertTrue(
                            "Arabic reader header for dhikr=${dhikr.id} ('${dhikr.categoryName}') must contain Arabic script, got '$arHeader'",
                            arHeader.any { it in '\u0600'..'\u06FF' },
                        )
                    }
                }
            }
            assertTrue("Expected >= 134 subcategory groups verified in Arabic", checkedGroups >= 134)
            assertTrue("Expected >= 412 adhkar reader headers verified in Arabic", checkedDhikrs >= 412)
        }
    }

    // @ai-start
    @Test
    fun firstTasbeehTapOfANewDayStartsFromZero() {
        val clock = longArrayOf(localMs(0, 22))
        withClockedStore("adhkar_midnight_tap", clock) { store, backend, _ ->
            val ids = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }.map { it.id }
            for (step in 1..33) {
                assertEquals(step, store.incrementTasbeeh(ids[0], "morning-adhkar", 33))
            }
            store.incrementTasbeeh(ids[1], "morning-adhkar", 3)

            clock[0] = localMs(1, 7)
            assertEquals(1, store.incrementTasbeeh(ids[0], "morning-adhkar", 33))
            assertEquals(1, store.countFor(ids[0], "morning-adhkar"))
            assertEquals(0, store.countFor(ids[1], "morning-adhkar"))
            val key = store.countKeyFor(ids[0], "morning-adhkar")
            val today = backend.getAdhkarDailySummary(AdhkarLocalTime.now(clock[0]))
            assertEquals(1u, today.entries.first { it.dhikrKey == key }.count)
            assertEquals(2, store.incrementTasbeeh(ids[0], "morning-adhkar", 33))
        }
    }

    @Test
    fun resumeOnANewDayLoadsThatDaysTasbeehCounts() {
        val clock = longArrayOf(localMs(0, 22))
        withClockedStore("adhkar_midnight_resume", clock) { store, backend, _ ->
            val ids = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }.map { it.id }
            store.incrementTasbeeh(ids[0], "morning-adhkar", 3)
            store.refreshCountsForToday()
            assertEquals("Same day keeps the counts", 1, store.countFor(ids[0], "morning-adhkar"))

            clock[0] = localMs(1, 7)
            // Counted by the widget while the screen was in the background.
            backend.incrementAdhkarProgress(
                store.countKeyFor(ids[1], "morning-adhkar"),
                AdhkarLocalTime.now(clock[0]),
                3u,
            )
            store.refreshCountsForToday()
            assertEquals(0, store.countFor(ids[0], "morning-adhkar"))
            assertEquals(1, store.countFor(ids[1], "morning-adhkar"))

            clock[0] = localMs(2, 7)
            store.resetTasbeeh(ids[0], "morning-adhkar")
            assertEquals("A reset also starts the new day", 0, store.countFor(ids[1], "morning-adhkar"))
        }
    }
    // @ai-end
}
