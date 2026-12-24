package com.bayaan.nativeapp.ui.reciters

import com.bayaan.nativeapp.core.BUILT_IN_DEFAULT_RECITER_ID
import com.bayaan.core.ffi.FfiBrowseRecitersFilter
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiReciterBrowseSortMode
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.RecitationStyle
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.search.withCancellableFfi
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI verification of Reciters parity against the real staged Rust `BayaanEngine`:
 * - >= 224 reciters hydrated from Rust (`browseReciters` / `listRecitersSortedByName`)
 * - `RECITER_MERGES` (`37761060-bd83-4b46-8fec-e71627eb0531` -> `b5312425-cc6b-4e53-b862-5b389c5dea94`)
 * - Canonical 10 Qira'at teachers & students + `availableRewayatChips()`
 * - Multi-dimensional `browseReciters` filtering (teacher/student/style/rewayah/query/surahId)
 * - `sortReciterRewayatForProfile` & `downloadPlanSurah` canonical URL/path (ZERO `/car-artwork/`)
 * - Rust `UserDb` favorite reciter, loved recitation, and deduplicated playlist mutations
 */
class RecitersRustJniTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Test
    fun all224PlusRecitersAndReciterMergesAppliedInRust() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("reciters_224_merges"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            val allEn = engine.browseReciters(
                filter = FfiBrowseRecitersFilter(
                    surahId = null,
                    query = null,
                    teacher = null,
                    student = null,
                    styles = emptyList(),
                    rewayatChipKeys = emptyList(),
                    sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
                ),
                arabic = false,
                cancel = null,
            )
            assertTrue("Expected >= 224 reciters from Rust, got ${allEn.size}", allEn.size >= 224)

            val allAr = engine.listRecitersSortedByName(true)
            assertEquals("EN and AR reciter catalogs must have identical count", allEn.size, allAr.size)

            // RECITER_MERGES: legacy Yaser Salamah UUID resolves transparently to canonical Yasser Salamah
            val legacyMergedId = "37761060-bd83-4b46-8fec-e71627eb0531"
            val canonicalId = "b5312425-cc6b-4e53-b862-5b389c5dea94"
            val resolvedFromLegacy = engine.getReciter(legacyMergedId)
            assertNotNull("Legacy merged ID must resolve via RECITER_MERGES", resolvedFromLegacy)
            assertEquals(canonicalId, resolvedFromLegacy!!.id)
            assertEquals("ياسر سلامة", engine.reciterDisplayName(legacyMergedId, true))

            // Merged duplicate must not appear twice in browse list
            assertFalse(
                "Legacy merged ID must not remain as a separate entry in browseReciters",
                allEn.any { it.id == legacyMergedId },
            )
            assertEquals(1, allEn.count { it.id == canonicalId })

            // Zero bogus /car-artwork/surah-001.png URLs anywhere in reciter portraits
            allEn.forEach { rec ->
                val img = rec.imageUrl
                if (img != null) {
                    assertFalse(
                        "Reciter ${rec.id} must never reference bogus /car-artwork/ URL: $img",
                        img.contains("/car-artwork/", ignoreCase = true),
                    )
                }
            }
        }
    }

    @Test
    fun qiraatTeachersRewayatChipsFiltersAndDownloadPlan() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("reciters_filters_downloads"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine

            val teachers = engine.qiraatTeachers()
            assertEquals("Canonical Qira'at registry must expose all 10 teachers", 10, teachers.size)
            val firstTeacher = teachers.first()
            val students = engine.qiraatStudentsForTeacher(firstTeacher.key)
            assertTrue("Teacher ${firstTeacher.key} must have >= 1 student", students.isNotEmpty())

            val chips = engine.availableRewayatChips()
            assertTrue("availableRewayatChips must be non-empty", chips.isNotEmpty())

            // Filter by teacher + style + surahId
            val filtered = engine.browseReciters(
                filter = FfiBrowseRecitersFilter(
                    surahId = 1u,
                    query = null,
                    teacher = firstTeacher.key,
                    student = null,
                    styles = listOf("murattal"),
                    rewayatChipKeys = emptyList(),
                    sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
                ),
                arabic = false,
                cancel = null,
            )
            assertTrue("Expected matching murattal reciters for ${firstTeacher.key}", filtered.isNotEmpty())
            assertTrue(
                "All filtered reciters must include Surah 1",
                filtered.all { r -> r.rewayat.any { s -> s.surahList.any { it.toInt() == 1 } } },
            )

            // Search query ranking
            val searchResult = engine.browseReciters(
                filter = FfiBrowseRecitersFilter(
                    surahId = null,
                    query = "Alafasy",
                    teacher = null,
                    student = null,
                    styles = emptyList(),
                    rewayatChipKeys = emptyList(),
                    sortBy = FfiReciterBrowseSortMode.ALPHABETICAL,
                ),
                arabic = false,
                cancel = null,
            )
            assertTrue("Query 'Alafasy' must match reciter", searchResult.isNotEmpty())
            val alafasy = searchResult.first()
            val profileRewayat = engine.sortReciterRewayatForProfile(alafasy.id)
            assertTrue("Reciter profile must expose sorted rewayat", profileRewayat.isNotEmpty())

            // Canonical Rust downloadPlanSurah (no Kotlin URL/path rules)
            val plan = engine.downloadPlanSurah(
                reciterId = alafasy.id,
                rewayatId = profileRewayat.first().id,
                surah = 1u,
                docsDir = session.documentsDir.absolutePath,
            )
            assertEquals(1, plan.specs.size)
            val spec = plan.specs.first()
            assertTrue("Download URL must be HTTPS", spec.url.startsWith("https://"))
            assertFalse("Download URL must never use /car-artwork/", spec.url.contains("/car-artwork/"))
            assertTrue("Final path must reside inside documentsDir", spec.finalPath.startsWith(session.documentsDir.absolutePath))
        }
    }

    @Test
    fun rustUserDbFavoriteLoveAndDedupPlaylistMutations() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("reciters_userdb"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val reciter = engine.listRecitersSortedByName(false).first()
            val stream = engine.sortReciterRewayatForProfile(reciter.id).first()

            // Favorite reciter toggle
            assertFalse(engine.isFavoriteReciter(reciter.id))
            assertTrue(engine.toggleFavoriteReciter(reciter.id, stream.id, 1_000L))
            assertTrue(engine.isFavoriteReciter(reciter.id))
            assertFalse(engine.toggleFavoriteReciter(reciter.id, stream.id, 2_000L))
            assertFalse(engine.isFavoriteReciter(reciter.id))

            // Loved recitation toggle
            assertFalse(engine.isLovedRecitation(1u, reciter.id, stream.id, null))
            assertTrue(engine.toggleLovedRecitation(1u, reciter.id, stream.id, null, 3_000L))
            assertTrue(engine.isLovedRecitation(1u, reciter.id, stream.id, null))

            // Playlist creation & deduplicated track insert
            val validatedName = engine.validatePlaylistName("  Evening Tilawah  ")
            assertEquals("Evening Tilawah", validatedName)
            val color = engine.pickNextPlaylistColor(emptyList())
            val plId = UUID.randomUUID().toString()
            engine.createPlaylist(
                FfiUserPlaylist(
                    id = plId,
                    name = validatedName,
                    description = null,
                    color = color,
                    createdAtMs = 4_000L,
                    updatedAtMs = 4_000L,
                    itemCount = 0u,
                ),
            )
            val track = FfiPlaylistTrack(
                id = UUID.randomUUID().toString(),
                playlistId = plId,
                surahNumber = 18u,
                reciterId = reciter.id,
                rewayatId = stream.id,
                userRecitationId = null,
                orderIndex = 0u,
                addedAtMs = 5_000L,
            )
            assertTrue("First insert should succeed", engine.addPlaylistTrackDedup(track, 5_000L))
            assertFalse(
                "Duplicate track insert should be deduplicated by Rust",
                engine.addPlaylistTrackDedup(track.copy(id = UUID.randomUUID().toString()), 6_000L),
            )
            assertEquals(1, engine.listPlaylistTracks(plId).size)
        }
    }

    @Test
    fun canonicalSurahTaskIdAndMatchingEnforceZeroPaddingAndRewayatIsolation() {
        assertEquals("surah:rec-1:rw-hafs:001", canonicalSurahTaskId("rec-1", "rw-hafs", 1))
        assertEquals("surah:rec-1:rw-hafs:018", canonicalSurahTaskId("rec-1", "rw-hafs", 18))
        assertEquals("surah:rec-1:rw-hafs:099", canonicalSurahTaskId("rec-1", "rw-hafs", 99))
        assertEquals("surah:rec-1:rw-hafs:114", canonicalSurahTaskId("rec-1", "rw-hafs", 114))

        fun fakeTask(taskId: String): DownloadTaskProjection = DownloadTaskProjection(
            taskId = taskId,
            kind = DownloadKind.SURAH_AUDIO,
            state = DownloadState.DOWNLOADING,
            bytesDone = 512L,
            bytesTotal = 1024L,
            attempt = 1,
            retryAfterMs = null,
            errorCode = null,
            errorMessage = null,
            finalPath = "/tmp/test.mp3",
            updatedAtMs = 1_000L,
        )

        // B-02: Zero-padded surahs 1..99 and 114 match strictly within (reciterId, rewayatId)
        for (surahId in listOf(1, 18, 99, 114)) {
            val task = fakeTask(canonicalSurahTaskId("rec-1", "rw-hafs", surahId))
            assertTrue(
                "Task ${task.taskId} must match surah $surahId under rw-hafs",
                matchesSurahDownloadTask(task, "rec-1", "rw-hafs", surahId),
            )
            assertFalse(
                "Task ${task.taskId} must NEVER bleed into different rewayatId rw-warsh",
                matchesSurahDownloadTask(task, "rec-1", "rw-warsh", surahId),
            )
            assertFalse(
                "Task ${task.taskId} must NEVER bleed into different reciterId rec-2",
                matchesSurahDownloadTask(task, "rec-2", "rw-hafs", surahId),
            )
        }
        // Zero prefix collision between surah 1 and surah 10 / 11
        val surah10Task = fakeTask(canonicalSurahTaskId("rec-1", "rw-hafs", 10))
        assertFalse(matchesSurahDownloadTask(surah10Task, "rec-1", "rw-hafs", 1))
        assertTrue(matchesSurahDownloadTask(surah10Task, "rec-1", "rw-hafs", 10))

        // R2-m4: Blank rewayatId produces "surah:<reciterId>:<001>" matching Rust downloads.rs:1152-1153
        assertEquals("surah:rec-1:001", canonicalSurahTaskId("rec-1", "", 1))
        assertEquals("surah:rec-1:114", canonicalSurahTaskId("rec-1", "   ", 114))
        val blankRewayatTask = fakeTask("surah:rec-1:001")
        assertTrue(matchesSurahDownloadTask(blankRewayatTask, "rec-1", "", 1))
        assertFalse(matchesSurahDownloadTask(blankRewayatTask, "rec-1", "rw-hafs", 1))
        assertFalse(matchesSurahDownloadTask(fakeTask("surah:rec-1:rw-hafs:001"), "rec-1", "", 1))
    }

    @Test
    fun withCancellableFfiCancelsInFlightAndPreventsPreDispatchExecution() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("reciters_cancellable_ffi"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use {
            runBlocking {
                // 1. Pre-dispatch cancellation must skip execution without allocating/leaking a token (R2-M2)
                val preDispatchRan = AtomicBoolean(false)
                val cancelledJob = launch {
                    cancel()
                    withCancellableFfi(ioDispatcher = Dispatchers.IO) {
                        preDispatchRan.set(true)
                    }
                }
                cancelledJob.join()
                assertTrue(cancelledJob.isCancelled)
                assertFalse("Pre-cancelled coroutine must never execute FFI block (R2-M2)", preDispatchRan.get())

                // 2. In-flight cancellation must cooperatively flip FfiCancellationToken.isCancelled() via invokeOnCompletion
                val enteredBlock = CountDownLatch(1)
                val sawCancelled = CountDownLatch(1)
                val rethrewCancel = AtomicBoolean(false)

                val inFlightJob = launch(Dispatchers.Default) {
                    try {
                        withCancellableFfi(ioDispatcher = Dispatchers.IO) { token ->
                            assertFalse("Token must start uncancelled", token.isCancelled())
                            enteredBlock.countDown()
                            val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
                            while (!token.isCancelled() && System.nanoTime() < deadline) {
                                Thread.sleep(5)
                            }
                            if (token.isCancelled()) {
                                sawCancelled.countDown()
                                throw CancellationException("Observed cooperative Rust cancellation")
                            }
                        }
                    } catch (_: CancellationException) {
                        rethrewCancel.set(true)
                    }
                }

                assertTrue("Timed out waiting to enter withCancellableFfi", enteredBlock.await(5, TimeUnit.SECONDS))
                inFlightJob.cancel()
                assertTrue(
                    "Cancelling parent coroutine must flip live FfiCancellationToken.isCancelled() (R2-M2)",
                    sawCancelled.await(5, TimeUnit.SECONDS),
                )
                inFlightJob.join()
                assertTrue("withCancellableFfi must propagate CancellationException", rethrewCancel.get())
            }
        }
    }

    @Test
    fun localizedRewayahTabLabelsAndBrowseSubtitlesTranslateToArabicWithoutEnglishLeaks() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("reciters_localized_rewayat"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val allReciters = engine.listRecitersSortedByName(false)
            val hafsMurattal = allReciters
                .flatMap { it.rewayat }
                .first {
                    it.rawName.contains("Hafs", ignoreCase = true) &&
                        it.style == RecitationStyle.MURATTAL
                }
            val warshStream = allReciters
                .flatMap { it.rewayat }
                .first { it.rawName.contains("Warsh", ignoreCase = true) }

            // Evaluate English localization before switching the shared Rust engine to Arabic
            val enStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialLanguage = LanguageCode.EN,
            ).strings.value
            assertEquals("Hafs · Murattal", localizedRewayahTabLabel(hafsMurattal, engine, enStrings))

            val arStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialLanguage = LanguageCode.AR,
            ).strings.value
            // B-01 & A5B-V04: Exact "<Rewayah> · <Style>" localized format
            assertEquals("حفص · مرتل", localizedRewayahTabLabel(hafsMurattal, engine, arStrings))

            val arWarshTab = localizedRewayahTabLabel(warshStream, engine, arStrings)
            assertTrue("Arabic Warsh tab must contain 'ورش', got '$arWarshTab'", arWarshTab.contains("ورش"))
            assertFalse("Arabic Warsh tab must not leak English 'Warsh': '$arWarshTab'", arWarshTab.contains("Warsh", ignoreCase = true))

            // Single-rewayah browse card subtitle in Arabic must never leak English
            val singleHafsReciter = allReciters.first { r ->
                r.rewayat.size == 1 && r.rewayat.first().rawName.contains("Hafs", ignoreCase = true)
            }
            val arSub = localizedBrowseRewayatSubtitle(singleHafsReciter, engine, arStrings)
            assertEquals("حفص", arSub)
        }
    }

    @Test
    fun reciterPortraitAssetsNormalizationAndAliasesMatchDevelopRef() {
        assertEquals(
            "mahmoud-el-sheimy",
            ReciterPortraitAssets.normalizeReciterImageKey("Mahmood Alsheimy"),
        )
        assertEquals(
            "mahmoud-khalil-al-hussary",
            ReciterPortraitAssets.normalizeReciterImageKey("Mahmoud Khalil Al-Hussary"),
        )
        assertEquals(
            "saud-al-shuraim",
            ReciterPortraitAssets.normalizeReciterImageKey("Sa'ud Al-Shuraim"),
        )
    }

    // @ai-start
    @Test
    fun pickingAReciterForASurahUsesTheSavedRewayah() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("reciters_pick_for_surah"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val abdulbasit = engine.getReciter("2821b3d7-ef99-49b2-9f45-bac57f8c3235")!!
            val hafs = abdulbasit.rewayat.first { it.rawName.contains("Hafs") && it.rawStyle == "murattal" }

            assertEquals(
                abdulbasit.rewayat.first { streamHasSurah(it, 1) }.id,
                pickStreamForSurah(abdulbasit, null, savedRewayatIdForReciter(engine, abdulbasit.id), 1)?.id,
            )
            saveRewayatIdForReciter(engine, abdulbasit.id, hafs.id)
            assertEquals(
                hafs.id,
                pickStreamForSurah(abdulbasit, null, savedRewayatIdForReciter(engine, abdulbasit.id), 1)?.id,
            )

            // Mishary's first stream has no Al-Baqarah, so saving it cannot make it play.
            val mishary = engine.getReciter(BUILT_IN_DEFAULT_RECITER_ID)!!
            val partial = mishary.rewayat.first { !streamHasSurah(it, 2) }
            assertEquals(
                mishary.rewayat.first { streamHasSurah(it, 2) }.id,
                pickStreamForSurah(mishary, null, partial.id, 2)?.id,
            )
            assertEquals(null, pickStreamForSurah(mishary.copy(rewayat = listOf(partial)), null, partial.id, 2))
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun numberedRecitationStylesKeepTheirNumberInTheTabLabel() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("reciters_numbered_styles"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = session.nativeEngine.engine
            val ayyub = engine.listRecitersSortedByName(false).first { reciter ->
                reciter.name.contains("Ayyub", ignoreCase = true) &&
                    reciter.rewayat.map { it.rawStyle }.containsAll(listOf("murattal 2", "murattal 1"))
            }
            val second = ayyub.rewayat.first { it.rawStyle == "murattal 2" }
            val first = ayyub.rewayat.first { it.rawStyle == "murattal 1" }

            val en = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialLanguage = LanguageCode.EN,
            ).strings.value
            assertEquals("Hafs · Murattal 2", localizedRewayahTabLabel(second, engine, en))
            assertEquals("Hafs · Murattal 1", localizedRewayahTabLabel(first, engine, en))
            assertEquals("Mojawwad 2", localizedRecitationStyle(RecitationStyle.UNKNOWN, " mojawwad2 ", en))
            assertEquals("Murattal", localizedRecitationStyle(RecitationStyle.MURATTAL, "murattal", en))

            val ar = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine },
                initialLanguage = LanguageCode.AR,
            ).strings.value
            val arSecond = localizedRewayahTabLabel(second, engine, ar)
            val arFirst = localizedRewayahTabLabel(first, engine, ar)
            assertTrue(arSecond, arSecond.endsWith("مرتل ٢"))
            assertTrue(arFirst, arFirst.endsWith("مرتل ١"))
        }
    }
    // @ai-end
}
