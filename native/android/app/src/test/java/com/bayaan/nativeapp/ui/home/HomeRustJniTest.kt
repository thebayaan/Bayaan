package com.bayaan.nativeapp.ui.home

import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiBayaanNowMode
import com.bayaan.core.ffi.FfiHomeCardActionId
import com.bayaan.core.ffi.FfiHomeCardOptionsInput
import com.bayaan.core.ffi.FfiHomeCardVariant
import com.bayaan.core.ffi.FfiHomeFeedOptions
import com.bayaan.core.ffi.FfiHomeShelfKind
import com.bayaan.core.ffi.FfiHomeShelfVariant
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalDayPart
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.core.models.AdhkarTimeWindow
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import java.time.LocalDateTime
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Live host-JNI integration tests for Android A6A Home Screen against the real compiled Rust
 * `libbayaan_ffi.so` and real staged parity assets (`/cache/staged-assets/bayaan_data`):
 * - `BayaanEngine.getHomeFeed(FfiLocalTimeContext)` hydration of all 12 canonical `branding.js`
 *   shelves with ZERO Khatmah / Reminders / Onboarding cards.
 * - Deterministic local time-context switching (Morning / Afternoon / Evening / Bedtime Al-Mulk /
 *   Friday Al-Kahf).
 * - `BayaanEngine.buildRichHomeFeed` hydration across all 12 shelves with live `UserDb` listening
 *   history, favorite reciters, user playlists, and `new-to-quran` open-count hiding (`>= 5`).
 * - Rust `resolveHomeCardOptions`, `computeIpadShelfLayout`, `pickRandomRecitations`,
 *   `formatRemainingTime`, and `meshPaletteForSurah` / `meshPaletteForKey`.
 */
class HomeRustJniTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private val expectedLegacyHomeFeedShelfOrder = listOf(
        "continue_listening",
        "new_to_quran",
        "favorites",
        "featured",
        "adhkar",
        "follow_along",
        "playlists",
        "exclusives",
        "tajweed",
        "memorization",
        "rewayat",
        "collection",
    )

    private val expectedBrandingShelfOrder = listOf(
        "continue-listening",
        "new-to-quran",
        "favorites",
        "featured",
        "adhkar",
        "follow-along",
        "playlists",
        "exclusives",
        "tajweed",
        "memorization",
        "rewayat",
        "collection",
    )

    private val expectedBrandingKinds = listOf(
        FfiHomeShelfKind.CONTINUE_LISTENING,
        FfiHomeShelfKind.NEW_TO_QURAN,
        FfiHomeShelfKind.FAVORITES,
        FfiHomeShelfKind.FEATURED,
        FfiHomeShelfKind.ADHKAR,
        FfiHomeShelfKind.FOLLOW_ALONG,
        FfiHomeShelfKind.PLAYLISTS,
        FfiHomeShelfKind.EXCLUSIVES,
        FfiHomeShelfKind.TAJWEED,
        FfiHomeShelfKind.MEMORIZATION,
        FfiHomeShelfKind.REWAYAT,
        FfiHomeShelfKind.COLLECTION,
    )

    @Test
    fun getHomeFeedHydratesAll12BrandingShelvesAndSwitchesByLocalTimeContext() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("home_get_feed"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = UniFfiHomeFeedEngine(session.nativeEngine.engine)

            // 1. Wednesday Morning (07:30)
            val morningCtx = localTimeContextOf(LocalDateTime.of(2026, 4, 8, 7, 30), ZoneOffset.UTC)
            assertEquals(4u.toUByte(), morningCtx.localWeekday)
            val morningFeed = engine.getHomeFeed(morningCtx)
            assertEquals("2026-04-08", morningFeed.localYmd)
            assertEquals(AdhkarTimeWindow.MORNING, morningFeed.adhkarTimeWindow)
            assertEquals("morning-adhkar", morningFeed.situationalAdhkarSuperId)
            assertNull("Wednesday morning should not trigger Friday/Bedtime surah prompt", morningFeed.situationalSurah)
            assertTrue("surahOfTheDay must be valid 1..114", morningFeed.surahOfTheDay.toInt() in 1..114)

            // Strictly all 12 canonical branding.js shelves, ZERO Khatmah/Reminders/Onboarding
            assertEquals(12, morningFeed.shelves.size)
            assertEquals(expectedLegacyHomeFeedShelfOrder, morningFeed.shelves.map { it.id })
            assertEquals(expectedBrandingKinds, morningFeed.shelves.map { it.kind })
            val bannedTokens = listOf("khatmah", "reminder", "onboard")
            for (shelf in morningFeed.shelves) {
                for (banned in bannedTokens) {
                    assertFalse(
                        "Shelf ${shelf.id} must never include $banned",
                        shelf.id.lowercase().contains(banned) || shelf.titleKey.lowercase().contains(banned),
                    )
                }
            }
            for (heroCard in morningFeed.heroCards) {
                for (banned in bannedTokens) {
                    assertFalse(
                        "Hero card $heroCard must never include $banned",
                        heroCard.lowercase().contains(banned),
                    )
                }
            }

            // 2. Friday morning (10:00) -> Surah Al-Kahf (18)
            val fridayCtx = localTimeContextOf(LocalDateTime.of(2026, 4, 10, 10, 0), ZoneOffset.UTC)
            assertEquals(6u.toUByte(), fridayCtx.localWeekday)
            val fridayFeed = engine.getHomeFeed(fridayCtx)
            assertEquals(18u.toUShort(), fridayFeed.situationalSurah?.surah)
            assertEquals("friday_kahf", fridayFeed.situationalSurah?.reasonKey)
            assertTrue(
                "Friday hero cards should advertise situational Al-Kahf",
                fridayFeed.heroCards.any { it == "situational:friday_kahf:18" },
            )

            // 3. Wednesday Evening (17:30) -> Evening Adhkar
            val eveningCtx = localTimeContextOf(LocalDateTime.of(2026, 4, 8, 17, 30), ZoneOffset.UTC)
            val eveningFeed = engine.getHomeFeed(eveningCtx)
            assertEquals(AdhkarTimeWindow.EVENING, eveningFeed.adhkarTimeWindow)
            assertEquals("evening-adhkar", eveningFeed.situationalAdhkarSuperId)

            // 4. Wednesday Bedtime Night (22:30) -> Surah Al-Mulk (67) + before-sleep adhkar
            val nightCtx = localTimeContextOf(LocalDateTime.of(2026, 4, 8, 22, 30), ZoneOffset.UTC)
            val nightFeed = engine.getHomeFeed(nightCtx)
            assertEquals(67u.toUShort(), nightFeed.situationalSurah?.surah)
            assertEquals("bedtime_mulk", nightFeed.situationalSurah?.reasonKey)
            assertEquals("before-sleep", nightFeed.situationalAdhkarSuperId)
        }
    }

    @Test
    fun buildRichHomeFeedHydratesAll12ShelvesFromUserDbAndRespectsTimeAndOpenCount() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("home_rich_feed"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = UniFfiHomeFeedEngine(session.nativeEngine.engine)
            val fridayCtx = localTimeContextOf(LocalDateTime.of(2026, 4, 10, 10, 0), ZoneOffset.UTC)

            // Discover real catalog reciters directly from Rust before seeding UserDb.
            val initialFeed = engine.buildRichHomeFeed(
                time = fridayCtx,
                options = FfiHomeFeedOptions(
                    sessionSeed = 777L,
                    recitersViewOpenCount = 0u,
                    timestampsRegistryLoaded = true,
                    activeAdhkarSession = null,
                    isAudioPlaying = false,
                    rowConfig = null,
                    lastCompletedRecitation = null,
                    customPinnedItems = emptyList(),
                    recentLimit = 20u,
                ),
            )
            val featuredReciters = initialFeed.shelves
                .first { it.kind == FfiHomeShelfKind.FEATURED }
                .reciters
            assertTrue("Expected real staged Featured reciters", featuredReciters.size >= 2)
            val reciterA = featuredReciters[0]
            val reciterB = featuredReciters[1]
            val nowMs = fridayCtx.nowUnixMs

            // Seed UserDb: listening history, favorite reciters, and a user playlist.
            engine.recordListeningHistory(
                entry = FfiListeningHistoryEntry(
                    id = "hist-${reciterA.id}-18",
                    reciterId = reciterA.id,
                    rewayatId = reciterA.rewayat.firstOrNull()?.id,
                    surahNumber = 18u,
                    positionMs = 420_000uL,
                    durationMs = 1_500_000uL,
                    isUserUpload = false,
                    userRecitationId = null,
                    titleOverride = null,
                    artistOverride = null,
                    playCount = 1u,
                    updatedAtMs = nowMs,
                ),
                incrementPlays = true,
            )
            assertTrue(engine.toggleFavoriteReciter(reciterA.id, reciterA.rewayat.firstOrNull()?.id, nowMs))
            assertTrue(engine.toggleFavoriteReciter(reciterB.id, reciterB.rewayat.firstOrNull()?.id, nowMs + 1))

            val playlistId = "pl-friday"
            engine.createPlaylist(
                FfiUserPlaylist(
                    id = playlistId,
                    name = "Friday Essentials",
                    description = null,
                    color = engine.pickNextPlaylistColor(emptyList()),
                    createdAtMs = nowMs,
                    updatedAtMs = nowMs,
                    itemCount = 0u,
                ),
            )
            assertTrue(
                engine.addPlaylistTrackDedup(
                    track = FfiPlaylistTrack(
                        id = "trk-1",
                        playlistId = playlistId,
                        surahNumber = 18u,
                        reciterId = reciterA.id,
                        rewayatId = reciterA.rewayat.firstOrNull()?.id,
                        userRecitationId = null,
                        orderIndex = 0u,
                        addedAtMs = nowMs,
                    ),
                    nowMs = nowMs,
                ),
            )

            // Offline reciters-fallback.json contains the 224 base reciters without live API
            // Bayaan Originals or timestamp-registry flags. Merge a Bayaan Original with
            // `has_timestamps: true` via live Rust `loadRecitersJson` (matching Rust's own
            // `m6_home_adhkar_tests.rs`) so both `follow-along` and `exclusives` populate too.
            session.nativeEngine.engine.loadRecitersJson(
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
                        "surah_list": [1, 18, 67],
                        "has_timestamps": true
                    }]
                }]""",
            )

            // Re-hydrate rich Home feed and verify all 12 shelves are visible in exact branding.js order.
            val hydrated = engine.buildRichHomeFeed(
                time = fridayCtx,
                options = FfiHomeFeedOptions(
                    sessionSeed = 777L,
                    recitersViewOpenCount = 0u,
                    timestampsRegistryLoaded = true,
                    activeAdhkarSession = null,
                    isAudioPlaying = false,
                    rowConfig = null,
                    lastCompletedRecitation = null,
                    customPinnedItems = emptyList(),
                    recentLimit = 20u,
                ),
            )

            assertEquals(12, hydrated.shelves.size)
            assertEquals(expectedBrandingShelfOrder, hydrated.shelves.map { it.id })
            assertEquals(expectedBrandingKinds, hydrated.shelves.map { it.kind })
            assertTrue(hydrated.situational.isFridayKahfWindow)
            assertEquals(18u.toUShort(), hydrated.situational.situationalSurah?.surah)

            // Every single one of the 12 shelves must be populated and visible!
            for (shelf in hydrated.shelves) {
                assertTrue("Expected shelf ${shelf.id} to be visible after seeding UserDb", shelf.isVisible)
            }

            val continueShelf = hydrated.shelves.first { it.kind == FfiHomeShelfKind.CONTINUE_LISTENING }
            assertEquals(FfiHomeShelfVariant.RECENT, continueShelf.variant)
            assertEquals("common:actions.clear", continueShelf.headerAction?.labelI18nKey)
            assertEquals(1, continueShelf.listeningHistory.size)

            val adhkarShelf = hydrated.shelves.first { it.kind == FfiHomeShelfKind.ADHKAR }
            assertEquals(FfiHomeShelfVariant.ADHKAR_HORIZONTAL, adhkarShelf.variant)
            assertEquals("home:home.seeMore", adhkarShelf.headerAction?.labelI18nKey)
            assertEquals(13, adhkarShelf.adhkarCategories.size)

            val rewayatShelf = hydrated.shelves.first { it.kind == FfiHomeShelfKind.REWAYAT }
            assertEquals(FfiHomeShelfVariant.REWAYAT, rewayatShelf.variant)
            assertTrue("Expected non-Hafs rewayat cards", rewayatShelf.rewayat.isNotEmpty())
            assertTrue("Hafs must be excluded from Explore by Rewayah shelf", rewayatShelf.rewayat.none { it.slug == "hafs" })

            // Verify `new-to-quran` hides once recitersViewOpenCount >= 5 (`NEW_TO_QURAN_MAX_OPENS`)
            val experiencedFeed = engine.buildRichHomeFeed(
                time = fridayCtx,
                options = FfiHomeFeedOptions(
                    sessionSeed = 777L,
                    recitersViewOpenCount = 5u,
                    timestampsRegistryLoaded = true,
                    activeAdhkarSession = null,
                    isAudioPlaying = false,
                    rowConfig = null,
                    lastCompletedRecitation = null,
                    customPinnedItems = emptyList(),
                    recentLimit = 20u,
                ),
            )
            assertFalse(
                "new-to-quran must hide after 5 opens",
                experiencedFeed.shelves.first { it.kind == FfiHomeShelfKind.NEW_TO_QURAN }.isVisible,
            )

            // Verify bedtime time context switches situational state cleanly
            val nightCtx = localTimeContextOf(LocalDateTime.of(2026, 4, 8, 22, 30), ZoneOffset.UTC)
            val nightRich = engine.buildRichHomeFeed(
                time = nightCtx,
                options = FfiHomeFeedOptions(
                    sessionSeed = 777L,
                    recitersViewOpenCount = 0u,
                    timestampsRegistryLoaded = true,
                    activeAdhkarSession = null,
                    isAudioPlaying = false,
                    rowConfig = null,
                    lastCompletedRecitation = null,
                    customPinnedItems = emptyList(),
                    recentLimit = 20u,
                ),
            )
            assertTrue(nightRich.situational.isBedtimeMulkWindow)
            assertEquals(FfiLocalDayPart.NIGHT, nightRich.situational.dayPart)
            assertEquals(FfiBayaanNowMode.BEDTIME, nightRich.situational.bayaanNowMode)
            assertEquals("before-sleep", nightRich.situational.situationalAdhkarOrder.firstOrNull())

            // Clearing listening history in Rust UserDb hides `continue-listening`
            assertTrue(engine.clearListeningHistory() >= 1u)
            val afterClear = engine.buildRichHomeFeed(
                time = fridayCtx,
                options = FfiHomeFeedOptions(
                    sessionSeed = 777L,
                    recitersViewOpenCount = 0u,
                    timestampsRegistryLoaded = true,
                    activeAdhkarSession = null,
                    isAudioPlaying = false,
                    rowConfig = null,
                    lastCompletedRecitation = null,
                    customPinnedItems = emptyList(),
                    recentLimit = 20u,
                ),
            )
            val continueAfterClear = afterClear.shelves.first { it.kind == FfiHomeShelfKind.CONTINUE_LISTENING }
            assertFalse(continueAfterClear.isVisible)
            assertTrue(continueAfterClear.listeningHistory.isEmpty())
        }
    }

    @Test
    fun rustHomeOptionsTabletPeekRandomPicksAndMeshPalettesAreDeterministic() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("home_helpers"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = UniFfiHomeFeedEngine(session.nativeEngine.engine)

            // 1. HomeCardOptionsPlan for Recent catalog track vs Reciter card vs Unresolved upload
            val recentPlan = engine.resolveHomeCardOptions(
                FfiHomeCardOptionsInput(
                    reciterId = "alafasy",
                    reciterName = "Mishary Rashid Alafasy",
                    surahId = 18u,
                    surahName = "Al-Kahf",
                    rewayatId = "hafs",
                    userRecitationId = null,
                    uploadResolved = false,
                    uploadReciterId = null,
                    uploadSurahId = null,
                    isFavoriteReciter = false,
                    isLoved = false,
                    variant = FfiHomeCardVariant.RECENT,
                ),
            )
            assertEquals(
                listOf(
                    FfiHomeCardActionId.CONTINUE,
                    FfiHomeCardActionId.QUEUE,
                    FfiHomeCardActionId.RECITER,
                    FfiHomeCardActionId.FAVORITE,
                    FfiHomeCardActionId.LOVE,
                    FfiHomeCardActionId.COLLECTION,
                    FfiHomeCardActionId.SHARE,
                    FfiHomeCardActionId.REMOVE,
                ),
                recentPlan.actions.map { it.id },
            )
            assertTrue(recentPlan.actions.last().destructive)

            val reciterPlan = engine.resolveHomeCardOptions(
                FfiHomeCardOptionsInput(
                    reciterId = "alafasy",
                    reciterName = "Mishary Rashid Alafasy",
                    surahId = null,
                    surahName = null,
                    rewayatId = "hafs",
                    userRecitationId = null,
                    uploadResolved = false,
                    uploadReciterId = null,
                    uploadSurahId = null,
                    isFavoriteReciter = true,
                    isLoved = false,
                    variant = FfiHomeCardVariant.RECITER,
                ),
            )
            assertEquals(
                listOf(
                    FfiHomeCardActionId.RECITER,
                    FfiHomeCardActionId.FAVORITE,
                    FfiHomeCardActionId.SHARE,
                ),
                reciterPlan.actions.map { it.id },
            )

            val unresolvedUploadPlan = engine.resolveHomeCardOptions(
                FfiHomeCardOptionsInput(
                    reciterId = "upload",
                    reciterName = "My Recitations",
                    surahId = null,
                    surahName = "Recording",
                    rewayatId = null,
                    userRecitationId = "missing-upload-id",
                    uploadResolved = false,
                    uploadReciterId = null,
                    uploadSurahId = null,
                    isFavoriteReciter = false,
                    isLoved = false,
                    variant = FfiHomeCardVariant.RECENT,
                ),
            )
            assertTrue(unresolvedUploadPlan.isUpload)
            assertFalse(unresolvedUploadPlan.canAddToQueue)
            assertFalse(unresolvedUploadPlan.canShare)
            assertTrue(unresolvedUploadPlan.actions.any { it.id == FfiHomeCardActionId.REMOVE })

            // 2. Tablet shelf peek math (`computeIpadShelfLayout`)
            val tabletLayout = engine.computeIpadShelfLayout(1024.0)
            assertTrue(tabletLayout.numColumns >= 2u)
            assertTrue(tabletLayout.cardWidth >= 150.0)
            assertTrue(tabletLayout.avatarWidth >= 96.0)
            assertEquals(16.0, tabletLayout.leadingPadding, 0.01)
            assertEquals(12.0, tabletLayout.gap, 0.01)

            // 3. Deterministic weighted random picks
            val picksA = engine.pickRandomRecitations(15u, 42L)
            val picksB = engine.pickRandomRecitations(15u, 42L)
            assertEquals(15, picksA.size)
            assertEquals(picksA, picksB)
            for (pick in picksA) {
                assertTrue(pick.surahId.toInt() in 1..114)
                val url = engine.buildSurahAudioUrl(pick.reciterId, pick.rewayatId, pick.surahId)
                assertTrue("Expected non-blank audio URL for pick $pick", url.isNotBlank())
            }

            // 4. Remaining time & mesh palette
            assertEquals("—", engine.formatRemainingTime(0.0, 0.0))
            assertEquals("45s", engine.formatRemainingTime(45.0, 120.0))
            assertEquals("12m", engine.formatRemainingTime(720.0, 1200.0))
            assertEquals("2h", engine.formatRemainingTime(7200.0, 10800.0))

            val palette = engine.meshPaletteForSurah(18u)
            assertEquals(4, palette.colors.size)
            val uploadPalette = engine.meshPaletteForKey("upload-demo-1")
            assertEquals(4, uploadPalette.colors.size)

            // 5. Gregorian weekday mapping across Sun(1)..Sat(7)
            val sunday = localTimeContextOf(LocalDateTime.of(2026, 4, 5, 9, 0), ZoneOffset.UTC)
            val monday = localTimeContextOf(LocalDateTime.of(2026, 4, 6, 9, 0), ZoneOffset.UTC)
            val saturday = localTimeContextOf(LocalDateTime.of(2026, 4, 11, 9, 0), ZoneOffset.UTC)
            assertEquals(1u.toUByte(), sunday.localWeekday)
            assertEquals(2u.toUByte(), monday.localWeekday)
            assertEquals(7u.toUByte(), saturday.localWeekday)

            // 6. Share URL builders
            val reciterUrl = engine.shareReciterUrl("mishary-rashid-alafasy")
            assertTrue(reciterUrl.contains("mishary-rashid-alafasy"))
            val recitationUrl = engine.shareRecitationUrl("mishary-rashid-alafasy", 18u, null, null)
            assertNotNull(recitationUrl)
            assertTrue(recitationUrl.contains("18"))
        }
    }

    @Test
    fun rewayatLocalizationSpacingAndHomeCardOptionIconContractsMatchReference() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("home_i18n_icons"),
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val engine = UniFfiHomeFeedEngine(session.nativeEngine.engine)
            val enStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            ).strings.value

            // 1. HomePageSpacing has 0dp top padding and 16dp horizontal padding (`A6-V09`)
            for (width in listOf(360, 411, 900, 1280)) {
                val spacing = HomePageSpacing.forWidth(width)
                assertEquals(0.dp, spacing.topPadding)
                assertEquals(16.dp, spacing.horizontalPadding)
            }

            // 2. English rewayah localization before switching shared Rust engine to Arabic
            assertEquals("Hafs", localizedRewayahDisplayName("hafs", "Hafs", enStrings))

            val arStrings = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.AR,
            ).strings.value

            // Every Rust Rewayah card localizes teacher & displayName into Arabic with zero English leaks (`R1-MAJOR-1`)
            val feed = engine.buildRichHomeFeed(
                time = localTimeContextOf(LocalDateTime.of(2026, 4, 10, 10, 0), ZoneOffset.UTC),
                options = FfiHomeFeedOptions(
                    sessionSeed = 42L,
                    recitersViewOpenCount = 0u,
                    timestampsRegistryLoaded = true,
                    activeAdhkarSession = null,
                    isAudioPlaying = false,
                    rowConfig = null,
                    lastCompletedRecitation = null,
                    customPinnedItems = emptyList(),
                    recentLimit = 20u,
                ),
            )
            val rewayatCards = feed.shelves.first { it.kind == FfiHomeShelfKind.REWAYAT }.rewayat
            assertTrue(rewayatCards.isNotEmpty())
            for (card in rewayatCards) {
                val arDisplay = localizedRewayahDisplayName(card.slug, card.displayName, arStrings)
                val arTeacher = localizedRewayahTeacher(card.teacher, arStrings)
                assertTrue(
                    "Arabic displayName for ${card.slug} must contain Arabic script, got '$arDisplay'",
                    arDisplay.any { it in '\u0600'..'\u06FF' },
                )
                assertTrue(
                    "Arabic teacher for '${card.teacher}' must contain Arabic script, got '$arTeacher'",
                    arTeacher.any { it in '\u0600'..'\u06FF' },
                )
            }
            assertEquals("حفص", localizedRewayahDisplayName("hafs", "Hafs", arStrings))
            // @ai-start
            // The tariq variants of a stream show the name of their rewayah.
            mapOf(
                "warsh-azraq" to "ورش",
                "warsh-asbahani" to "ورش",
                "qalon-nasheet" to "قالون",
                "al-bazzi-qunbul" to "البزي",
            ).forEach { (slug, expected) ->
                assertEquals(expected, localizedRewayahDisplayName(slug, "English", arStrings))
            }
            // @ai-end

            // Switch shared Rust engine back to EN for English option-sheet assertions
            val enStringsAgain = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            ).strings.value

            // 3. HomeCardOptionsSheet icon presentation contract (`A6-V04`)
            val plan = engine.resolveHomeCardOptions(
                FfiHomeCardOptionsInput(
                    reciterId = "alafasy",
                    reciterName = "Alafasy",
                    surahId = 18u,
                    surahName = "Al-Kahf",
                    rewayatId = "hafs",
                    userRecitationId = null,
                    uploadResolved = false,
                    uploadReciterId = null,
                    uploadSurahId = null,
                    isFavoriteReciter = true,
                    isLoved = false,
                    variant = FfiHomeCardVariant.RECENT,
                ),
            )
            val byId = plan.actions.associate { action ->
                action.id to resolveHomeCardActionPresentation(action, isFavoriteReciter = true, isLoved = false, strings = enStringsAgain)
            }
            val queueSpec = byId[FfiHomeCardActionId.QUEUE]!!.iconSpec as HomeCardActionIconSpec.Registry
            assertEquals(BayaanIcon.Queue, queueSpec.icon)
            assertTrue("Queue icon must be filled", queueSpec.filled)
            assertEquals(90f, queueSpec.rotationDegrees, 0.01f)

            val reciterSpec = byId[FfiHomeCardActionId.RECITER]!!.iconSpec as HomeCardActionIconSpec.Vector
            assertEquals(ProfileOutlineVector, reciterSpec.imageVector)

            val collectionSpec = byId[FfiHomeCardActionId.COLLECTION]!!.iconSpec as HomeCardActionIconSpec.Vector
            assertEquals(FeatherPlusCircleVector, collectionSpec.imageVector)

            val removeSpec = byId[FfiHomeCardActionId.REMOVE]!!.iconSpec as HomeCardActionIconSpec.Vector
            assertEquals(FeatherMinusCircleVector, removeSpec.imageVector)

            val loveSpec = byId[FfiHomeCardActionId.LOVE]!!.iconSpec as HomeCardActionIconSpec.Registry
            assertEquals(BayaanIcon.Heart, loveSpec.icon)
            assertEquals(22.dp, loveSpec.sizeDp)
        }
    }
}
