package com.bayaan.nativeapp.ui.browse

import com.bayaan.core.ffi.FfiBentoColumn
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.core.ffi.FfiReciterCollectionKind
import com.bayaan.core.ffi.FfiSurahListRow
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.reciters.localizedBrowseRewayatSubtitle
import com.bayaan.nativeapp.ui.reciters.localizedRewayahShortName
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI verification of Browse All, Browse All Surahs, and all 12 Curated System Playlists
 * against the real staged Rust `BayaanEngine`.
 */
class BrowseAndSystemPlaylistsRustJniTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun all12CuratedSystemPlaylistsLocalizedAndResolveCapableReciters() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("browse_12_system_playlists"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            val playlists = engine.listSystemPlaylistsLocalized()
            assertEquals("Must expose all 12 curated System Playlists from Rust", 12, playlists.size)

            val leftCol = playlists.filter { it.column == FfiBentoColumn.LEFT }
            val rightCol = playlists.filter { it.column == FfiBentoColumn.RIGHT }
            assertTrue("Left bento column must be non-empty", leftCol.isNotEmpty())
            assertTrue("Right bento column must be non-empty", rightCol.isNotEmpty())
            assertEquals(12, leftCol.size + rightCol.size)

            playlists.forEach { pl ->
                assertTrue("Playlist ${pl.id} titleEn must be non-blank", pl.titleEn.isNotBlank())
                assertTrue("Playlist ${pl.id} titleAr must be non-blank", pl.titleAr.isNotBlank())
                assertTrue("Playlist ${pl.id} descriptionEn must be non-blank", pl.descriptionEn.isNotBlank())
                assertTrue("Playlist ${pl.id} descriptionAr must be non-blank", pl.descriptionAr.isNotBlank())
                assertTrue("Playlist ${pl.id} backgroundColor must be hex", pl.backgroundColor.startsWith("#"))
                assertTrue("Playlist ${pl.id} must have >= 1 surah", pl.surahIds.isNotEmpty())
                assertTrue(
                    "Playlist ${pl.id} surahIds must be in 1..114",
                    pl.surahIds.all { it.toInt() in 1..114 },
                )
                assertTrue("Playlist ${pl.id} heightMultiplier must be >= 1", pl.heightMultiplier.toInt() >= 1)

                val fetched = engine.getSystemPlaylist(pl.id)
                assertNotNull("getSystemPlaylist(${pl.id}) must return metadata", fetched)
                assertEquals(pl.id, fetched!!.id)

                val resolved = engine.resolveReciterForSystemPlaylist(pl.id)
                assertNotNull(
                    "resolveReciterForSystemPlaylist(${pl.id}) must resolve a capable reciter",
                    resolved,
                )
                val availableSurahs = resolved!!.rewayah.surahList.map { it.toInt() }.toSet()
                assertTrue(
                    "Resolved reciter ${resolved.reciter.id} must cover all surahs in ${pl.id}",
                    pl.surahIds.all { it.toInt() in availableSurahs },
                )
            }
        }
    }

    @Test
    fun reciterCollectionsAndRankedSurahSearchParity() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("browse_collections_search"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            // Offline reciters-fallback.json contains the 224 base reciters; merge a Bayaan
            // Originals API entry (matching Rust m6_home_adhkar_tests) so all 7 collections populate.
            engine.loadRecitersJson(
                """[{
                    "id": "rec-bayaan-original-albaraa",
                    "name": "Albaraa Basfar",
                    "slug": "albaraa-basfar",
                    "rewayat": [{
                        "id": "rw-albaraa-hafs",
                        "name": "Hafs A'n Assem",
                        "style": "Murattal",
                        "server": "https://cdn.thebayaan.com/reciters/albaraa-basfar",
                        "surah_total": 114,
                        "surah_list": [1, 18, 67]
                    }]
                }]""",
            )

            // Verify Rust curated reciter collections across all 7 kinds
            FfiReciterCollectionKind.entries.forEach { kind ->
                val list = engine.getReciterCollections(kind, null)
                assertTrue("Collection $kind must return >= 1 reciter", list.isNotEmpty())
            }

            // Ranked surah search preserves relevance order
            val kahfHits = engine.searchSurahs("kahf", null, null)
            assertTrue("Query 'kahf' must match Surah 18", kahfHits.isNotEmpty())
            assertEquals(18, kahfHits.first().surahId.toInt())

            val builtRanked = engine.buildSurahListItemsPreservingOrder(
                surahIds = kahfHits.map { it.surahId },
                isListView = true,
                numColumns = 1u,
                juzHeaders = false,
            )
            val orderedIds = builtRanked.items
                .filterIsInstance<FfiSurahListRow.SurahRow>()
                .flatMap { row -> row.surahIds.map { it.toInt() } }
            assertEquals(kahfHits.map { it.surahId.toInt() }, orderedIds)
        }
    }

    @Test
    fun systemPlaylistReciterSearchLovedIsolationAndArabicRewayahLabels() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("browse_r2_parity"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            // M-01: Reciter picker search via Rust browseReciters handles fuzzy English + Arabic queries with token.close()
            for (query in listOf("hosary", "الحصري", "العفاسي")) {
                val token = FfiCancellationToken()
                val matches = try {
                    engine.browseReciters(
                        filter = FfiBrowseRecitersFilter(
                            surahId = null,
                            query = query,
                            teacher = null,
                            student = null,
                            styles = emptyList(),
                            rewayatChipKeys = emptyList(),
                            sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
                        ),
                        arabic = query.any { it in '\u0600'..'\u06FF' },
                        cancel = token,
                    )
                } finally {
                    token.close()
                }
                assertTrue("Rust browseReciters must match '$query' (M-01)", matches.isNotEmpty())
            }

            // M-04: Loved recitation scoping isolates by rewayatId and excludes user uploads
            val reciter = engine.listRecitersSortedByName(false).first { it.rewayat.size >= 2 }
            val streamA = reciter.rewayat[0]
            val streamB = reciter.rewayat[1]
            assertTrue(engine.toggleLovedRecitation(18u, reciter.id, streamA.id, null, 1_000L))
            assertTrue(engine.toggleLovedRecitation(19u, reciter.id, streamB.id, null, 2_000L))
            assertTrue(engine.toggleLovedRecitation(20u, reciter.id, streamA.id, "user-upload-1", 3_000L))

            val scopedToA = engine.listFavoriteSurahs()
                .filter {
                    it.reciterId == reciter.id &&
                        it.userRecitationId.isNullOrBlank() &&
                        it.rewayatId == streamA.id
                }
                .map { it.surahNumber.toInt() }
                .toSet()
            assertEquals(setOf(18), scopedToA)

            // B-01: Arabic Rewayah localization produces zero English 'Hafs'/'Warsh' leaks
            val arStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialLanguage = LanguageCode.AR,
            ).strings.value
            val hafsStream = engine.listRecitersSortedByName(false)
                .flatMap { it.rewayat }
                .first { it.rawName.contains("Hafs", ignoreCase = true) }
            val arHafs = localizedRewayahShortName(hafsStream, engine, arStrings)
            assertEquals("حفص", arHafs)

            val subtitleAr = localizedBrowseRewayatSubtitle(reciter, engine, arStrings)
            assertFalse(
                "Arabic browse subtitle must not leak English 'Hafs': $subtitleAr",
                subtitleAr.contains("Hafs", ignoreCase = true),
            )
        }
    }
}
