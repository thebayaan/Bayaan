import BayaanCoreModels
import BayaanRustBridge
import Foundation
import XCTest

/// Live Swift 6 -> UniFFI -> compiled Rust `libbayaan_ffi` integration tests for Milestones 5, 6, 7,
/// and the 2-theme dynamic-height 1080px Share Card Studio + URL/Text sharing builders.
final class M5M6M7BridgeTests: XCTestCase {
    private static let sampleRecitersJson = """
    [
        {
            "id": "mishary-rashid-alafasy",
            "name": "Mishary Rashid Alafasy",
            "name_arabic": "مشاري راشد العفاسي",
            "slug": "mishary-rashid-alafasy",
            "rewayat": [
                {
                    "id": "hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://server8.mp3quran.net/afs",
                    "surah_list": [1, 2, 18, 32, 36, 55, 56, 62, 67, 76, 78, 112, 113, 114],
                    "surah_total": 114
                }
            ]
        },
        {
            "id": "abdul-basit",
            "name": "Abdul Basit Abdul Samad",
            "name_arabic": "عبد الباسط عبد الصمد",
            "slug": "abdul-basit",
            "rewayat": [
                {
                    "id": "warsh",
                    "name": "Warsh A'n Nafi'",
                    "style": "Murattal",
                    "server": "https://server7.mp3quran.net/basit/warsh",
                    "surah_list": [1, 2, 18],
                    "surah_total": 3
                },
                {
                    "id": "hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://server7.mp3quran.net/basit",
                    "surah_list": [1, 2, 18, 36, 67, 112, 113, 114],
                    "surah_total": 114
                }
            ]
        }
    ]
    """

    private static let sampleAdhkarJson = """
    {
        "meta": {"total_categories": 2, "total_duas": 3, "source_book": "Hisnul Muslim"},
        "categories": [
            {"id": "27", "title": "Words of remembrance for morning and evening", "broad_tags": ["daily", "protection"], "dhikr_count": 2},
            {"id": "99", "title": "Supplications before sleeping", "broad_tags": ["daily"], "dhikr_count": 1}
        ],
        "super_category_dhikr_ids": {
            "morning-adhkar": ["d1", "d2"],
            "evening-adhkar": ["d1"]
        },
        "super_category_audio_overrides": {
            "evening-adhkar": {"d1": "adhkar_evening_d1.mp3"}
        },
        "adhkar": [
            {
                "id": "d1",
                "category_id": "27",
                "category_name": "Morning & Evening",
                "arabic": "يقول: ((أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ)) [ثلاثاً]",
                "translation": "We have reached the morning and all sovereignty belongs to Allah",
                "transliteration": "Asbahna wa asbahal-mulku lillah",
                "instruction": "Recite once",
                "repeat_count": 1,
                "audio_file": "adhkar_75.mp3",
                "audio_url": "https://cdn.thebayaan.com/adhkar/75.mp3",
                "order_index": 1
            },
            {
                "id": "d2",
                "category_id": "27",
                "category_name": "Morning & Evening",
                "arabic": "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ",
                "translation": "Glory be to Allah and praise Him",
                "transliteration": "SubhanAllahi wa bihamdihi",
                "instruction": "Recite 3 times",
                "repeat_count": 3,
                "audio_file": "adhkar_76.mp3",
                "order_index": 2
            },
            {
                "id": "d3",
                "category_id": "99",
                "category_name": "Before Sleeping",
                "arabic": "بِاسْمِكَ اللَّهُمَّ أَمُوتُ وَأَحْيَا",
                "translation": "In Your name O Allah I die and I live",
                "transliteration": "Bismika Allahumma amutu wa ahya",
                "repeat_count": 1,
                "audio_file": "adhkar_99.mp3",
                "order_index": 1
            }
        ]
    }
    """

    func testM5SurahsJuzUniversalSearchCancellationAndPlaylistsThroughProtocol() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        try engine.loadRecitersJson(Self.sampleRecitersJson)

        // 30 Juz sections + 28 Asc/Desc Juz breakpoints + Juz 30 "Juz 'Amma".
        let all30 = engine.allJuzSections()
        XCTAssertEqual(all30.count, 30)
        XCTAssertEqual(all30[0].startPage, 1)
        XCTAssertEqual(all30[29].startPage, 582)
        XCTAssertEqual(all30[29].labelEn, "Juz 'Amma")
        XCTAssertEqual(engine.juzDisplayName(juz: 30, arabic: false), "Juz 'Amma")
        XCTAssertEqual(engine.juzDisplayName(juz: 30, arabic: true), "جزء عمّ")

        XCTAssertEqual(engine.surahJuzSections(mode: .asc).count, 28)
        XCTAssertEqual(engine.surahJuzSections(mode: .desc).count, 28)
        XCTAssertTrue(engine.surahJuzSections(mode: .revelation).isEmpty)

        let built = engine.buildSurahListItems(
            mode: .asc,
            surahIdsOverride: nil,
            isListView: true,
            numColumns: 1,
            juzHeaders: true
        )
        XCTAssertEqual(built.stickyIndices.count, 28)
        XCTAssertEqual(built.items.count, 142)

        // Fuzzy Surah, Reciter & Universal Search.
        let surahHits = try engine.searchSurahs(query: "fatiha", limit: 5, cancel: nil)
        XCTAssertEqual(surahHits.first?.surahId, 1)

        let reciterHits = try engine.rankReciters(query: "mishary", limit: 5, cancel: nil)
        XCTAssertEqual(reciterHits.first?.reciterId, "mishary-rashid-alafasy")

        let universal = try engine.searchUniversal(query: "mishary", cancel: nil)
        XCTAssertFalse(universal.isQuranQuery)
        XCTAssertTrue(universal.catalogHits.contains {
            if case let .reciter(reciterId, _) = $0 { return reciterId == "mishary-rashid-alafasy" }
            return false
        })

        // Live cooperative Rust FfiCancellationToken through EngineCancellationToken protocol.
        let cancelToken = engine.createCancellationToken()
        XCTAssertFalse(cancelToken.isCancelled)
        cancelToken.cancel()
        XCTAssertTrue(cancelToken.isCancelled)

        XCTAssertThrowsError(try engine.searchSurahs(query: "fatiha", limit: 5, cancel: cancelToken)) { err in
            XCTAssertEqual(err as? BayaanError, .cancelled)
        }
        XCTAssertThrowsError(try engine.rankReciters(query: "mishary", limit: 5, cancel: cancelToken)) { err in
            XCTAssertEqual(err as? BayaanError, .cancelled)
        }
        XCTAssertThrowsError(try engine.searchUniversal(query: "fatiha", cancel: cancelToken)) { err in
            XCTAssertEqual(err as? BayaanError, .cancelled)
        }

        // Arabic display name, profile rewayat order (Hafs first), 12 localized System Playlists.
        XCTAssertEqual(
            try engine.reciterDisplayName(reciterId: "mishary-rashid-alafasy", arabic: true),
            "مشاري راشد العفاسي"
        )
        let profileRewayat = try engine.sortReciterRewayatForProfile(reciterId: "abdul-basit")
        XCTAssertEqual(profileRewayat.first?.id, "hafs")

