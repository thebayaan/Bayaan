import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class DataLiveCatalogTests: XCTestCase {
    // MARK: - Wave 4 Live-FFI Parity Tests (M5 / M6 / M7)

    @MainActor
    private func openHydratedRealAssetEngine() async throws -> (engine: UniFfiBayaanEngine, stagedData: URL, tempDir: URL) {
        let fm = FileManager.default
        let iosRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
        let stagedData = iosRoot.appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let recitersJson = stagedData.appendingPathComponent("data/reciters-fallback.json")
        let adhkarJson = stagedData.appendingPathComponent("data/adhkar.json")
        try XCTSkipUnless(
            fm.fileExists(atPath: recitersJson.path) && fm.fileExists(atPath: adhkarJson.path),
            "Staged bayaan_data with reciters-fallback.json and adhkar.json required"
        )

        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("bayaan_w4_ffi_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let userDbPath = tempDir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine.openFast(
            stagedData.path,
            userDbPath: userDbPath,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        let token = UniFfiBayaanEngine.makeCancellationToken()
        _ = try await Task.detached(priority: .userInitiated) {
            try engine.hydrateBackground(cancel: token)
        }.value
        BayaanAssetResolver.shared.registerAllAssets(additionalRoot: stagedData)
        return (engine, stagedData, tempDir)
    }

    @MainActor
    func testM5LiveFfiSearchGoldenSamplesThreeWaySurahSort224RecitersAnd12SystemPlaylists() async throws {
        let (engine, _, tempDir) = try await openHydratedRealAssetEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. 3-way Surah sort (Asc, Desc, Revelation) + 30 Juz quick-jump + 28 breakpoints.
        let all30Juz = engine.allJuzSections()
        XCTAssertEqual(all30Juz.count, 30)
        XCTAssertEqual(all30Juz.first?.startPage, 1)
        XCTAssertEqual(all30Juz.last?.startPage, 582)
        XCTAssertEqual(engine.juzDisplayName(juz: 30, arabic: false), "Juz 'Amma")
        XCTAssertEqual(engine.juzDisplayName(juz: 30, arabic: true), "جزء عمّ")

        let ascBuilt = engine.buildSurahListItems(mode: .asc, surahIdsOverride: nil, isListView: true, numColumns: 1, juzHeaders: true)
        XCTAssertEqual(ascBuilt.stickyIndices.count, 28)
        XCTAssertEqual(ascBuilt.items.count, 142) // 114 surahs + 28 juz headers
        let ascSurahs: [UInt16] = ascBuilt.items.flatMap { row -> [UInt16] in
            if case let .surahRow(ids, _, _, _) = row { return ids }
            return []
        }
        XCTAssertEqual(ascSurahs.count, 114)
        XCTAssertEqual(ascSurahs.first, 1)
        XCTAssertEqual(ascSurahs.last, 114)

        let descBuilt = engine.buildSurahListItems(mode: .desc, surahIdsOverride: nil, isListView: true, numColumns: 1, juzHeaders: true)
        XCTAssertEqual(descBuilt.stickyIndices.count, 28)
        let descSurahs: [UInt16] = descBuilt.items.flatMap { row -> [UInt16] in
            if case let .surahRow(ids, _, _, _) = row { return ids }
            return []
        }
        XCTAssertEqual(descSurahs.first, 114)
        XCTAssertEqual(descSurahs.last, 1)

        let revBuilt = engine.buildSurahListItems(mode: .revelation, surahIdsOverride: nil, isListView: true, numColumns: 1, juzHeaders: true)
        XCTAssertTrue(revBuilt.stickyIndices.isEmpty, "Revelation sort must have zero Juz headers")
        let revSurahs: [UInt16] = revBuilt.items.flatMap { row -> [UInt16] in
            if case let .surahRow(ids, _, _, _) = row { return ids }
            return []
        }
        XCTAssertEqual(revSurahs.count, 114)
        XCTAssertEqual(revSurahs.first, 96, "Al-'Alaq (96) is first in revelation order")

        // 2. Search golden samples (Surahs, Reciters, Arabic Quran text, Root search, Cancellation).
        let fatihaHits = try engine.searchSurahs(query: "fatiha", limit: 5, cancel: nil)
        XCTAssertEqual(fatihaHits.first?.surahId, 1)

        let kahfUniversal = try engine.searchUniversal(query: "kahf", cancel: nil)
        XCTAssertFalse(kahfUniversal.isQuranQuery)
        XCTAssertTrue(kahfUniversal.catalogHits.contains {
            if case let .surah(id, _) = $0 { return id == 18 }
            return false
        })

        let misharyUniversal = try engine.searchUniversal(query: "mishary", cancel: nil)
        XCTAssertTrue(misharyUniversal.catalogHits.contains {
            if case .reciter = $0 { return true }
            return false
        })

        // Arabic Quran text golden sample ("الله لا إله إلا هو الحي القيوم" -> Ayat al-Kursi 2:255)
        let kursiOutcome = try engine.searchQuranOutcome(query: "الله لا إله إلا هو الحي القيوم", cancel: nil)
        if case let .text(res, _) = kursiOutcome {
            XCTAssertTrue(
                res.hits.contains(where: { $0.verseKey == VerseKey(surah: 2, ayah: 255) }),
                "Golden Ayat al-Kursi query must return verse 2:255"
            )
        } else {
            XCTFail("Expected .text outcome for Ayat al-Kursi query, got \(kursiOutcome)")
        }
        let arabicUniversal = try engine.searchUniversal(query: "الحمد لله رب العالمين", cancel: nil)
        XCTAssertTrue(arabicUniversal.isQuranQuery)
        if case let .text(res, _) = arabicUniversal.quranOutcome {
            XCTAssertTrue(
                res.hits.contains(where: { $0.verseKey == VerseKey(surah: 1, ayah: 2) }),
                "Golden Fatiha 1:2 query must return verse 1:2"
            )
        } else {
            XCTFail("Expected .text outcome for Fatiha 1:2 query, got \(arabicUniversal.quranOutcome)")
        }

        // Cooperative cancellation check
        let cancelToken = engine.createCancellationToken()
        cancelToken.cancel()
        XCTAssertThrowsError(try engine.searchUniversal(query: "alafasy", cancel: cancelToken)) { err in
            XCTAssertEqual(err as? BayaanError, .cancelled)
        }

        // 3. Full 224+ reciters catalog & Hafs-first profile rewayat sorting.
        _ = try? engine.applyReciterMerges()
        let allReciters = try engine.listRecitersSortedByName(arabic: false)
        XCTAssertGreaterThanOrEqual(
            allReciters.count,
            224,
            "Full catalog must expose all 224+ canonical reciters"
        )
        let rankedAlafasy = try engine.rankReciters(query: "alafasy", limit: 5, cancel: nil)
        XCTAssertFalse(rankedAlafasy.isEmpty)
        if let firstReciterId = rankedAlafasy.first?.reciterId {
            let sortedStreams = try engine.sortReciterRewayatForProfile(reciterId: firstReciterId)
            XCTAssertFalse(sortedStreams.isEmpty)
        }

        // 4. All 12 curated System Playlists with playable reciter resolution.
        let playlists = engine.listSystemPlaylistsLocalized()
        XCTAssertEqual(playlists.count, 12, "Bayaan must ship exactly 12 curated System Playlists")
        for meta in playlists {
            let detail = try XCTUnwrap(engine.getSystemPlaylist(id: meta.id), "System playlist \(meta.id) must resolve")
            XCTAssertFalse(detail.surahIds.isEmpty, "System playlist \(meta.id) must contain surahs")
            let resolvedReciter = try engine.resolveReciterForSystemPlaylist(playlistId: meta.id)
            XCTAssertNotNil(resolvedReciter, "System playlist \(meta.id) must resolve a valid reciter")
        }
    }

    @MainActor
    func testM6LiveFfiTwelveHomeShelvesAnd29x134x412AdhkarWith425BundledMp3s() async throws {
        let (engine, stagedData, tempDir) = try await openHydratedRealAssetEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. All 12 `branding.js` Home shelves in exact Rust order (zero Khatmah/Reminders/Onboarding).
        let fridayMorning = LocalTimeContext(
            nowUnixMs: 1_775_809_800_000,
            localYmd: "2026-04-10",
            localHour: 8,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )
        let feed = try engine.buildRichHomeFeed(
            time: fridayMorning,
            options: HomeFeedOptionsModel(sessionSeed: 123, recitersViewOpenCount: 1)
        )
        let expectedShelfIds = [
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
        ]
        XCTAssertEqual(feed.shelves.map(\.id), expectedShelfIds, "Home feed must emit all 12 branding.js shelves in exact order")
        XCTAssertFalse(feed.shelves.contains(where: { $0.id.contains("khatmah") || $0.id.contains("reminder") || $0.id.contains("onboarding") }))
        XCTAssertFalse(feed.heroCards.browseAllHero.titleEn.isEmpty)
        XCTAssertFalse(feed.heroCards.randomRecitationHero.labelEn.isEmpty)
        let featuredShelf = try XCTUnwrap(feed.shelves.first(where: { $0.id == "featured" }))
        XCTAssertFalse(featuredShelf.reciters.isEmpty)
        let adhkarShelf = try XCTUnwrap(feed.shelves.first(where: { $0.id == "adhkar" }))
        XCTAssertEqual(adhkarShelf.adhkarCategories.count, 13)

        let ipadLayout = engine.computeIpadShelfLayout(paneWidth: 1024)
        XCTAssertGreaterThanOrEqual(ipadLayout.numColumns, 4)
        XCTAssertGreaterThan(ipadLayout.cardWidth, 100)

        // 2. 29 Super-Categories (13 Main + 16 Other) & 58 paired dark/light illustration PNGs.
        let mainCats = try engine.adhkarBentoInterleaved(section: .main)
        let otherCats = try engine.adhkarBentoInterleaved(section: .other)
        XCTAssertEqual(mainCats.count, 13)
        XCTAssertEqual(otherCats.count, 16)
        XCTAssertEqual(mainCats.count + otherCats.count, 29)

        let illustrations = engine.adhkarAllIllustrations()
        XCTAssertEqual(illustrations.count, 29)
        let adhkarImgDir = stagedData.appendingPathComponent("adhkar-images", isDirectory: true)
        let pngFiles = try FileManager.default.contentsOfDirectory(atPath: adhkarImgDir.path).filter { $0.hasSuffix(".png") }
        XCTAssertEqual(pngFiles.count, 58, "All 29 super-categories must have paired dark+light PNG illustrations (58 files)")

        // 3. 29 super-categories, 134 sub-categories & 412 unique Adhkar items.
        let allSuperCategories = mainCats + otherCats
        XCTAssertEqual(engine.adhkarCategories().count, 29, "Engine must expose all 29 Adhkar super-categories")
        var uniqueSubCategoryIds = Set<String>()
        var uniqueDhikrIds = Set<String>()
        for sc in allSuperCategories {
            for cid in sc.categoryIds {
                uniqueSubCategoryIds.insert(cid)
            }
            for item in engine.dhikrItems(categoryId: sc.id) {
                uniqueDhikrIds.insert(item.id)
            }
        }
        XCTAssertEqual(uniqueSubCategoryIds.count, 134, "Hisnul Muslim catalog must span all 134 sub-categories")
        XCTAssertEqual(uniqueDhikrIds.count, 412, "Hisnul Muslim catalog must contain exactly 412 unique dhikr items")

        // 4. All 425 bundled MP3 files (406 regular + 19 evening = 13 overrides + 6 variant rows).
        let adhkarAudioDir = stagedData.appendingPathComponent("audio/adhkar", isDirectory: true)
        let mp3Files = try FileManager.default.contentsOfDirectory(atPath: adhkarAudioDir.path).filter { $0.hasSuffix(".mp3") }
        XCTAssertEqual(mp3Files.count, 425, "Staged bundle must ship all 425 Hisnul Muslim Adhkar MP3s")

        let audit = try engine.auditAdhkarBundledAudio()
        XCTAssertEqual(audit.totalBundledMp3s, 425)
        XCTAssertEqual(audit.regularMp3s, 406)
        XCTAssertEqual(audit.eveningMp3s, 19)
        XCTAssertEqual(audit.activeEveningOverrides, 13)
        XCTAssertEqual(audit.eveningVariantRowMp3s, 6)
        XCTAssertEqual(audit.referencedUniqueMp3s, 425)
        XCTAssertTrue(audit.dhikrWithMissingAudioFile.isEmpty)
        XCTAssertTrue(audit.unbundledReferencedFiles.isEmpty)
        XCTAssertTrue(audit.unreferencedBundledFiles.isEmpty)

        // Play-All queue & reducer parity
        let morningQueue = try engine.adhkarBuildPlayAllQueueForSuperCategory("morning-adhkar")
        XCTAssertGreaterThan(morningQueue.playableCount, 0)
        let eveningQueue = try engine.adhkarBuildPlayAllQueueForSuperCategory("evening-adhkar")
        XCTAssertGreaterThan(eveningQueue.playableCount, 0)
    }

    @MainActor
    func testM7LiveFfiFlatBookmarksFiveHighlightsMultiVerseNotesPlaylistReorderUploadsAndShareCard1080Png() async throws {
        let (engine, _, tempDir) = try await openHydratedRealAssetEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let uploadsDir = tempDir.appendingPathComponent("user-recitations", isDirectory: true)
        let store = UserCollectionStore(engine: engine, uploadsDirectory: uploadsDir)

        // 1. Flat bookmarks (zero folders).
        let inserted = try engine.addFlatBookmark(FlatBookmarkModel(
            id: "bm_kursi",
            verseKey: "2:255",
            surahNumber: 2,
            ayahNumber: 255,
            pageNumber: 42,
            label: "Ayat al-Kursi",
            rewayahId: .hafs,
            createdAtMs: 1_000,
            updatedAtMs: 1_000
        ))
        XCTAssertTrue(inserted)
        XCTAssertTrue(try engine.isFlatBookmarked(anchor: "2:255"))
        XCTAssertEqual(try engine.listFlatBookmarks().count, 1)

        // 2. All 5 canonical highlight colors (yellow, green, blue, orange, purple).
        let allFiveColors: [(UInt16, HighlightColorKind)] = [
            (1, .yellow),
            (2, .green),
            (3, .blue),
            (4, .orange),
            (5, .purple),
        ]
        for (idx, (ayah, color)) in allFiveColors.enumerated() {
            let saved = try engine.upsertAnnotatedHighlight(AnnotatedHighlightModel(
                id: "hl_1_\(ayah)",
                verseKey: "1:\(ayah)",
                surahNumber: 1,
                ayahNumber: ayah,
                color: color,
                pageNumber: 1,
                rewayahId: .hafs,
                createdAtMs: Int64(2_000 + idx),
                updatedAtMs: Int64(2_000 + idx)
            ))
            XCTAssertEqual(saved.color, color)
        }
        let highlights = try engine.listAnnotatedHighlights()
        XCTAssertEqual(highlights.count, 5)
        XCTAssertEqual(Set(highlights.map(\.color)), Set(allFiveColors.map(\.1)))

        // 3. Multi-verse notes spanning 2:255..2:256.
        try engine.addMultiVerseNote(MultiVerseNoteModel(
            id: "note_kursi_pair",
            verseKey: "2:255",
            surahNumber: 2,
            ayahNumber: 255,
            content: "Tawhid and no compulsion in religion",
            verseKeys: ["2:255", "2:256"],
            tags: ["tawhid"],
            rewayahId: .hafs,
            createdAtMs: 3_000,
            updatedAtMs: 3_000
        ))
        XCTAssertEqual(try engine.multiVerseNotesCountForVerse(anchor: "2:255"), 1)
        XCTAssertEqual(try engine.multiVerseNotesCountForVerse(anchor: "2:256"), 1)
        XCTAssertTrue(try engine.updateNoteContent(id: "note_kursi_pair", content: "Updated reflection", updatedAtMs: 3_500))
        XCTAssertEqual(try engine.getMultiVerseNote(id: "note_kursi_pair")?.content, "Updated reflection")

        // 4. Playlist creation, track dedup, and live track reorder.
        let colorHex = engine.pickNextPlaylistColor(existingColors: [])
        try engine.createPlaylist(UserPlaylistRecord(
            id: "pl_w4",
            name: "Night Study",
            color: colorHex,
            createdAtMs: 4_000,
            updatedAtMs: 4_000
        ))
        let t1 = PlaylistTrackRecord(
            id: "trk_1", playlistId: "pl_w4", surahNumber: 67, reciterId: "mishary-rashid-alafasy",
            rewayatId: "hafs", userRecitationId: nil, orderIndex: 0, addedAtMs: 4_100
        )
        let t2 = PlaylistTrackRecord(
            id: "trk_2", playlistId: "pl_w4", surahNumber: 36, reciterId: "mishary-rashid-alafasy",
            rewayatId: "hafs", userRecitationId: nil, orderIndex: 1, addedAtMs: 4_200
        )
        XCTAssertTrue(try engine.addPlaylistTrackDedup(t1, nowMs: 4_100))
        XCTAssertFalse(try engine.addPlaylistTrackDedup(t1, nowMs: 4_150), "Duplicate playlist track must be deduplicated")
        XCTAssertTrue(try engine.addPlaylistTrackDedup(t2, nowMs: 4_200))
        try engine.reorderPlaylistItems(playlistId: "pl_w4", orderedItemIds: ["trk_2", "trk_1"], updatedAtMs: 4_300)
        let reordered = try engine.listPlaylistTracks(playlistId: "pl_w4")
        XCTAssertEqual(reordered.map(\.id), ["trk_2", "trk_1"])

        // 5. Upload-isolated loved surahs & Uploads CRUD/Organize.
        let sampleAudio = tempDir.appendingPathComponent("test_upload.mp3")
        try Data("ID3-sample-audio-bytes".utf8).write(to: sampleAudio)
        let imported = try store.importAudioFile(from: sampleAudio, title: "Surah Al-Mulk Custom")
        XCTAssertEqual(store.uploads.count, 1)
        let organized = try engine.organizeUserUpload(
            uploadId: imported.id,
            update: UserUploadOrganizeUpdateModel(
                uploadType: .set(.surah),
                title: .set("Al-Mulk Studio"),
                reciterId: .set("mishary-rashid-alafasy"),
                surahNumber: .set(67)
            ),
            nowMs: 5_000
        )
        XCTAssertEqual(organized?.title, "Al-Mulk Studio")
        XCTAssertEqual(organized?.surahNumber, 67)

        XCTAssertTrue(try engine.toggleLovedRecitation(
            surahNumber: 67, reciterId: "mishary-rashid-alafasy", rewayatId: "hafs", userRecitationId: nil, nowMs: 5_100
        ))
        XCTAssertFalse(try engine.isLovedRecitation(
            surahNumber: 67, reciterId: "mishary-rashid-alafasy", rewayatId: "hafs", userRecitationId: imported.id
        ), "Catalog loved recitation must stay strictly isolated from user upload loved state")

        // 6. 2-Theme Dynamic-Height 1080px Share Card Studio PNG render (`#f4f3ec` light / `#050b10` dark).
        let verseKey = VerseKey(surah: 2, ayah: 255)
        let arabicText = (try? engine.verseShareText(rewayah: .hafs, verseKey: verseKey))
            ?? (try? engine.verseArabicText(rewayah: .hafs, verseKey: verseKey))
            ?? "ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ"
        let studioInput = StudioShareCardInput(
            verses: [
                StudioVerseEntryModel(
                    surahNumber: 2,
                    verseKey: "2:255",
                    text: arabicText,
                    basmallahText: nil
                )
            ],
            rewayah: .hafs,
            translation: "Allah — there is no deity except Him, the Ever-Living, the Sustainer of all existence.",
            verseRefText: "Al-Baqarah 2:255"
        )
        let renderer = StudioShareCardRenderer(engine: engine)
        let lightResult = try XCTUnwrap(renderer.renderPlanAndCGImage(
            input: studioInput,
            options: StudioShareCardRenderOptions(
                canvasWidth: 1080,
                isDarkMode: false,
                showBasmallah: true,
                showWatermark: true
            )
        ))
        XCTAssertEqual(lightResult.image.width, 1080)
        XCTAssertGreaterThan(lightResult.image.height, 400)
        XCTAssertEqual(lightResult.plan.colors.backgroundHex.lowercased(), "#f4f3ec")
        let lightPng = try XCTUnwrap(ShareCardRenderer.encodePNG(lightResult.image))
        XCTAssertEqual([UInt8](lightPng.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        let darkResult = try XCTUnwrap(renderer.renderPlanAndCGImage(
            input: studioInput,
            options: StudioShareCardRenderOptions(
                canvasWidth: 1080,
                isDarkMode: true,
                showBasmallah: false,
                showWatermark: true
            )
        ))
        XCTAssertEqual(darkResult.image.width, 1080)
        XCTAssertEqual(darkResult.plan.colors.backgroundHex.lowercased(), "#050b10")
        let darkPng = try XCTUnwrap(ShareCardRenderer.encodePNG(darkResult.image))
        XCTAssertNotEqual(lightPng, darkPng, "Light and Dark Share Card PNGs must render distinct palettes")
    }
}
