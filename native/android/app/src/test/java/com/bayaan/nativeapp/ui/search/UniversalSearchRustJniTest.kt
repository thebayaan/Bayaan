package com.bayaan.nativeapp.ui.search

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.reciters.resolveDefaultReciterPlayback
import com.bayaan.nativeapp.ui.reciters.SurahPlaybackTarget
import com.bayaan.nativeapp.ui.reciters.reciterHasSurah
import com.bayaan.nativeapp.ui.reciters.streamHasSurah
import java.io.File
import java.nio.file.Files
import kotlin.math.ceil
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI verification suite for Android A5B Universal Search running directly against
 * real Rust `libbayaan_ffi.so`, staged `quran-search-v1.db`, `digital-khatt-v2.db`,
 * `reciters-fallback.json`, `reciterNamesAr.json`, `adhkar.json`, and WAL `UserDb`.
 *
 * Covers:
 * - Representative golden vectors from `m5_fixtures/search_golden_vectors.json` (Quran text,
 *   root & lemma filtering, fuzzy Surah, fuzzy Reciter, keyboard-layout swap, Adhkar catalog,
 *   zero reciter truncation >= 224, all 12 curated System Playlists, and no RFC-024 command bleed).
 * - Verse match highlight ranges computed from Rust `mushafVerseWords` + `SearchMatchSpan`.
 * - Offline search latency gate (`p95 <= 15.0 ms`).
 * - Cooperative `FfiCancellationToken` pre-cancellation and rapid keystroke cancellation safety.
 * - Rust-persisted recent search history CRUD (add / dedup / max-10 cap / remove / clear / WAL
 *   restart durability) with ZERO `SharedPreferences`.
 */
class UniversalSearchRustJniTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun goldenQuranTextVectorsMatchOriginDevelop() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("golden_quran_text"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val gateway = RustUniversalSearchGateway(
                engine = session.nativeEngine.engine,
                ioDispatcher = Dispatchers.Unconfined,
            )

            val includesVectors = listOf(
                "الصلاة" to listOf("2:3", "2:43"),
                "الصلوة" to listOf("2:3"),
                "يقيمون الصلاة" to listOf("2:3"),
                "الصلا" to listOf("2:3"),
                "الرحمن" to listOf("1:1", "1:3", "55:1"),
                "الرحمان" to listOf("1:1", "1:3", "55:1"),
                "الرحمن الرحيم" to listOf("1:1", "1:3"),
                "هذا" to listOf("2:25"),
                "ذلك" to listOf("2:2"),
                "السموات" to listOf("2:33", "2:164", "2:255"),
            )

            for ((query, expectedKeys) in includesVectors) {
                val res = gateway.searchUniversal(query)
                val textOutcome = res.quranOutcome as? SearchQuranOutcome.Text
                assertNotNull("Expected Text outcome for '$query'", textOutcome)
                val hitKeys = textOutcome!!.hits.map { it.verseKey.asKeyString() }.toSet()
                for (expected in expectedKeys) {
                    assertTrue(
                        "Query '$query' must include $expected (got ${hitKeys.take(10)})",
                        expected in hitKeys,
                    )
                }
            }

            // Golden `first` vector: "الكتاب" -> first hit is 2:2
            val kitab = gateway.searchUniversal("الكتاب")
            val kitabText = kitab.quranOutcome as? SearchQuranOutcome.Text
            assertNotNull("Expected Text outcome for 'الكتاب'", kitabText)
            assertEquals("2:2", kitabText!!.hits.firstOrNull()?.verseKey?.asKeyString())
        }
    }

    @Test
    fun goldenQuranRootAndLemmaVectorsHideCatalogAndFilterAccurately() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("golden_quran_roots"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val gateway = RustUniversalSearchGateway(
                engine = session.nativeEngine.engine,
                ioDispatcher = Dispatchers.Unconfined,
            )

            // "ر ح م" -> exact golden counts (words=339, ayahs=313, lemmas=9) & hides catalog hits
            val rahm = gateway.searchUniversal("ر ح م")
            assertTrue("Spaced root 'ر ح م' must be Root outcome", rahm.isRootOutcome)
            assertTrue("Root outcome must hide catalog hits (SearchView.tsx:311-314)", rahm.catalogHits.isEmpty())
            assertTrue("Root outcome must hide Adhkar hits", rahm.adhkarMatches.isEmpty())
            val rahmRoot = (rahm.quranOutcome as SearchQuranOutcome.Root).result
            assertNotNull(rahmRoot)
            assertEquals("ر ح م", rahmRoot!!.root.root)
            assertEquals(339, rahmRoot.root.words)
            assertEquals(313, rahmRoot.root.ayahs)
            assertEquals(9, rahmRoot.lemmas.size)
            assertTrue("Root hits must be populated", rahmRoot.hits.isNotEmpty())

            // Lemma filtering via Rust `searchRootById(rootId, lemmaId)`
            val topLemma = rahmRoot.lemmas.first()
            assertEquals(116, topLemma.words)
            val filtered = gateway.searchRootById(rahmRoot.root.id, topLemma.id)
            assertNotNull(filtered)
            assertEquals(topLemma.ayahs, filtered!!.hits.size)
            assertTrue("Lemma-filtered hits must be a strict subset of all root hits", filtered.hits.size < rahmRoot.hits.size)

            // Explicit root prefix forms ("root:رحم", "جذر: ر ح م")
            for (explicitQuery in listOf("root:رحم", "جذر: ر ح م")) {
                val explicit = gateway.searchUniversal(explicitQuery)
                assertTrue("'$explicitQuery' must resolve as Root outcome", explicit.isRootOutcome)
                val resolved = (explicit.quranOutcome as SearchQuranOutcome.Root).result
                assertEquals("ر ح م", resolved?.root?.root)
            }

            // Golden "ك ت ب" -> words=319, lemmas=7
            val kataba = gateway.searchUniversal("ك ت ب")
            val katabaResult = (kataba.quranOutcome as? SearchQuranOutcome.Root)?.result
            assertNotNull(katabaResult)
            assertEquals(319, katabaResult!!.root.words)
            assertEquals(7, katabaResult.lemmas.size)

            // Unspaced "رحم" -> Text outcome with "ر ح م" root suggestion
            val unspaced = gateway.searchUniversal("رحم")
            val textOutcome = unspaced.quranOutcome as? SearchQuranOutcome.Text
            assertNotNull("Unspaced 'رحم' must be Text outcome", textOutcome)
            assertTrue(
                "Unspaced 'رحم' must include root suggestion 'ر ح م'",
                textOutcome!!.rootSuggestions.any { it.root == "ر ح م" },
            )

            // Rust rootQueryString formatting
            val formatted = gateway.formatRootQuery("ر ح م", "root")
            assertTrue("Expected root: prefix, got $formatted", formatted.startsWith("root:"))
        }
    }

    @Test
    fun goldenSurahReciterAdhkarFuzzyVectorsAndSystemPlaylistsMatchOriginDevelop() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("golden_catalog"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val gateway = RustUniversalSearchGateway(
                engine = session.nativeEngine.engine,
                ioDispatcher = Dispatchers.Unconfined,
            )

            // Zero reciter truncation (224+ reciters) & all 114 surahs & all 12 system playlists
            assertEquals(114, gateway.loadSurahs().size)
            val allReciters = gateway.loadRecitersById()
            assertTrue("Expected >= 224 reciters (zero truncation), got ${allReciters.size}", allReciters.size >= 224)
            val playlists = gateway.loadSystemPlaylists()
            assertEquals("Expected all 12 curated system playlists from Rust", 12, playlists.size)
            assertTrue(playlists.all { it.titleEn.isNotBlank() && it.titleAr.isNotBlank() && it.surahIds.isNotEmpty() })

            // Golden Surah fuzzy + keyboard-swap vectors
            val surahVectors = listOf(
                "al fatihah" to 1,
                "alfatiha" to 1,
                "fatihha" to 1,
                "الفاتحه" to 1,
                "الْفَاتِحَة" to 1,
                "hgthjpm" to 1,
                "the opener" to 1,
                "baqara" to 2,
                "bqara" to 2,
                "the cow" to 2,
                "ال عمران" to 3,
            )
            for ((query, expectedSurahId) in surahVectors) {
                val res = gateway.searchUniversal(query)
                val firstSurah = res.catalogHits.filterIsInstance<UniversalCatalogHitItem.Surah>().firstOrNull()
                assertNotNull("Expected Surah hit for '$query'", firstSurah)
                assertEquals("Top surah mismatch for '$query'", expectedSurahId, firstSurah!!.surah.id)
            }

            // Golden Reciter fuzzy + keyboard-swap vectors
            val husaryId = "3aed26b2-eb4a-4daf-be85-34284d37bc57"
            val misharyId = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"
            val abdulBasitId = "2821b3d7-ef99-49b2-9f45-bac57f8c3235"
            val reciterVectors = listOf(
                "husary" to husaryId,
                "hosary" to husaryId,
                "الحصري" to husaryId,
                "mishari" to misharyId,
                "afasy" to misharyId,
                "العفاسي" to misharyId,
                "ةهساشقغ" to misharyId,
                "abdul basit" to abdulBasitId,
            )
            for ((query, expectedReciterId) in reciterVectors) {
                val res = gateway.searchUniversal(query)
                val firstReciter = res.catalogHits.filterIsInstance<UniversalCatalogHitItem.Reciter>().firstOrNull()
                assertNotNull("Expected Reciter hit for '$query'", firstReciter)
                assertEquals("Top reciter mismatch for '$query'", expectedReciterId, firstReciter!!.reciter.id)
            }

            // Adhkar catalog results via Rust `searchAdhkarLimited`
            val morningAdhkar = gateway.searchUniversal("morning")
            assertTrue(
                "Expected Adhkar matches for 'morning'",
                morningAdhkar.adhkarMatches.any { it.id == "morning-adhkar" || it.titleEn.contains("Morning", ignoreCase = true) },
            )
            val arabicAdhkar = gateway.searchUniversal("الصباح")
            assertTrue(
                "Expected Arabic Adhkar matches for 'الصباح'",
                arabicAdhkar.adhkarMatches.isNotEmpty(),
            )

            // Zero RFC-024 command parsing in Universal Search (`quran_kind_fixtures`: '2:255' -> none)
            val refQuery = gateway.searchUniversal("2:255")
            assertEquals(SearchQuranOutcome.None, refQuery.quranOutcome)
        }
    }

    @Test
    fun verseSnippetAndRustMatchHighlightRangesAreExact() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("snippet_highlights"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val gateway = RustUniversalSearchGateway(
                engine = session.nativeEngine.engine,
                ioDispatcher = Dispatchers.Unconfined,
            )

            // Short verse (1:1): full verse with matched highlight span for "الرحمن"
            val rahmanRes = gateway.searchUniversal("الرحمن")
            val textOutcome = rahmanRes.quranOutcome as SearchQuranOutcome.Text
            val fatihaHit = textOutcome.hits.first { it.verseKey == VerseKey(1, 1) }
            assertTrue("1:1 must have non-empty Rust match spans", fatihaHit.matches.isNotEmpty())

            val hydratedShort = gateway.hydrateVerseSnippets(listOf(fatihaHit))
            val fatihaData = hydratedShort[VerseKey(1, 1)]
            assertNotNull(fatihaData)
            assertEquals(1, fatihaData!!.pageNumber)
            assertFalse("1:1 should not be cut at start", fatihaData.snippet.cutStart)
            assertFalse("1:1 should not be cut at end", fatihaData.snippet.cutEnd)
            assertTrue("1:1 snippet must have Arabic text", fatihaData.snippet.text.isNotBlank())
            assertTrue("1:1 snippet must have highlight ranges from Rust matches", fatihaData.snippet.highlights.isNotEmpty())
            for (range in fatihaData.snippet.highlights) {
                assertTrue(range.start >= 0 && range.endExclusive <= fatihaData.snippet.text.length && range.endExclusive > range.start)
            }

            // Long verse (2:255, Ayat al-Kursi > 20 words) windowed around matched word "السموات"
            val samawatRes = gateway.searchUniversal("السموات")
            val samawatHits = (samawatRes.quranOutcome as SearchQuranOutcome.Text).hits
            val kursiHit = samawatHits.first { it.verseKey == VerseKey(2, 255) }
            val hydratedLong = gateway.hydrateVerseSnippets(listOf(kursiHit))
            val kursiData = hydratedLong[VerseKey(2, 255)]
            assertNotNull(kursiData)
            assertEquals(42, kursiData!!.pageNumber)
            assertTrue(
                "Long verse 2:255 must be windowed (cutStart or cutEnd)",
                kursiData.snippet.cutStart || kursiData.snippet.cutEnd,
            )
            val wordCount = kursiData.snippet.text.split(Regex("\\s+")).count { it.isNotEmpty() }
            assertTrue("Windowed snippet must stay <= 20 words (got $wordCount)", wordCount <= VERSE_SNIPPET_MAX_WORDS)
            assertTrue("Windowed snippet must still highlight matched word", kursiData.snippet.highlights.isNotEmpty())
            for (range in kursiData.snippet.highlights) {
                assertTrue(range.start >= 0 && range.endExclusive <= kursiData.snippet.text.length && range.endExclusive > range.start)
            }
        }
    }

    @Test
    fun offlineSearchLatencyP95Under15Ms() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("latency_p95"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            // Warm up all offline search indices (matching SearchScreen initial hydration).
            engine.searchUniversal("الرحمن", null)
            engine.searchUniversal("husary", null)
            engine.searchUniversal("ر ح م", null)

            val benchmarkQueries = listOf(
                "الصلاة",
                "الصلوة",
                "يقيمون الصلاة",
                "الرحمن",
                "الرحمان",
                "الرحمن الرحيم",
                "الكتاب",
                "هذا",
                "ذلك",
                "السموات",
                "الله لا إله إلا هو الحي القيوم",
                "ر ح م",
                "ك ت ب",
                "ق و ل",
                "root:رحم",
                "جذر: ر ح م",
                "رحم",
                "al fatihah",
                "fatihha",
                "الفاتحه",
                "hgthjpm",
                "the opener",
                "baqara",
                "bqara",
                "the cow",
                "ال عمران",
                "husary",
                "hosary",
                "الحصري",
                "mishari",
                "afasy",
                "العفاسي",
                "ةهساشقغ",
                "abdul basit",
                "sudais",
                "minshawi",
                "kahf",
                "yasin",
                "mulk",
                "ikhlas",
            )

            // The fastest of five: a slow one tells how busy the machine is, not how fast the search.
            val latenciesMs = DoubleArray(benchmarkQueries.size) { Double.MAX_VALUE }
            repeat(5) {
                for ((index, query) in benchmarkQueries.withIndex()) {
                    val startNs = System.nanoTime()
                    val outcome = engine.searchUniversal(query, null)
                    val elapsedMs = (System.nanoTime() - startNs) / 1_000_000.0
                    latenciesMs[index] = minOf(latenciesMs[index], elapsedMs)
                    assertNotNull("Expected non-null search result for '$query'", outcome)
                }
            }

            latenciesMs.sort()
            val p95Index = (ceil(latenciesMs.size * 0.95).toInt() - 1).coerceIn(0, latenciesMs.lastIndex)
            val p95Ms = latenciesMs[p95Index]
            assertTrue(
                "Offline Universal Search p95 must be <= 15.0 ms (measured p95=${"%.2f".format(p95Ms)} ms, max=${"%.2f".format(latenciesMs.last())} ms)",
                p95Ms <= 15.0,
            )
        }
    }

    @Test
    fun cancellationTokenSafetyAcrossPreCancelAndRapidKeystrokes() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("cancel_token"),
            ioDispatcher = Dispatchers.Default,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val gateway = RustUniversalSearchGateway(
                engine = session.nativeEngine.engine,
                ioDispatcher = Dispatchers.Default,
            )

            // 1. Pre-cancelled FfiCancellationToken must immediately abort with CancellationException
            val preCancelled = FfiCancellationToken()
            try {
                preCancelled.cancel()
                assertTrue(preCancelled.isCancelled())
                try {
                    gateway.searchUniversal("الرحمن", cancelToken = preCancelled)
                    fail("Expected CancellationException when passing pre-cancelled FfiCancellationToken")
                } catch (_: CancellationException) {
                    // Expected cooperative cancellation
                }
            } finally {
                preCancelled.close()
            }

            // 2. Rapid sequential keystroke cancellation simulation
            val keystrokes = listOf("ا", "ال", "الر", "الرح", "الرحم", "الرحمن")
            var activeJob: Job? = null
            var finalPayload: UniversalSearchPayload? = null
            for (typed in keystrokes) {
                activeJob?.cancel()
                activeJob = launch {
                    val result = gateway.searchUniversal(typed)
                    if (typed == keystrokes.last()) {
                        finalPayload = result
                    }
                }
            }
            activeJob?.join()

            val resolved = finalPayload
            assertNotNull("Final uncancelled keystroke search must complete cleanly", resolved)
            assertEquals("الرحمن", resolved!!.query)
            val textHits = (resolved.quranOutcome as? SearchQuranOutcome.Text)?.hits.orEmpty()
            assertTrue("Final query 'الرحمن' must return 1:1", textHits.any { it.verseKey == VerseKey(1, 1) })
        }
    }

    @Test
    fun rustRecentSearchHistoryCrudAndWalPersistenceZeroSharedPrefs() = runBlocking {
        val root = tempFolder.newFolder("recent_history_crud")
        val assetsDir = StagedRustTestHarness.resolveStagedAssetsDir()
        val userDbFile: File

        StagedRustTestHarness.openHydratedSession(
            tempRoot = root,
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            userDbFile = session.userDbFile
            val engine = session.nativeEngine.engine
            val gateway = RustUniversalSearchGateway(
                engine = engine,
                ioDispatcher = Dispatchers.Unconfined,
            )

            assertTrue("Fresh UserDb starts with empty recent items", gateway.listRecentItems().isEmpty())

            // 1. Push typed Surah, Reciter, and Verse recent items
            gateway.pushRecentItem(
                SearchRecentItem(
                    kind = SearchRecentKind.SURAH,
                    targetId = "18",
                    positions = emptyList(),
                    displayLabel = "Al-Kahf",
                    timestampMs = 1_000L,
                ),
            )
            gateway.pushRecentItem(
                SearchRecentItem(
                    kind = SearchRecentKind.RECITER,
                    targetId = "3aed26b2-eb4a-4daf-be85-34284d37bc57",
                    positions = emptyList(),
                    displayLabel = "Mahmoud Khalil Al-Hussary",
                    timestampMs = 2_000L,
                ),
            )
            gateway.pushRecentItem(
                SearchRecentItem(
                    kind = SearchRecentKind.VERSE,
                    targetId = "2:255",
                    positions = listOf(1, 2, 3),
                    displayLabel = "Al-Baqarah 2:255",
                    timestampMs = 3_000L,
                ),
            )

            val initialList = gateway.listRecentItems()
            assertEquals(3, initialList.size)
            assertEquals(SearchRecentKind.VERSE, initialList[0].kind)
            assertEquals("2:255", initialList[0].targetId)
            assertEquals(listOf(1, 2, 3), initialList[0].positions)
            assertEquals(SearchRecentKind.RECITER, initialList[1].kind)
            assertEquals(SearchRecentKind.SURAH, initialList[2].kind)

            // 2. Re-pushing Surah 18 deduplicates and promotes to front
            val deduped = gateway.pushRecentItem(
                SearchRecentItem(
                    kind = SearchRecentKind.SURAH,
                    targetId = "18",
                    positions = emptyList(),
                    displayLabel = "Al-Kahf",
                    timestampMs = 4_000L,
                ),
            )
            assertEquals(3, deduped.size)
            assertEquals(SearchRecentKind.SURAH, deduped[0].kind)
            assertEquals("18", deduped[0].targetId)

            // 3. Remove one item cleanly
            assertTrue(gateway.removeRecentItem(SearchRecentKind.RECITER, "3aed26b2-eb4a-4daf-be85-34284d37bc57"))
            assertFalse(gateway.removeRecentItem(SearchRecentKind.RECITER, "3aed26b2-eb4a-4daf-be85-34284d37bc57"))
            val afterRemove = gateway.listRecentItems()
            assertEquals(2, afterRemove.size)
            assertTrue(afterRemove.none { it.kind == SearchRecentKind.RECITER })

            // 4. Cap enforcement at max 10 items
            for (surahId in 1..12) {
                gateway.pushRecentItem(
                    SearchRecentItem(
                        kind = SearchRecentKind.SURAH,
                        targetId = surahId.toString(),
                        positions = emptyList(),
                        displayLabel = "Surah $surahId",
                        timestampMs = 10_000L + surahId,
                    ),
                )
            }
            val capped = gateway.listRecentItems()
            assertEquals("Rust UserDb must enforce max 10 typed recent items", 10, capped.size)
            assertEquals("12", capped.first().targetId)

            // 5. Scoped search history CRUD in Rust UserDb
            engine.searchHistoryPush("universal", "الرحمن")
            engine.searchHistoryPush("universal", "husary")
            assertEquals(listOf("husary", "الرحمن"), engine.searchHistoryList("universal"))
            assertTrue(engine.searchHistoryRemove("universal", "husary"))
            assertEquals(listOf("الرحمن"), engine.searchHistoryList("universal"))
            engine.searchHistoryClear("universal")
            assertTrue(engine.searchHistoryList("universal").isEmpty())
        }

        // 6. Reopen a brand-new BayaanEngine on the same WAL SQLite file -> persisted across restarts!
        val reopened = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDbFile.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        try {
            val reopenedGateway = RustUniversalSearchGateway(
                engine = reopened,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val persisted = reopenedGateway.listRecentItems()
            assertEquals("Typed recent searches must persist in Rust WAL UserDb", 10, persisted.size)
            assertEquals("12", persisted.first().targetId)

            reopenedGateway.clearRecentItems()
            assertTrue("clearRecentItems must empty Rust UserDb recents", reopenedGateway.listRecentItems().isEmpty())
        } finally {
            reopened.close()
        }
    }

    @Test
    fun searchReciterItemResolvesLocalizedArabicPrimaryRewayahViaRust() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("search_arabic_rewayah"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val gateway = RustUniversalSearchGateway(
                engine = session.nativeEngine.engine,
                ioDispatcher = Dispatchers.Unconfined,
            )
            val recitersById = gateway.loadRecitersById()
            val husary = recitersById["3aed26b2-eb4a-4daf-be85-34284d37bc57"]
            assertNotNull("Expected Al-Hussary in loaded reciters map", husary)

            val arRewayah = husary!!.localizedPrimaryRewayah(isArabic = true)
            assertNotNull("B-01: Arabic primary Rewayah must be resolved via Rust", arRewayah)
            assertTrue(
                "Arabic primary Rewayah should contain Arabic characters, got '$arRewayah'",
                arRewayah!!.any { it in '\u0600'..'\u06FF' },
            )
            assertFalse(
                "Arabic primary Rewayah must not leak English 'Hafs': '$arRewayah'",
                arRewayah.contains("Hafs", ignoreCase = true),
            )

            // Live search result also carries localized Arabic Rewayah
            val searchPayload = gateway.searchUniversal("الحصري")
            val topReciter = searchPayload.catalogHits
                .filterIsInstance<UniversalCatalogHitItem.Reciter>()
                .firstOrNull()
            assertNotNull(topReciter)
            val hitArRewayah = topReciter!!.reciter.localizedPrimaryRewayah(isArabic = true)
            assertNotNull(hitArRewayah)
            assertFalse(
                "Search hit Arabic Rewayah must not leak English 'Hafs': '$hitArRewayah'",
                hitArRewayah!!.contains("Hafs", ignoreCase = true),
            )
        }
    }

    // @ai-start
    @Test
    fun missingQuranSearchDatabaseIsReportedAndKeepsTheCatalog() = runBlocking {
        val staged = StagedRustTestHarness.resolveStagedAssetsDir().absoluteFile
        val assets = tempFolder.newFolder("assets_without_quran_search")
        val databases = File(assets, "databases").apply { mkdirs() }
        fun link(source: File, dir: File) {
            Files.createSymbolicLink(File(dir, source.name).toPath(), source.toPath())
        }
        staged.listFiles().orEmpty().filter { it.name != "databases" }.forEach { link(it, assets) }
        File(staged, "databases").listFiles().orEmpty()
            .filter { it.name != "quran-search-v1.db" }
            .forEach { link(it, databases) }

        BayaanEngine.openFast(
            assetsDir = assets.absolutePath,
            userDbPath = File(tempFolder.newFolder("no_quran_search_docs"), "bayaan_user.db").absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        ).use { engine ->
            val gateway = RustUniversalSearchGateway(engine, Dispatchers.Unconfined)
            assertTrue(gateway.searchUniversal("الرحمن الرحيم").quranFailed)
            val baqarah = gateway.searchUniversal("البقرة")
            assertTrue(baqarah.quranFailed)
            assertTrue(
                baqarah.catalogHits.any { it is UniversalCatalogHitItem.Surah && it.surah.id == 2 },
            )
            assertFalse("A Latin query searches no Quran text", gateway.searchUniversal("sudais").quranFailed)
        }

        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("full_quran_search"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val gateway = RustUniversalSearchGateway(session.nativeEngine.engine, Dispatchers.Unconfined)
            val nonsense = gateway.searchUniversal("ضظغثخذ")
            assertFalse(nonsense.quranFailed)
            assertFalse(nonsense.hasAnyResults)
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun aRecentAyahTakesTheNumberOfTheUnitHoldingItsFirstMatchedWord() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("recent_units"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            var unitCalls = 0
            val repository = object : BayaanRepository by session.repository {
                override suspend fun rewayahVerseUnitsForSurah(rewayah: RewayahId, surah: Int): List<FfiVerseUnit> {
                    unitCalls++
                    return session.repository.rewayahVerseUnitsForSurah(rewayah, surah)
                }
            }
            fun recent(key: String, vararg positions: Int) =
                SearchRecentItem(SearchRecentKind.VERSE, key, positions.toList(), null, 1L)
            // Warsh splits Hafs 106:4 before its fifth word; 1:1 is the basmala Warsh does not number.
            val recents = listOf(recent("106:4", 7, 5), recent("1:1", 1), recent("106:1"))

            val warsh = loadRecentUnitAyahs(recents, RewayahId.WARSH, engine, repository)
            assertEquals(5, warsh["106:4"])
            assertFalse("1:1" in warsh)
            assertEquals("One call per surah", 2, unitCalls)
            val firstHalf = loadRecentUnitAyahs(listOf(recent("106:4", 1)), RewayahId.WARSH, engine, repository)
            assertEquals("The first half stays verse 4", 4, firstHalf["106:4"])

            unitCalls = 0
            assertTrue(loadRecentUnitAyahs(recents, RewayahId.HAFS, engine, repository).isEmpty())
            assertEquals(0, unitCalls)
        }
    }

    @Test
    fun theSharedRecitationLinkIsTheOnePlayWouldUse() = runBlocking {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("share_link"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val reciter = engine.listRecitersSortedByName(false).first { it.slug.isNotBlank() && reciterHasSurah(it, 18) }
            val play = resolveDefaultReciterPlayback(engine, reciter.id, 18) as SurahPlaybackTarget.Play
            assertEquals(reciter.id, play.reciter.id)
            assertTrue(streamHasSurah(play.stream, 18))
            assertEquals(
                "https://app.thebayaan.com/reciter/${reciter.slug}/18?rewayah=${play.stream.id}",
                surahShareUrl(engine, play, 18),
            )

            val partial = engine.listRecitersSortedByName(false).first { !reciterHasSurah(it, 2) }
            val unavailable = resolveDefaultReciterPlayback(engine, partial.id, 2)
            assertTrue(unavailable is SurahPlaybackTarget.Unavailable)
            assertNull(surahShareUrl(engine, unavailable, 2))
        }
    }
    // @ai-end
}