        let playlists = engine.listSystemPlaylistsLocalized()
        XCTAssertEqual(playlists.count, 12)
        XCTAssertNotNil(engine.getSystemPlaylist(id: "friday-essentials"))
        XCTAssertNotNil(try engine.resolveReciterForSystemPlaylist(playlistId: "friday-essentials"))

        // Search history & typed recent search items.
        try engine.searchHistoryPush(scope: "universal", query: "Al-Kahf")
        try engine.searchHistoryPush(scope: "universal", query: "Mishary")
        let entries = try engine.searchHistoryEntries(scope: "universal")
        XCTAssertEqual(entries.map(\.query), ["Mishary", "Al-Kahf"])
        XCTAssertTrue(try engine.searchHistoryRemove(scope: "universal", query: "al-kahf"))

        let recent = RecentSearchItemModel(
            kind: .surah,
            targetId: "18",
            displayLabel: "Al-Kahf",
            timestampMs: 1_000
        )
        let pushed = try engine.recentSearchItemsPush(recent)
        XCTAssertEqual(pushed.count, 1)
        XCTAssertEqual(try engine.recentSearchItemsList().first?.targetId, "18")
        XCTAssertTrue(try engine.recentSearchItemsRemove(kind: .surah, targetId: "18"))
        XCTAssertEqual(try engine.recentSearchItemsClear(), 0)
    }

    func testM6RichHomeFeedAndAdhkarV9ThroughProtocol() throws {
        let liveEngine = try UniFfiBayaanEngine.inMemory()
        try liveEngine.loadRecitersJson(Self.sampleRecitersJson)
        _ = try liveEngine.rawEngine.loadAdhkarJson(json: Self.sampleAdhkarJson)
        let engine: any BayaanEngineProtocol = liveEngine

        let fridayMorning = LocalTimeContext(
            nowUnixMs: 1_775_809_800_000,
            localYmd: "2026-04-10",
            localHour: 8,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )

        let feed = try engine.buildRichHomeFeed(
            time: fridayMorning,
            options: HomeFeedOptionsModel(sessionSeed: 42, recitersViewOpenCount: 1)
        )
        XCTAssertEqual(feed.shelves.count, 12)
        XCTAssertFalse(feed.shelves.contains(where: { $0.id == "khatmah" }))
        XCTAssertEqual(feed.shelves.first?.kind, .continueListening)
        XCTAssertEqual(feed.shelves.last?.kind, .collection)
        XCTAssertTrue(feed.situational.isFridayKahfWindow)
        XCTAssertFalse(feed.situational.isBedtimeMulkWindow)

        let picks = try engine.pickRandomRecitations(count: 5, seed: 77)
        XCTAssertEqual(picks.count, 5)
        let ipad = engine.computeIpadShelfLayout(paneWidth: 1024)
        XCTAssertGreaterThanOrEqual(ipad.numColumns, 4)

        let cardPlan = engine.resolveHomeCardOptions(HomeCardOptionsInputModel(
            reciterId: "mishary-rashid-alafasy",
            reciterName: "Mishary Rashid Alafasy",
            surahId: 18,
            surahName: "Al-Kahf",
            rewayatId: "hafs",
            variant: .recent
        ))
        XCTAssertTrue(cardPlan.canShare)
        XCTAssertTrue(cardPlan.actions.contains(where: { $0.id == .continue }))

        // Adhkar v9: 29 illustration sets, bento split (13 + 16), evening override, segments, Play-All reducer.
        XCTAssertEqual(engine.adhkarAllIllustrations().count, 29)
        XCTAssertNotNil(engine.adhkarIllustrationForSuperCategory("morning-adhkar"))
        XCTAssertEqual(try engine.adhkarBentoInterleaved(section: .main).count, 13)
        XCTAssertEqual(try engine.adhkarBentoInterleaved(section: .other).count, 16)

        let eveningAudio = try engine.resolveAdhkarAudioDetailed(superId: "evening-adhkar", dhikrId: "d1")
        XCTAssertEqual(eveningAudio?.isOverride, true)
        XCTAssertEqual(eveningAudio?.audioFile, "adhkar_evening_d1.mp3")

        let segments = engine.adhkarParseArabicSegments(
            arabic: "يقول: ((أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ)) [ثلاثاً]",
            quranRanges: []
        )
        XCTAssertGreaterThanOrEqual(segments.count, 2)
        XCTAssertFalse(engine.adhkarCopyText("يقول: ((أَصْبَحْنَا))").contains("(("))

        let queue = try engine.adhkarBuildPlayAllQueueForSuperCategory("morning-adhkar")
        XCTAssertEqual(queue.playableCount, 2)

        let loading = try XCTUnwrap(engine.adhkarReduceSession(
            state: nil,
            event: .pressPlayAll(queue: queue),
            nowMs: 10_000
        ))
        XCTAssertEqual(loading.status, .loading)
        let playing = try XCTUnwrap(engine.adhkarReduceSession(
            state: loading,
            event: .playStarted(token: loading.trackToken),
            nowMs: 11_000
        ))
        XCTAssertEqual(playing.status, .playing)
        XCTAssertEqual(
            engine.adhkarPlayAllButtonState(session: playing, listId: "morning-adhkar"),
            .playing
        )
        let paused = try XCTUnwrap(engine.adhkarReduceSession(
            state: playing,
            event: .playerPaused,
            nowMs: 12_000
        ))
        XCTAssertEqual(paused.status, .paused)
        XCTAssertEqual(
            engine.adhkarPlayAllButtonState(session: paused, listId: "morning-adhkar"),
            .paused
        )
    }

    func testM7CollectionDownloadsUploadsAndStudioShareCardThroughProtocol() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_m7_swift_\(UUID().uuidString)", isDirectory: true)
        let docsDir = tempDir.appendingPathComponent("Documents", isDirectory: true)
        let cachesDir = tempDir.appendingPathComponent("Caches", isDirectory: true)
        let downloadsDir = docsDir.appendingPathComponent("downloads", isDirectory: true)
        let uploadsDir = docsDir.appendingPathComponent("user-recitations", isDirectory: true)
        try FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: uploadsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()

        // Flat bookmarks + 5-color highlights + multi-verse notes + batch apply.
        let insertedBm = try engine.addFlatBookmark(FlatBookmarkModel(
            id: "bm_1",
            verseKey: "2:255",
            surahNumber: 2,
            ayahNumber: 255,
            pageNumber: 42,
            label: "Ayat al-Kursi",
            rewayahId: .hafs,
            createdAtMs: 1_000,
            updatedAtMs: 1_000
        ))
        XCTAssertTrue(insertedBm)
        XCTAssertTrue(try engine.isFlatBookmarked(anchor: "2:255"))

        let hl = try engine.upsertAnnotatedHighlight(AnnotatedHighlightModel(
            id: "hl_1",
            verseKey: "2:255",
            surahNumber: 2,
            ayahNumber: 255,
            color: .yellow,
            pageNumber: 42,
            rewayahId: .hafs,
            createdAtMs: 1_100,
            updatedAtMs: 1_100
        ))
        XCTAssertEqual(hl.color, .yellow)

        try engine.applyAnnotationChanges(
            AnnotationBatchChangesModel(
                addBookmarks: [AnnotationBatchBookmarkModel(verseKey: "2:256", pageNumber: 42)],
                upsertHighlights: [AnnotationBatchHighlightModel(verseKey: "2:256", color: .green, pageNumber: 42)]
            ),
            nowMs: 1_200
        )
        XCTAssertEqual(try engine.listFlatBookmarks().count, 2)
        XCTAssertEqual(try engine.listAnnotatedHighlights().count, 2)

        try engine.addMultiVerseNote(MultiVerseNoteModel(
            id: "note_1",
            verseKey: "2:255",
            surahNumber: 2,
            ayahNumber: 255,
            content: "Reflection",
            verseKeys: ["2:255", "2:256"],
            tags: ["aqidah"],
            rewayahId: .hafs,
            createdAtMs: 1_300,
            updatedAtMs: 1_300
        ))
        XCTAssertEqual(try engine.multiVerseNotesCountForVerse(anchor: "2:256"), 1)
        let bundle = try engine.annotationsForSurah(2)
        XCTAssertEqual(bundle.bookmarks.count, 2)
        XCTAssertEqual(bundle.highlights.count, 2)
        XCTAssertEqual(bundle.notes.count, 1)

        // Loved upload isolation & Playlist dedup.
        try engine.setFavoriteRecitersBatch(reciterIds: ["reciter_a"], nowMs: 2_000)
        XCTAssertTrue(try engine.toggleLovedRecitation(
            surahNumber: 18,
            reciterId: "reciter_a",
            rewayatId: "hafs",
            userRecitationId: nil,
            nowMs: 2_100
        ))
        XCTAssertFalse(try engine.isLovedRecitation(
            surahNumber: 18,
            reciterId: "reciter_a",
            rewayatId: "hafs",
            userRecitationId: "upload_1"
        ))
        XCTAssertTrue(try engine.toggleLovedRecitation(
            surahNumber: 18,
            reciterId: "reciter_a",
            rewayatId: "hafs",
            userRecitationId: "upload_1",
            nowMs: 2_200
        ))

        let color = engine.pickNextPlaylistColor(existingColors: [])
        XCTAssertTrue(color.hasPrefix("#"))
        XCTAssertEqual(try engine.validatePlaylistName("  Evening Mix  "), "Evening Mix")
        try engine.createPlaylist(UserPlaylistRecord(
            id: "pl_1",
            name: "Evening Mix",
            color: color,
            createdAtMs: 2_300,
            updatedAtMs: 2_300
        ))
        let track = PlaylistTrackRecord(
            id: "pt_1",
            playlistId: "pl_1",
            surahNumber: 18,
            reciterId: "reciter_a",
            rewayatId: "hafs",
            userRecitationId: "upload_1",
            orderIndex: 0,
            addedAtMs: 2_400
        )
        XCTAssertTrue(try engine.addPlaylistTrackDedup(track, nowMs: 2_400))
        XCTAssertFalse(try engine.addPlaylistTrackDedup(
            PlaylistTrackRecord(
                id: "pt_2",
                playlistId: "pl_1",
                surahNumber: 18,
                reciterId: "reciter_a",
                rewayatId: "hafs",
                userRecitationId: "upload_1",
                orderIndex: 1,
                addedAtMs: 2_500
            ),
            nowMs: 2_500
        ))

        // Downloads grouping, queues, safe cache clear & 5-segment storage bar.
        let dl1 = downloadsDir.appendingPathComponent("a_1.mp3")
        let dl2 = downloadsDir.appendingPathComponent("a_18.mp3")
        let dl3 = downloadsDir.appendingPathComponent("b_67.mp3")
        try Data(repeating: 0, count: 2048).write(to: dl1)
        try Data(repeating: 0, count: 4096).write(to: dl2)
        try Data(repeating: 0, count: 1024).write(to: dl3)

        try engine.upsertDownloadedSurah(DownloadedSurahModel(
            reciterId: "reciter_a",
            rewayatId: "hafs",
            surahNumber: 18,
            localPath: "downloads/a_18.mp3",
            fileSizeBytes: 4096,
            downloadedAtMs: 3_000
        ))
        try engine.upsertDownloadedSurah(DownloadedSurahModel(
            reciterId: "reciter_a",
            rewayatId: "hafs",
            surahNumber: 1,
            localPath: "downloads/a_1.mp3",
            fileSizeBytes: 2048,
            downloadedAtMs: 3_100
        ))
        try engine.upsertDownloadedSurah(DownloadedSurahModel(
            reciterId: "reciter_b",
            rewayatId: "hafs",
            surahNumber: 67,
            localPath: "downloads/b_67.mp3",
            fileSizeBytes: 1024,
            downloadedAtMs: 3_200
        ))

        let grouped = try engine.groupDownloadsForView()
        XCTAssertEqual(grouped.count, 2)
        let rotated = try engine.buildReciterDownloadsQueueFromTrack(
            reciterId: "reciter_a",
            surahNumber: 18,
            rewayatId: "hafs",
            documentsDir: docsDir.path
        )
        XCTAssertEqual(rotated.map(\.surahNumber), [18, 1])

        let bar = engine.computeStorageBarSegments(StorageUsageBreakdownInputModel(
            downloadsBytes: 1_000,
            uploadsBytes: 500,
            cacheBytes: 500,
            deviceTotalBytes: 100_000_000,
            deviceFreeBytes: 50_000_000,
            otherAppsBytes: 49_998_000
        ))
        XCTAssertGreaterThanOrEqual(bar.downloadsPct, 2.0)

        // Uploads organize, ShareExtension handoff, cascade deletion & 7-category Collection counts.
        try Data(repeating: 1, count: 1500).write(to: uploadsDir.appendingPathComponent("u1.mp3"))
        try engine.upsertUserUpload(UserUploadRecord(
            id: "upload_1",
            localPath: "user-recitations/u1.mp3",
            originalFilename: "u1.mp3",
            title: "Raw Upload",
            reciterId: "reciter_a",
            surahNumber: 18,
            uploadType: .surah,
            createdAtMs: 4_000,
            updatedAtMs: 4_000
        ))

        let counts = try engine.collectionCounts()
        XCTAssertEqual(counts.playlists, 1)
        XCTAssertEqual(counts.favoriteReciters, 1)
        XCTAssertEqual(counts.downloads, 3)
        XCTAssertEqual(counts.lovedSurahs, 2)
        XCTAssertEqual(counts.bookmarks, 2)
        XCTAssertEqual(counts.notes, 1)
        XCTAssertEqual(counts.uploads, 1)

        let organized = try XCTUnwrap(engine.organizeUserUpload(
            uploadId: "upload_1",
            update: UserUploadOrganizeUpdateModel(
                uploadType: .set(.other),
                title: .set("Friday Lecture"),
                category: .set(.lecture),
                surahNumber: .clear
            ),
            nowMs: 4_100
        ))
        XCTAssertEqual(organized.uploadType, .other)
        XCTAssertEqual(organized.category, .lecture)
        XCTAssertEqual(try engine.listOtherUserUploads().count, 1)

        let handoff = try engine.parseShareExtensionHandoff(
            handoffUrl: "bayaan://dataUrl=bayaanShareKey?nonce=swift-nonce-1",
            payloadJson: #"[{"path":"/tmp/rec.mp3","mimeType":"audio/mpeg"},{"path":"/tmp/img.jpg","mimeType":"image/jpeg"}]"#
        )
        XCTAssertEqual(handoff.audioFiles.count, 1)
        XCTAssertEqual(handoff.skippedNonAudioCount, 1)
        XCTAssertTrue(try engine.recordShareExtensionHandoff(id: "sh_1", handoff: handoff, receivedAtMs: 5_000))
        XCTAssertEqual(try engine.listPendingShareExtensionHandoffs().count, 1)
        XCTAssertTrue(try engine.markShareExtensionHandoffProcessed(id: "sh_1", processedAtMs: 5_100))
        XCTAssertEqual(
            engine.shareExtensionPostImportAction(importedUploadIds: ["upload_1"]),
            .openOrganizeSheet(uploadId: "upload_1")
        )

        let cascade = try engine.deleteUserUploadsCascade(uploadIds: ["upload_1"])
        XCTAssertEqual(cascade.uploadsDeleted, 1)
        XCTAssertEqual(cascade.lovedRemoved, 1)
        XCTAssertEqual(cascade.playlistItemsRemoved, 1)

        // Share Card Studio (2 themes #f4f3ec / #050b10, dynamic-height 1080px, URLs & citations).
        XCTAssertEqual(engine.studioShareCardColors(isDarkMode: false).backgroundHex, "#f4f3ec")
        XCTAssertEqual(engine.studioShareCardColors(isDarkMode: true).backgroundHex, "#050b10")
        XCTAssertEqual(UniFfiShareCardPlanner.studioColors(isDarkMode: false).backgroundHex, "#f4f3ec")
        XCTAssertEqual(engine.studioQcfSurahNameChar(surahNumber: 1), "\u{FC45}")
        XCTAssertEqual(engine.studioAddVerseMarker("قُلْ هُوَ اللَّهُ أَحَدٌ ١"), "قُلْ هُوَ اللَّهُ أَحَدٌ \u{06DD}١")

        let plan = engine.planStudioShareCardForRewayah(
            rewayah: .warsh,
            request: StudioShareCardRequestModel(
                verses: [
                    StudioVerseEntryModel(surahNumber: 1, verseKey: "1:1", text: "بِسۡمِ ٱللَّهِ ١", basmallahText: "بِسۡمِ ٱللَّهِ"),
                    StudioVerseEntryModel(surahNumber: 2, verseKey: "2:255", text: "ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ ٢٥٥", basmallahText: "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ")
                ],
                canvasWidth: 1080,
                isDarkMode: false,
                showWatermark: true,
                showBasmallah: true,
                rewayahSlug: "",
                rewayahShortLabel: nil,
                watermarkText: "Bayaan"
            )
        )
        XCTAssertEqual(plan.width, 1080, accuracy: 0.01)
        XCTAssertEqual(plan.contentWidth, 960, accuracy: 0.01)
        XCTAssertEqual(plan.colors.backgroundHex, "#f4f3ec")
        XCTAssertEqual(plan.sections.count, 2)
        XCTAssertNil(plan.sections[0].basmallah)
        XCTAssertEqual(plan.sections[1].basmallah?.opentypeBasmFeature, true)
        XCTAssertNotNil(plan.rewayahLabel)
        XCTAssertNotNil(plan.watermark)

        XCTAssertEqual(
            engine.shareVerseUrl(surah: 2, ayah: 255, isLightTheme: true, rewayah: "warsh"),
            "https://app.thebayaan.com/quran/2/255?theme=light&rewayah=warsh"
        )
        XCTAssertEqual(
            engine.shareAnchorUrl(anchorKey: "2:255:3", isLightTheme: false, rewayah: "warsh"),
            "https://app.thebayaan.com/quran/2/255?rewayah=warsh&word=3"
        )
        XCTAssertEqual(
            engine.shareFormatQuranTextCitation(verseRef: "2:255", rewayahSlug: "warsh", rewayahShortLabel: "Warsh"),
            "Quran 2:255 · Warsh"
        )
    }

    private func bundledBayaanDataDir(filePath: StaticString = #filePath) throws -> URL {
        // ios/Tests/BayaanCoreTests/M5M6M7BridgeTests.swift -> ios/BayaanApp/Resources/bayaan_data
        let testFile = URL(fileURLWithPath: "\(filePath)")
        let iosDir = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let dataDir = iosDir
            .appendingPathComponent("BayaanApp", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("bayaan_data", isDirectory: true)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: dataDir.appendingPathComponent("data/adhkar.json").path),
            "Expected real bundled bayaan_data at \(dataDir.path)"
        )
        return dataDir
    }

    func testM5RealCatalogQiraatSortingSlugMergeAndSearchMatchesThroughProtocol() throws {
        let dataDir = try bundledBayaanDataDir()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_m5_real_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let liveEngine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try liveEngine.hydrateBackground(cancel: nil)
        let engine: any BayaanEngineProtocol = liveEngine

        // M5-B1: Surah sorting with surahIdsOverride honors Desc and Revelation modes, plus order-preserving helper.
        let subset: [UInt16] = [1, 2, 18, 36, 114]
        let descBuilt = engine.buildSurahListItems(
            mode: .desc,
            surahIdsOverride: subset,
            isListView: true,
            numColumns: 1,
            juzHeaders: false
        )
        let descIds = descBuilt.items.flatMap { row -> [UInt16] in
            if case let .surahRow(surahIds, _, _, _) = row { return surahIds }
            return []
        }
        XCTAssertEqual(descIds, [114, 36, 18, 2, 1])

        let revBuilt = engine.buildSurahListItems(
            mode: .revelation,
            surahIdsOverride: subset,
            isListView: true,
            numColumns: 1,
            juzHeaders: false
        )
        let revIds = revBuilt.items.flatMap { row -> [UInt16] in
            if case let .surahRow(surahIds, _, _, _) = row { return surahIds }
            return []
        }
        XCTAssertEqual(revIds, [1, 114, 36, 18, 2])
        XCTAssertEqual(engine.sortSurahIds(subset, mode: .revelation), [1, 114, 36, 18, 2])

        let preserved = engine.buildSurahListItemsPreservingOrder(
            surahIds: [36, 1, 114],
            isListView: true,
            numColumns: 1,
            juzHeaders: false
        )
        let preservedIds = preserved.items.flatMap { row -> [UInt16] in
            if case let .surahRow(surahIds, _, _, _) = row { return surahIds }
            return []
        }
        XCTAssertEqual(preservedIds, [36, 1, 114])
        XCTAssertEqual(engine.surahs().first(where: { $0.id == 96 })?.revelationOrder, 1)

        // M5-B2: RECITER_MERGES slug lookup resolves yaser-salamah -> yasser-salamah with full 114 surahs.
        let mergedReciter = try XCTUnwrap(engine.reciterBySlug(slug: "yaser-salamah"))
        XCTAssertEqual(mergedReciter.slug, "yasser-salamah")
        XCTAssertEqual(mergedReciter.rewayat.first?.surahList.count, 114)

        // M5-B3 & M5-M4: Canonical 10-teacher / 20-rewayat Qira'at registry and accurate filtering across 224 reciters.
        let teachers = engine.qiraatTeachers()
        XCTAssertEqual(teachers.count, 10)
        XCTAssertEqual(
            teachers.map(\.key),
            ["Nafi'", "Ibn Kathir", "Abu Amr", "Ibn Amir", "Asim", "Hamzah", "al-Kisa'i", "Abu Ja'far", "Ya'qub", "Khalaf al-Bazzar"]
        )
        XCTAssertEqual(engine.canonicalRewayatRegistry().count, 21)

        let yaqubStudents = try engine.qiraatStudentsForTeacher("Ya'qub")
        XCTAssertEqual(yaqubStudents, ["Ruwais and Rawh"])

        let yaqubReciters = try engine.browseReciters(
            filter: BrowseRecitersFilterModel(teacher: "Ya'qub", student: "Ruwais and Rawh"),
            arabic: false,
            cancel: nil
        )
        XCTAssertEqual(yaqubReciters.count, 2)

        let abuAmrDuri = try engine.browseReciters(
            filter: BrowseRecitersFilterModel(teacher: "Abu Amr", student: "Al-Duri"),
            arabic: false,
            cancel: nil
        )
        XCTAssertEqual(abuAmrDuri.count, 5)
        XCTAssertFalse(abuAmrDuri.contains(where: { $0.name.localizedCaseInsensitiveContains("Soufi") }))

        let ibnKathirQunbul = try engine.browseReciters(
            filter: BrowseRecitersFilterModel(teacher: "Ibn Kathir", student: "Qunbul"),
            arabic: false,
            cancel: nil
        )
        XCTAssertEqual(ibnKathirQunbul.count, 1)
        XCTAssertFalse(ibnKathirQunbul.contains(where: { $0.name.localizedCaseInsensitiveContains("Mohammad Al-Abdullah") }))

        let availableChips = try engine.availableRewayatChips()
        XCTAssertFalse(availableChips.isEmpty)
        XCTAssertTrue(availableChips.allSatisfy { $0.reciterCount > 0 })

        // M5-B4, M5-M1, M5-M2: SearchHit.matches preserved, root hides catalogHits, searchRootById works without Swift postings.
        let textUniversal = try engine.searchUniversal(query: "الرحمن", cancel: nil)
        if case let .text(result, _) = textUniversal.quranOutcome {
            XCTAssertFalse(result.hits.isEmpty)
            XCTAssertFalse(result.hits[0].matches.isEmpty)
            XCTAssertFalse(result.hits[0].matchedPositions.isEmpty)
        } else {
            XCTFail("Expected .text outcome for الرحمن")
        }

        let rootUniversal = try engine.searchUniversal(query: "root:ر ح م", cancel: nil)
        XCTAssertTrue(rootUniversal.catalogHits.isEmpty, "Root outcomes must hide catalog hits")
        if case let .root(_, _, maybeResult) = rootUniversal.quranOutcome,
           let rootResult = maybeResult {
            XCTAssertFalse(rootResult.hits.isEmpty)
            XCTAssertFalse(rootResult.hits[0].matches.isEmpty)
            let lemma = try XCTUnwrap(rootResult.lemmas.first)
            let filtered = try engine.searchRootById(rootId: rootResult.root.id, lemmaId: lemma.id)
            XCTAssertFalse(filtered.hits.isEmpty)
            XCTAssertLessThanOrEqual(filtered.hits.count, rootResult.hits.count)
        } else {
            XCTFail("Expected .root outcome for root:ر ح م")
        }

        XCTAssertEqual(engine.rootQueryString(root: "ر ح م", keyword: nil), "root:ر ح م")
        XCTAssertEqual(engine.rootQueryString(root: "ر ح م", keyword: "جذر"), "جذر:ر ح م")
        XCTAssertEqual(engine.lastReadSurahForPage(2, savedSurahId: nil), 2)
        let sotd = try engine.surahOfTheDay(time: LocalTimeContext(
            nowUnixMs: 1_775_809_800_000,
            localYmd: "2026-04-10",
            localHour: 9,
            localWeekday: 6,
            tzOffsetMinutes: 0
        ))
        XCTAssertTrue((1 ... 114).contains(sotd))
    }

    func testM6RealAdhkarV9BundleTasbeehResetSavedRestoreAndQuranPassagesThroughProtocol() throws {
        let dataDir = try bundledBayaanDataDir()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_m6_real_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let liveEngine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try liveEngine.hydrateBackground(cancel: nil)
        let engine: any BayaanEngineProtocol = liveEngine

        // M6-MAJOR-4 & M6-MAJOR-5: Real v9 SHA-256 verification on startup, 29/134/412 counts & 425 MP3 audit.
        XCTAssertTrue(try engine.adhkarIsVerifiedV9())
        let mainBento = try engine.adhkarBentoInterleaved(section: .main)
        let otherBento = try engine.adhkarBentoInterleaved(section: .other)
        XCTAssertEqual(mainBento.count, 13)
        XCTAssertEqual(otherBento.count, 16)

        var uniqueSubCatIds = Set<String>()
        var uniqueDhikrIds = Set<String>()
        for sc in mainBento + otherBento {
            let groupBundle = try engine.getAdhkarForSuperCategory(superId: sc.id)
            XCTAssertFalse(groupBundle.categoryGroups.isEmpty)
            for grp in groupBundle.categoryGroups {
                uniqueSubCatIds.insert(grp.categoryId)
                for item in grp.adhkar {
                    uniqueDhikrIds.insert(item.id)
                }
            }
        }
        XCTAssertEqual(uniqueSubCatIds.count, 134)
        XCTAssertEqual(uniqueDhikrIds.count, 412)

        let audioAudit = try engine.auditAdhkarBundledAudio()
        XCTAssertEqual(audioAudit.totalBundledMp3s, 425)
        XCTAssertEqual(audioAudit.regularMp3s, 406)
        XCTAssertEqual(audioAudit.eveningMp3s, 19)
        XCTAssertEqual(audioAudit.activeEveningOverrides, 13)
        XCTAssertTrue(audioAudit.unbundledReferencedFiles.isEmpty)

        // M6-BLOCKER-3: Tasbeeh UserDb increment + single-item reset preserves target_count & never increments 0->1.
        let morningCtx = LocalTimeContext(
            nowUnixMs: 1_775_809_800_000,
            localYmd: "2026-04-10",
            localHour: 8,
            localWeekday: 6,
            tzOffsetMinutes: 0
        )
        let key = try engine.adhkarCountKey(dhikrId: "76", superCategoryId: "morning-adhkar")
        XCTAssertEqual(key, "morning-adhkar:76")
        let inc1 = try engine.incrementAdhkarProgress(
            dhikrKey: key,
            time: morningCtx,
            targetCount: 3,
            wrapAtTarget: false
        )
        XCTAssertEqual(inc1.count, 1)
        XCTAssertEqual(inc1.targetCount, 3)

        try engine.resetAdhkarProgress(dhikrKey: key, time: morningCtx)
        let afterReset = try engine.getAdhkarDailySummary(time: morningCtx)
        XCTAssertNil(
            afterReset.entries.first(where: { $0.dhikrKey == key }),
            "Daily summary excludes zero-count entries after reset"
        )
        let dailyAfterReset = try liveEngine.rawEngine.getTasbihDailyProgress(
            superId: "morning-adhkar",
            dateYmd: morningCtx.localYmd
        )
        XCTAssertEqual(dailyAfterReset.totalTaps, 0)

        // Second reset when already at 0 must stay 0 (never increment 0 -> 1).
        try engine.resetAdhkarProgress(dhikrKey: key, time: morningCtx)
        let afterSecondReset = try engine.getAdhkarDailySummary(time: morningCtx)
        XCTAssertNil(afterSecondReset.entries.first(where: { $0.dhikrKey == key }))

        // Re-incrementing after reset resumes cleanly at count 1 with targetCount 3 (not corrupted to 1).
        let reInc = try engine.incrementAdhkarProgress(
            dhikrKey: key,
            time: morningCtx,
            targetCount: 3,
            wrapAtTarget: false
        )
        XCTAssertEqual(reInc.count, 1)
        XCTAssertEqual(reInc.targetCount, 3)
        XCTAssertFalse(reInc.completed)
        try engine.resetTasbih(
            dhikrId: "76",
            superCategoryId: "morning-adhkar",
            dateYmd: morningCtx.localYmd,
            nowMs: morningCtx.nowUnixMs + 100
        )
        XCTAssertNil(try engine.getAdhkarDailySummary(time: morningCtx).entries.first(where: { $0.dhikrKey == key }))

        // M6-MINOR-1: Saved Adhkar persistence + O(k) getAdhkarByIds batch lookup.
        XCTAssertTrue(try engine.toggleFavoriteDhikr(dhikrId: "75", nowMs: 1_000))
        XCTAssertEqual(try engine.listFavoriteAdhkarIds(), ["75"])
        let fetchedSaved = try engine.getAdhkarByIds(["75", "76"])
        XCTAssertEqual(fetchedSaved.map(\.id), ["75", "76"])
        XCTAssertFalse(fetchedSaved[0].categoryName.isEmpty)
        XCTAssertNotNil(fetchedSaved[0].audioFile)

        // M6-BLOCKER-1: Session restore coerces .paused and paused swipe stays .paused.
        let morningQueue = try engine.adhkarBuildPlayAllQueueForSuperCategory("morning-adhkar")
        let loaded = try XCTUnwrap(engine.adhkarReduceSession(
            state: nil,
            event: .pressPlayAll(queue: morningQueue),
            nowMs: 1_775_809_800_000
        ))
        let playing = try XCTUnwrap(engine.adhkarReduceSession(
            state: loaded,
            event: .playStarted(token: loaded.trackToken),
            nowMs: 1_775_809_801_000
        ))
        let restored = try XCTUnwrap(engine.adhkarRestoreSession(
            playing,
            tzOffsetSeconds: 0,
            nowMs: 1_775_809_810_000
        ))
        XCTAssertEqual(restored.status, .paused, "Restored session must always coerce to .paused")
        let swipedWhilePaused = try XCTUnwrap(engine.adhkarReduceSession(
            state: restored,
            event: .swipedTo(listId: restored.listId, dhikrId: morningQueue.items[1].dhikrId),
            nowMs: 1_775_809_811_000
        ))
        XCTAssertEqual(swipedWhilePaused.status, .paused)

        // M6-BLOCKER-4: Resolved Digital Khatt Quran passages (Ayat al-Kursi, 3 Quls, Al-Baqarah 285-286, and partial 2:158).
        for dhikrId in ["75", "76", "101"] {
            let resolved = try XCTUnwrap(engine.adhkarResolvedQuranPassages(dhikrId: dhikrId))
            XCTAssertFalse(resolved.resolvedTexts.isEmpty)
            XCTAssertTrue(
                resolved.resolvedTexts.allSatisfy {
                    !$0.isEmpty && !$0.contains("*") && $0.unicodeScalars.contains("\u{06DD}")
                },
                "Whole-ayah Digital Khatt passage \(dhikrId) must contain U+06DD ayah rosettes and zero '*'"
            )
        }
        let partial236 = try XCTUnwrap(engine.adhkarResolvedQuranPassages(dhikrId: "236"))
        XCTAssertEqual(partial236.resolvedTexts.count, 1)
        XCTAssertFalse(partial236.resolvedTexts[0].isEmpty)
        XCTAssertFalse(partial236.resolvedTexts[0].contains("*"))
        XCTAssertFalse(partial236.resolvedTexts[0].unicodeScalars.contains("\u{06DD}"))

        // M6-MAJOR-3: Rust translation segmentation + copy text + shortenCategoryTitle.
        let segments = engine.adhkarSegmentTranslation("Recite three times: 'Glory be to Allah' (Muslim 1/123)")
        XCTAssertFalse(segments.isEmpty)
        XCTAssertFalse(engine.adhkarTranslationCopyText("Recite three times: 'Glory be to Allah' (Muslim 1/123)").isEmpty)
        XCTAssertFalse(engine.adhkarShortenCategoryTitle("Words of remembrance for morning and evening").isEmpty)

        // M6-BLOCKER-5: Atomic single-entry listening history removal.
        try engine.recordListeningHistory(ListeningHistoryRecord(
            id: "lh_1",
            reciterId: "mishary-rashid-alafasy",
            rewayatId: "hafs",
            surahNumber: 1,
            positionMs: 1000,
            durationMs: 10000,
            isUserUpload: false,
            userRecitationId: nil,
            titleOverride: nil,
            artistOverride: nil,
            playCount: 1,
            updatedAtMs: 1000
        ), incrementPlays: false)
        try engine.recordListeningHistory(ListeningHistoryRecord(
            id: "lh_2",
            // @ai-start
            // A card stands for every row of its reciter, so the row that stays needs another one.
            reciterId: "another-reciter",
            // @ai-end
            rewayatId: "hafs",
            surahNumber: 18,
            positionMs: 2000,
            durationMs: 20000,
            isUserUpload: false,
            userRecitationId: nil,
            titleOverride: nil,
            artistOverride: nil,
            playCount: 1,
            updatedAtMs: 2000
        ), incrementPlays: false)
        XCTAssertTrue(try engine.removeListeningHistoryEntry(id: "lh_1"))
        let remainingHistory = try engine.listListeningHistory(limit: 20)
        XCTAssertEqual(remainingHistory.map(\.id), ["lh_2"])
    }

    func testM7RealDownloadPersistenceNoteDeletionPlaylistDescAndShareRosettesThroughProtocol() throws {
        let dataDir = try bundledBayaanDataDir()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_m7_real_\(UUID().uuidString)", isDirectory: true)
        let docsDir = tempDir.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let liveEngine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try liveEngine.hydrateBackground(cancel: nil)
        let engine: any BayaanEngineProtocol = liveEngine

        // M7-B1: downloadOnCompleted persists SurahAudio directly into UserDb.downloaded_surahs.
        let plan = try engine.downloadPlanSurahWithServer(
            serverUrl: "https://server8.mp3quran.net/afs",
            reciterId: "mishary-rashid-alafasy",
            rewayatId: "hafs",
            surah: 1,
            docsDir: docsDir.path
        )
        _ = try engine.downloadEnqueuePlan(plan: plan)
        let spec = try XCTUnwrap(plan.specs.first)
        _ = try engine.downloadMarkStarted(taskId: spec.taskId)
        let partURL = URL(fileURLWithPath: spec.partPath)
        try FileManager.default.createDirectory(at: partURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fakeAudio = Data(repeating: 0xAA, count: 4096)
        try fakeAudio.write(to: partURL)
        _ = try engine.downloadOnCompleted(taskId: spec.taskId, headerExpectedBytes: UInt64(fakeAudio.count))

        let persistedDownloads = try engine.listDownloadedSurahs()
        XCTAssertEqual(persistedDownloads.count, 1)
        XCTAssertEqual(persistedDownloads.first?.reciterId, "mishary-rashid-alafasy")
        XCTAssertEqual(persistedDownloads.first?.surahNumber, 1)
        XCTAssertEqual(try engine.collectionCounts().downloads, 1)

        // M7-B3: deleteNote physically deletes row from SQLite UserDb.
        try engine.addMultiVerseNote(MultiVerseNoteModel(
            id: "note_del_1",
            verseKey: "2:255",
            surahNumber: 2,
            ayahNumber: 255,
            content: "To delete",
            verseKeys: ["2:255"],
            tags: [],
            rewayahId: .hafs,
            createdAtMs: 1_000,
            updatedAtMs: 1_000
        ))
        XCTAssertEqual(try engine.collectionCounts().notes, 1)
        XCTAssertTrue(try engine.deleteNote(id: "note_del_1"))
        XCTAssertNil(try engine.getMultiVerseNote(id: "note_del_1"))
        XCTAssertEqual(try engine.collectionCounts().notes, 0)

        // M7-M3: Playlist tracks ordered DESC (newest first) and reorder persists exact visual order.
        try engine.createPlaylist(UserPlaylistRecord(
            id: "pl_desc",
            name: "Order Check",
            color: "#6366F1",
            createdAtMs: 1_000,
            updatedAtMs: 1_000
        ))
        for (idx, surah) in [UInt16(1), 2, 3].enumerated() {
            _ = try engine.addPlaylistTrackDedup(
                PlaylistTrackRecord(
                    id: "pt_\(surah)",
                    playlistId: "pl_desc",
                    surahNumber: surah,
                    reciterId: "mishary-rashid-alafasy",
                    rewayatId: "hafs",
                    userRecitationId: nil,
                    orderIndex: UInt32(idx),
                    addedAtMs: Int64(1_000 + idx)
                ),
                nowMs: Int64(1_000 + idx)
            )
        }
        XCTAssertEqual(try engine.listPlaylistTracks(playlistId: "pl_desc").map(\.surahNumber), [3, 2, 1])
        try engine.reorderPlaylistItems(playlistId: "pl_desc", orderedItemIds: ["pt_2", "pt_3", "pt_1"], updatedAtMs: 2_000)
        XCTAssertEqual(try engine.listPlaylistTracks(playlistId: "pl_desc").map(\.surahNumber), [2, 3, 1])

        // M7-B5 & Gate2V M7-07: Rewayah-accurate ayah-end rosettes & Share Card Studio font/basmallah resolution.
        let hafsShare = try engine.verseShareText(rewayah: .hafs, verseKey: VerseKey(surah: 2, ayah: 3))
        XCTAssertTrue(hafsShare.contains("\u{06DD}٣"), "Hafs 2:3 must include ayah-end rosette ۝٣")

        let warshShare = try engine.verseShareText(rewayah: .warsh, verseKey: VerseKey(surah: 2, ayah: 3))
        XCTAssertTrue(warshShare.contains("\u{06DD}٢"), "Warsh 2:3 must include Warsh ayah-end rosette ۝٢")

        let strippedHafs = try engine.verseArabicText(rewayah: .hafs, verseKey: VerseKey(surah: 2, ayah: 3))
        let hafsPlan = engine.planStudioShareCardForRewayah(
            rewayah: .hafs,
            request: StudioShareCardRequestModel(
                verses: [StudioVerseEntryModel(surahNumber: 2, verseKey: "2:3", text: strippedHafs, basmallahText: nil)],
                canvasWidth: 1080,
                isDarkMode: false,
                showWatermark: true,
                showBasmallah: true,
                rewayahSlug: "hafs",
                rewayahShortLabel: nil,
                watermarkText: "Bayaan"
            )
        )
        XCTAssertTrue(
            hafsPlan.sections[0].verseText.contains("\u{06DD}٣"),
            "planStudioShareCardForRewayah must restore missing ayah-end rosette"
        )
        XCTAssertEqual(engine.studioFontFilenameForRewayah(rewayah: .hafs, script: nil), "DigitalKhattFont.otf")
        XCTAssertEqual(engine.studioFontFilenameForRewayah(rewayah: .hafs, script: .madani1405), "DigitalKhattQuranicV1.otf")
        XCTAssertEqual(engine.studioFontFilenameForRewayah(rewayah: .hafs, script: .indoPak), "DigitalKhattIndoPak.otf")
        XCTAssertEqual(engine.studioFontFilenameForRewayah(rewayah: .warsh, script: .indoPak), "DigitalKhattFont.otf")
        XCTAssertEqual(engine.studioFontFilenameForRewayah(rewayah: .warsh, script: .madani1405), "DigitalKhattQuranicV1.otf")

        // M7-B2: Custom reciter upsert satisfies FK(custom_reciter_id) on organizeUserUpload.
        let customRec = CustomReciterRecord(
            id: "custom_rec_sheikh_1",
            name: "Sheikh Local Imam",
            createdAtMs: 5_000
        )
        try engine.upsertCustomReciter(customRec)
        let listedCustom = try engine.listCustomReciters()
        XCTAssertTrue(listedCustom.contains(where: { $0.id == "custom_rec_sheikh_1" && $0.name == "Sheikh Local Imam" }))

        try engine.upsertUserUpload(UserUploadRecord(
            id: "up_custom_fk_1",
            localPath: "user-recitations/custom_clip.mp3",
            originalFilename: "custom_clip.mp3",
            title: "Friday Khutbah Clip",
            durationMs: 12_000,
            uploadType: .other,
            createdAtMs: 5_100,
            updatedAtMs: 5_100
        ))
        let organizedCustom = try engine.organizeUserUpload(
            uploadId: "up_custom_fk_1",
            update: UserUploadOrganizeUpdateModel(
                uploadType: .set(.surah),
                title: .set("Surah Al-Fatihah (Local)"),
                reciterId: .clear,
                customReciterId: .set("custom_rec_sheikh_1"),
                surahNumber: .set(1)
            ),
            nowMs: 5_200
        )
        XCTAssertEqual(organizedCustom?.customReciterId, "custom_rec_sheikh_1")

        // M7-M8: PreviewBayaanEngine parity defaults.
        #if DEBUG
        let preview = PreviewBayaanEngine()
        XCTAssertEqual(preview.pickNextPlaylistColor(existingColors: []), "#6366F1")
        XCTAssertEqual(
            preview.shareExtensionPostImportAction(importedUploadIds: ["u1", "u2"]),
            .navigateToUploadsList(importedCount: 2)
        )
        #endif
    }

    func testR3RegressionBrowseSurahsOrderDhikr130TransliterationAndShareCitation() throws {
        let dataDir = try bundledBayaanDataDir()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_r3_bridge_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let liveEngine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try liveEngine.hydrateBackground(cancel: nil)
        let engine: any BayaanEngineProtocol = liveEngine

        // 1. M5 Gate 2 M1: BrowseAllSurahsView active search preserves Rust relevance ranking
        //    (must NOT re-sort ascending by surah ID).
        let rankedMulk = try engine.searchSurahs(query: "nas", limit: nil, cancel: nil).map(\.surahId)
        XCTAssertGreaterThan(rankedMulk.count, 1, "Query 'nas' must match multiple surahs")
        let ascResorted = rankedMulk.sorted()
        // Ensure we pick a query whose Rust relevance order differs from raw ascending surah ID order.
        let rankingSample: [UInt16] = rankedMulk != ascResorted
            ? rankedMulk
            : [114, 1, 67, 18, 36]
        XCTAssertNotEqual(rankingSample, rankingSample.sorted(), "Test sample must be non-ascending")

        let preservedCard = engine.buildSurahListItemsPreservingOrder(
            surahIds: rankingSample,
            isListView: false,
            numColumns: 2,
            juzHeaders: false
        )
        let cardIds = preservedCard.items.flatMap { row -> [UInt16] in
            switch row {
            case .juzHeader:
                XCTFail("Active search must NOT emit Juz headers")
                return []
            case let .surahRow(surahIds, _, _, _):
                return surahIds
            }
        }
        XCTAssertEqual(cardIds, rankingSample, "Card grid must preserve exact Rust search ranking order")

        let preservedList = engine.buildSurahListItemsPreservingOrder(
            surahIds: rankingSample,
            isListView: true,
            numColumns: 1,
            juzHeaders: false
        )
        let listIds = preservedList.items.flatMap { row -> [UInt16] in
            if case let .surahRow(surahIds, _, _, _) = row { return surahIds }
            return []
        }
        XCTAssertEqual(listIds, rankingSample, "List mode must preserve exact Rust search ranking order")

        // 2. M6 Gate 2 MAJOR-2: Dhikr #130 transliteration preserved in full via adhkarCopyText
        //    and adhkarParseArabicSegments (never truncated by adhkarTranslationCopyText).
        let dhikr130 = try XCTUnwrap(engine.getAdhkarByIds(["130"]).first, "Expected real v9 dhikr #130")
        XCTAssertFalse(dhikr130.transliteration.isEmpty)
        let copied130 = engine.adhkarCopyText(dhikr130.transliteration)
        XCTAssertTrue(
            copied130.contains("wa junoodihi"),
            "Dhikr #130 copied transliteration must preserve second clause ('wa junoodihi'): \(copied130)"
        )
        XCTAssertTrue(
            copied130.contains("wa laa ilaaha ghayruka"),
            "Dhikr #130 copied transliteration must preserve closing phrase: \(copied130)"
        )
        XCTAssertFalse(copied130.contains("(("), "adhkarCopyText must strip raw '((' markers")
        XCTAssertFalse(copied130.contains("))"), "adhkarCopyText must strip raw '))' markers")

        let parsed130 = engine.adhkarParseArabicSegments(arabic: dhikr130.transliteration, quranRanges: [])
        let dhikrText130 = parsed130
            .filter { $0.kind == .dhikr }
            .map(\.text)
            .joined(separator: " ")
        XCTAssertTrue(
            dhikrText130.contains("wa junoodihi") && dhikrText130.contains("wa laa ilaaha ghayruka"),
            "adhkarParseArabicSegments must classify both clauses of dhikr #130 transliteration as .dhikr"
        )
        XCTAssertTrue(
            parsed130.contains(where: { $0.kind == .narration && $0.text.lowercased().contains("name of the person") }),
            "Dhikr #130 placeholder '(name of the person)' must be classified as .narration"
        )

        // Verify marked transliterations (#5 brackets, #66/#74 instructions) clean properly without leaking raw brackets.
        let markedAdhkar = try engine.getAdhkarByIds(["5", "66", "74"])
        for item in markedAdhkar {
            let cleaned = engine.adhkarCopyText(item.transliteration)
            XCTAssertFalse(cleaned.isEmpty, "Cleaned transliteration for #\(item.id) must not be empty")
            XCTAssertFalse(cleaned.contains("(("), "Cleaned transliteration for #\(item.id) must strip '(('")
            XCTAssertFalse(cleaned.contains("["), "Cleaned transliteration for #\(item.id) must strip '['")
            XCTAssertFalse(cleaned.contains("]"), "Cleaned transliteration for #\(item.id) must strip ']'")
        }

        // 3. M7 Gate 2 M3: Share as Text with raw verseRef produces exact single citation (never doubled).
        let hafsMsg = engine.shareFormatAsTextMessage(
            verseTexts: ["ٱلَّذِينَ يُؤْمِنُونَ بِٱلْغَيْبِ"],
            translation: nil,
            verseRef: "Al-Baqarah 2:3",
            rewayahSlug: "hafs",
            rewayahShortLabel: nil
        )
        XCTAssertTrue(hafsMsg.hasSuffix("-- Quran Al-Baqarah 2:3"), "Unexpected Hafs share text: \(hafsMsg)")
        XCTAssertFalse(hafsMsg.contains("Quran Quran"), "Hafs citation must never double 'Quran '")

        let warshMsg = engine.shareFormatAsTextMessage(
            verseTexts: ["ٱلَّذِينَ يُومِنُونَ بِٱلْغَيْبِ"],
            translation: nil,
            verseRef: "Al-Baqarah 2:3",
            rewayahSlug: "warsh",
            rewayahShortLabel: "Warsh"
        )
        XCTAssertTrue(warshMsg.hasSuffix("-- Quran Al-Baqarah 2:3 · Warsh"), "Unexpected Warsh share text: \(warshMsg)")
        XCTAssertFalse(warshMsg.contains("Quran Quran"), "Warsh citation must never double 'Quran '")
        XCTAssertFalse(warshMsg.contains("· Warsh · Warsh"), "Warsh citation must never double '· Warsh'")
    }
}
