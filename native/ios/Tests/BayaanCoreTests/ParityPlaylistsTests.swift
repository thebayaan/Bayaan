// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import SQLite3
import XCTest

final class ParityPlaylistsTests: XCTestCase {
    private func openEngine(filePath: StaticString = #filePath) throws -> (UniFfiBayaanEngine, URL) {
        let dataDir = URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_playlists_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return (engine, tempDir)
    }

    /// Makes every later read and write of `table` throw.
    private func dropTable(_ table: String, in tempDir: URL) {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(tempDir.appendingPathComponent("user.db").path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, "DROP TABLE \(table)", nil, nil, nil), SQLITE_OK)
    }

    /// Records a share as the app does after reading the share extension's mailbox.
    private func recordShare(_ names: [String?], engine: UniFfiBayaanEngine, tempDir: URL) throws {
        let files = try names.map { name in
            let staged = tempDir.appendingPathComponent("\(UUID().uuidString).m4a")
            try Data([0, 1, 2]).write(to: staged)
            return ShareExtensionMediaFileModel(path: staged.path, mimeType: "audio/mp4", fileName: name)
        }
        let id = UUID().uuidString
        let handoff = ShareExtensionHandoffModel(
            appGroupId: "group.com.bayaan.app",
            defaultsKey: "bayaanShareKey",
            nonce: id,
            redirectType: "media",
            audioFiles: files,
            skippedNonAudioCount: 0
        )
        XCTAssertTrue(try engine.recordShareExtensionHandoff(id: id, handoff: handoff, receivedAtMs: 1_000))
    }

    private func track(surah: UInt16) -> PlaylistTrackItem {
        PlaylistTrackItem(
            surahId: surah,
            surahName: "Test",
            reciterId: "test-reciter",
            reciterName: "Test Reciter",
            rewayahId: "test-rewayah",
            audioUrl: ""
        )
    }

    private func upload(
        title: String,
        surahId: UInt16? = nil,
        rewayah: String = "hafs",
        reciterId: String? = nil,
        customReciterId: String? = nil,
        style: String? = nil,
        type: UserUploadTypeKind? = nil
    ) -> UserAudioUpload {
        UserAudioUpload(
            id: "u1",
            title: title,
            surahId: surahId,
            rewayahId: rewayah,
            localFilename: "u1.m4a",
            fileSizeBytes: 1,
            originalFilename: "voice_012.m4a",
            reciterId: reciterId,
            customReciterId: customReciterId,
            style: style,
            uploadType: type
        )
    }

    @MainActor
    func testStoredPlaylistRowCanBeAddedToAnotherPlaylist() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)

        let first = try store.createPlaylist(name: "A", colorHex: "#6366F1", adding: track(surah: 18))
        let second = store.createPlaylist(name: "B", colorHex: "#6366F1")
        let row = try XCTUnwrap(first.items.first)

        XCTAssertTrue(store.addTrack(row, toPlaylist: second.id))
        XCTAssertFalse(try store.addTrackValidated(row, toPlaylist: second.id), "A duplicate is not an error")

        let itemsA = try XCTUnwrap(store.playlists.first(where: { $0.id == first.id })).items
        let itemsB = try XCTUnwrap(store.playlists.first(where: { $0.id == second.id })).items
        XCTAssertEqual(itemsA.map(\.surahId), [18])
        XCTAssertEqual(itemsB.map(\.surahId), [18])
        XCTAssertNotEqual(itemsA.first?.id, itemsB.first?.id)
    }

    @MainActor
    func testAddTrackValidatedThrowsWhereAddTrackReturnsFalse() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let playlist = store.createPlaylist(name: "A", colorHex: "#6366F1")

        XCTAssertThrowsError(try store.addTrackValidated(track(surah: 200), toPlaylist: playlist.id))
        XCTAssertFalse(store.addTrack(track(surah: 200), toPlaylist: playlist.id))
        XCTAssertThrowsError(try store.createPlaylist(name: "  ", colorHex: "#6366F1", adding: track(surah: 18)))
        XCTAssertEqual(store.playlists.count, 1)
    }

    @MainActor
    func testUploadDisplayTitleFollowsTagsThenFileName() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let kahf = try engine.surah(number: 18)

        let surahUpload = upload(title: "voice_012", surahId: 18, type: .surah)
        XCTAssertEqual(store.displayTitle(for: surahUpload), kahf.name)
        XCTAssertEqual(store.displayTitle(for: surahUpload, language: .ar), kahf.nameArabic)
        let played = store.audioTrack(for: surahUpload)
        XCTAssertEqual(played.title, kahf.name)
        XCTAssertEqual(played.surah, 18)

        XCTAssertEqual(store.displayTitle(for: upload(title: "Friday Lecture", type: .other)), "Friday Lecture")
        XCTAssertEqual(store.displayTitle(for: upload(title: "voice_012.m4a")), "voice_012")
        XCTAssertEqual(store.displayTitle(for: upload(title: " ", type: .other)), "voice_012")
    }

    @MainActor
    func testMigratedUploadWithoutTitleDropsFileExtension() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try engine.upsertUserUpload(UserUploadRecord(
            id: "u-migrated",
            localPath: "u-migrated.m4a",
            originalFilename: "fajr_0412.m4a",
            title: nil,
            createdAtMs: 1_000,
            updatedAtMs: 1_000
        ))
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)

        XCTAssertEqual(store.uploads.first?.title, "fajr_0412")
        XCTAssertEqual(store.displayTitle(forUploadId: "u-migrated"), "fajr_0412")
        XCTAssertNil(store.displayTitle(forUploadId: "missing"))
    }

    /// The row follows Edit Details; what was saved stays, because it finds and removes the row.
    @MainActor
    func testSavedUploadRowShowsWhatEditDetailsChanged() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let reciters = try engine.listRecitersSortedByName(arabic: false)
        let before = try XCTUnwrap(reciters.first).id
        let after = try XCTUnwrap(reciters.last).id
        XCTAssertNotEqual(before, after)
        try engine.upsertUserUpload(UserUploadRecord(
            id: "u1",
            localPath: "u1.m4a",
            originalFilename: "voice_012.m4a",
            title: nil,
            reciterId: before,
            surahNumber: 18,
            uploadType: .surah,
            createdAtMs: 1_000,
            updatedAtMs: 1_000
        ))
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        XCTAssertTrue(store.toggleLovedRecitation(
            surahNumber: 18, reciterId: before, rewayatId: nil, userRecitationId: "u1"
        ))
        func shown() throws -> (surahId: UInt16, reciterId: String) {
            let row = try XCTUnwrap(store.lovedTracks.first)
            return store.shownIds(surahId: row.surahId, reciterId: row.reciterId, uploadId: row.userRecitationId)
        }
        XCTAssertEqual(try shown().surahId, 18)
        XCTAssertEqual(try shown().reciterId, before)

        try store.organizeUploadThrowing(
            uploadId: "u1",
            update: UserUploadOrganizeUpdateModel(reciterId: .set(after), surahNumber: .set(36))
        )
        XCTAssertEqual(try shown().surahId, 36)
        XCTAssertEqual(try shown().reciterId, after)

        try store.organizeUploadThrowing(
            uploadId: "u1",
            update: UserUploadOrganizeUpdateModel(uploadType: .set(.other), title: .set("Lecture"), reciterId: .clear)
        )
        XCTAssertEqual(try shown().surahId, 0, "Not a surah any more")
        XCTAssertEqual(try shown().reciterId, "")

        let row = try XCTUnwrap(store.lovedTracks.first)
        XCTAssertEqual(row.surahId, 18)
        store.toggleLovedTrack(row)
        XCTAssertEqual(store.lovedTracks, [])

        // A recitation of the catalogue, and an upload that is gone, show what was saved.
        for uploadId in [nil, "missing"] {
            let kept = store.shownIds(surahId: 2, reciterId: "someone", uploadId: uploadId)
            XCTAssertEqual(kept.surahId, 2)
            XCTAssertEqual(kept.reciterId, "someone")
        }
    }

    @MainActor
    func testUploadTrackUsesCatalogStreamIdAndNoCustomReciterId() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let reciters = try engine.browseReciters(filter: BrowseRecitersFilterModel(), arabic: false, cancel: nil)
        let reciter = try XCTUnwrap(reciters.first(where: { !$0.rewayat.isEmpty }))
        let stream = try XCTUnwrap(reciter.rewayat.first)

        let tagged = store.audioTrack(for: upload(
            title: "x",
            surahId: 36,
            rewayah: stream.rawName,
            reciterId: reciter.id,
            style: stream.rawStyle,
            type: .surah
        ))
        XCTAssertEqual(tagged.reciterId, reciter.id)
        XCTAssertEqual(tagged.rewayahId, stream.id)

        let custom = store.audioTrack(for: upload(
            title: "x",
            surahId: 36,
            rewayah: "Warsh A'n Nafi'",
            customReciterId: "custom-1",
            type: .surah
        ))
        XCTAssertNil(custom.reciterId)
        XCTAssertEqual(custom.rewayahId, "Warsh A'n Nafi'")
    }

    @MainActor
    func testDownloadQueueTrackIsLocalizedInArabic() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let reciters = try engine.browseReciters(filter: BrowseRecitersFilterModel(), arabic: false, cancel: nil)
        let reciter = try XCTUnwrap(reciters.first(where: {
            M5Formatting.reciterDisplayName($0, engine: engine, language: .ar) != $0.name
        }))
        engine.setLanguage(.ar)

        let track = store.audioTrack(for: DownloadQueueItemModel(
            reciterId: reciter.id,
            rewayatId: "",
            surahNumber: 18,
            relativePath: "018.mp3",
            resolvedLocalPath: "/tmp/018.mp3",
            fileSizeBytes: 1
        ))
        XCTAssertEqual(track.title, try engine.surah(number: 18).nameArabic)
        XCTAssertEqual(track.artist, M5Formatting.reciterDisplayName(reciter, engine: engine, language: .ar))
        XCTAssertNotEqual(track.artist, reciter.name)
    }

    @MainActor
    func testSharedFileKeepsItsRealName() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        try recordShare(["Khutbah.m4a"], engine: engine, tempDir: tempDir)

        guard case let .openOrganizeSheet(uploadId) = store.pickupPendingShareExtensionImports() else {
            return XCTFail("One shared file opens Edit Details")
        }
        let named = try XCTUnwrap(store.uploads.first(where: { $0.id == uploadId }))
        XCTAssertEqual(named.originalFilename, "Khutbah.m4a")
        XCTAssertEqual(named.title, "Khutbah")
        XCTAssertEqual(store.takeShareImportCount(), 1)
        XCTAssertNil(store.takeShareImportCount(), "A share is announced once")

        try recordShare([nil], engine: engine, tempDir: tempDir)
        store.pickupPendingShareExtensionImports()
        XCTAssertTrue(store.uploads.contains(where: { $0.originalFilename == "Shared Audio" }))
    }

    @MainActor
    func testSharePickupThatArrivesDuringAnotherOneIsNotDropped() async throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        try recordShare(["A.m4a", "B.m4a"], engine: engine, tempDir: tempDir)

        let first = Task { @MainActor in await store.pickupPendingShareExtensionImportsAsync() }
        await Task.yield()
        try recordShare(["C.m4a"], engine: engine, tempDir: tempDir)
        await store.pickupPendingShareExtensionImportsAsync()
        _ = await first.value

        XCTAssertEqual(store.uploads.map(\.originalFilename).sorted(), ["A.m4a", "B.m4a", "C.m4a"])
        let later = await store.pickupPendingShareExtensionImportsAsync()
        XCTAssertEqual(later, ShareExtensionPostImportActionModel.none)
    }

    @MainActor
    func testSyncSharePickupDuringAnAsyncOneIsNotDropped() async throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        try recordShare(["A.m4a", "B.m4a"], engine: engine, tempDir: tempDir)

        let first = Task { @MainActor in await store.pickupPendingShareExtensionImportsAsync() }
        await Task.yield()
        try recordShare(["C.m4a"], engine: engine, tempDir: tempDir)
        store.pickupPendingShareExtensionImports()
        _ = await first.value
        for _ in 0 ..< 200 where store.uploads.count < 3 {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertEqual(store.uploads.map(\.originalFilename).sorted(), ["A.m4a", "B.m4a", "C.m4a"])
    }

    @MainActor
    func testBatchImportContinuesAfterAFailedFile() async throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let first = tempDir.appendingPathComponent("first.m4a")
        let last = tempDir.appendingPathComponent("last.m4a")
        try Data([0, 1, 2]).write(to: first)
        try Data([0, 1, 2]).write(to: last)

        let result = await store.importAudioFilesAsync(
            from: [first, tempDir.appendingPathComponent("missing.m4a"), last]
        )
        XCTAssertEqual(result.imported.map(\.title), ["first", "last"])
        XCTAssertNotNil(result.lastError)
        XCTAssertEqual(store.uploads.count, 2)
    }

    @MainActor
    func testLargeFileWarningGoesAwayWithItsUpload() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let large = tempDir.appendingPathComponent("large.m4a")
        XCTAssertTrue(FileManager.default.createFile(atPath: large.path, contents: nil))
        let handle = try FileHandle(forWritingTo: large)
        try handle.truncate(atOffset: 101 * 1024 * 1024)
        try handle.close()
        let small = tempDir.appendingPathComponent("small.m4a")
        try Data([0, 1, 2]).write(to: small)

        let largeUpload = try store.importAudioFile(from: large)
        let smallUpload = try store.importAudioFile(from: small)
        XCTAssertEqual(store.largeFileWarningFilename, "large.m4a")
        store.deleteUploadsCascade(ids: [smallUpload.id])
        XCTAssertEqual(store.largeFileWarningFilename, "large.m4a")
        store.deleteUploadsCascade(ids: [largeUpload.id])
        XCTAssertNil(store.largeFileWarningFilename)
    }

    @MainActor
    func testFailedReadKeepsBookmarksAndNotesOnScreen() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        store.addFlatBookmark(anchor: "2:255", surahNumber: 2, ayahNumber: 255)
        store.addMultiVerseNote(anchor: "2:255", surahNumber: 2, ayahNumber: 255, content: "Note")
        XCTAssertEqual(store.flatBookmarks.count, 1)
        XCTAssertEqual(store.notes.count, 1)

        dropTable("bookmarks", in: tempDir)
        dropTable("verse_notes", in: tempDir)
        XCTAssertThrowsError(try engine.listFlatBookmarks())
        XCTAssertThrowsError(try engine.listMultiVerseNotes())
        store.refreshFromEngine()
        store.refreshFromEngine(domains: [.bookmarks, .notes])
        store.reloadNotesFromEngine()

        XCTAssertEqual(store.flatBookmarks.map(\.verseKey), ["2:255"])
        XCTAssertEqual(store.notes.map(\.content), ["Note"])
        XCTAssertEqual(store.collectionCounts.notes, 1)
    }

    @MainActor
    func testFailedDeletesKeepUploadFilesAndReportDownloads() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let source = tempDir.appendingPathComponent("voice.m4a")
        try Data([0, 1, 2]).write(to: source)
        let upload = try store.importAudioFile(from: source)
        let stored = store.localURL(for: upload).path

        dropTable("user_uploads", in: tempDir)
        store.deleteUploadsCascade(ids: [upload.id])
        store.deleteAllUploadsCascade()
        XCTAssertTrue(FileManager.default.fileExists(atPath: stored))

        dropTable("downloaded_surahs", in: tempDir)
        XCTAssertFalse(store.deleteAllDownloads().errors.isEmpty)
    }

    private func reciters(_ engine: UniFfiBayaanEngine) throws -> [CatalogReciter] {
        try engine.browseReciters(filter: BrowseRecitersFilterModel(), arabic: false, cancel: nil)
            .compactMap { try engine.reciter(id: $0.id) }
    }

    /// Adds rows as the migration does: without checking the reciter, the rewayah or the upload.
    private func playlist(
        _ rows: [(id: String, reciterId: String, surah: UInt16, uploadId: String?)],
        engine: UniFfiBayaanEngine
    ) throws {
        try engine.createPlaylist(UserPlaylistRecord(
            id: "saved",
            name: "Saved",
            color: "#6366F1",
            createdAtMs: 1_000,
            updatedAtMs: 1_000
        ))
        for (index, row) in rows.enumerated() {
            _ = try engine.addPlaylistTrackDedup(
                PlaylistTrackRecord(
                    id: row.id,
                    playlistId: "saved",
                    surahNumber: row.surah,
                    reciterId: row.reciterId,
                    rewayatId: nil,
                    userRecitationId: row.uploadId,
                    orderIndex: UInt32(index),
                    addedAtMs: 1_000 + Int64(index)
                ),
                nowMs: 1_000 + Int64(index)
            )
        }
    }

    @MainActor
    func testRowsSavedWithoutRewayahPlayTheFirstOneWithTheSurah() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let subject = try XCTUnwrap(reciters(engine).first(where: { reciter in
            guard let first = reciter.rewayat.first, !first.surahList.isEmpty else { return false }
            return reciter.rewayat.dropFirst().contains { stream in
                stream.surahList.contains { !first.surahList.contains($0) }
            }
        }))
        let first = try XCTUnwrap(subject.rewayat.first)
        let surah = try XCTUnwrap(
            subject.rewayat.dropFirst().flatMap(\.surahList).first(where: { !first.surahList.contains($0) })
        )
        let expected = try XCTUnwrap(subject.rewayat.first(where: { $0.surahList.contains(surah) }))
        XCTAssertNotEqual(expected.id, first.id)

        try playlist([(id: "row", reciterId: subject.id, surah: surah, uploadId: nil)], engine: engine)
        XCTAssertTrue(try engine.toggleLovedRecitation(
            surahNumber: surah,
            reciterId: subject.id,
            rewayatId: nil,
            userRecitationId: nil,
            nowMs: 1_000
        ))
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let expectedUrl = try engine.buildSurahAudioUrl(reciterId: subject.id, rewayahId: expected.id, surah: surah)

        let item = try XCTUnwrap(store.playlists.first?.items.first)
        XCTAssertEqual(item.rewayahId, "", "The saved value stays")
        XCTAssertEqual(item.audioUrl, expectedUrl)
        XCTAssertEqual(store.audioTrack(for: item)?.rewayahId, expected.id)

        let loved = try XCTUnwrap(store.lovedTracks.first)
        XCTAssertEqual(loved.rewayahId, "")
        XCTAssertEqual(loved.audioUrl, expectedUrl)
        XCTAssertEqual(store.audioTrack(for: loved)?.rewayahId, expected.id)

        let download = store.audioTrack(for: DownloadQueueItemModel(
            reciterId: subject.id,
            rewayatId: "",
            surahNumber: surah,
            relativePath: "x.mp3",
            resolvedLocalPath: "/tmp/x.mp3",
            fileSizeBytes: 1
        ))
        XCTAssertEqual(download.rewayahId, expected.id)

        store.toggleLovedTrack(loved)
        XCTAssertTrue(store.lovedTracks.isEmpty)
    }

    @MainActor
    func testUnplayableRowsStayOutOfTheQueue() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let known = try XCTUnwrap(reciters(engine).first(where: { reciter in
            reciter.rewayat.contains { $0.surahList.contains(18) }
        }))
        try playlist([
            (id: "removed-reciter", reciterId: "left-the-catalogue", surah: 18, uploadId: nil),
            (id: "deleted-upload", reciterId: known.id, surah: 18, uploadId: "gone"),
            (id: "good", reciterId: known.id, surah: 18, uploadId: nil),
        ], engine: engine)
        XCTAssertTrue(try engine.toggleLovedRecitation(
            surahNumber: 18,
            reciterId: known.id,
            rewayatId: nil,
            userRecitationId: "gone",
            nowMs: 1_000
        ))
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let saved = try XCTUnwrap(store.playlists.first)
        XCTAssertEqual(saved.items.count, 3, "Hidden rows stay saved")

        let listed = store.listedItems(of: saved)
        XCTAssertEqual(listed.map(\.id), ["good", "deleted-upload"], "The newest row comes first")
        XCTAssertEqual(listed.last?.audioUrl, "", "Not the reciter's own recording")

        let queue = { (start: String?) in
            UserCollectionStore.playbackQueue(listed, startingAt: start) { store.audioTrack(for: $0) }
        }
        XCTAssertEqual(queue(nil)?.tracks.map(\.id), ["good"])
        XCTAssertEqual(queue("good")?.startIndex, 0)
        XCTAssertNil(queue("deleted-upload"))

        let loved = try XCTUnwrap(store.listedLovedTracks.first)
        XCTAssertEqual(loved.audioUrl, "")
        XCTAssertNil(store.audioTrack(for: loved))
    }

    @MainActor
    func testPlaybackQueueStartsAtTheTappedRow() {
        let rows = [track(surah: 1), track(surah: 2), track(surah: 3)]
        let queue = UserCollectionStore.playbackQueue(rows, startingAt: rows[2].id) { row -> AudioTrack? in
            row.surahId == 2 ? nil : AudioTrack(
                id: row.id,
                source: .main,
                title: "",
                subtitle: "",
                artist: "",
                url: "https://example.com/\(row.surahId).mp3"
            )
        }
        XCTAssertEqual(queue?.tracks.map(\.id), [rows[0].id, rows[2].id])
        XCTAssertEqual(queue?.startIndex, 1)
    }

    @MainActor
    func testSavedRowTrackHasArabicTitleAndArtwork() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let subject = try XCTUnwrap(reciters(engine).first(where: { reciter in
            let portrait = BayaanAssetResolver.shared.reciterPortraitURL(
                slug: reciter.slug,
                id: reciter.id,
                name: reciter.name
            )
            return (reciter.imageUrl != nil || portrait != nil)
                && reciter.rewayat.contains { $0.surahList.contains(2) }
        }))
        try playlist([(id: "row", reciterId: subject.id, surah: 2, uploadId: nil)], engine: engine)
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let item = try XCTUnwrap(store.playlists.first?.items.first)
        let surah = try engine.surah(number: 2)

        let english = try XCTUnwrap(store.audioTrack(for: item))
        XCTAssertEqual(english.title, surah.name)
        XCTAssertNotNil(english.artworkUrl)

        engine.setLanguage(.ar)
        let arabic = try XCTUnwrap(store.audioTrack(for: item))
        XCTAssertEqual(arabic.title, surah.nameArabic)
        XCTAssertEqual(arabic.artworkUrl, english.artworkUrl)
    }

    @MainActor
    func testPlaylistRowSubtitleNamesThePlaylist() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        engine.setLanguage(.en)
        let english = playlistRowSubtitle(count: 5, engine: engine, language: .en)
        XCTAssertTrue(english.hasPrefix("Playlist • "), english)
        XCTAssertFalse(english.contains("{{"), english)

        engine.setLanguage(.ar)
        let arabic = playlistRowSubtitle(count: 5, engine: engine, language: .ar)
        XCTAssertTrue(arabic.hasPrefix("قائمة تشغيل • "), arabic)
    }

    // MARK: - Playing row and downloads

    @MainActor
    func testSavedRowIsCurrentOnlyForItsRewayah() {
        func stream(_ id: String) -> CatalogRewayatStream {
            CatalogRewayatStream(
                id: id,
                reciterId: "r",
                rawName: id,
                slug: id,
                displayName: id,
                serverUrl: "https://example.invalid/\(id)",
                surahList: [1, 2]
            )
        }
        let reciter = CatalogReciter(id: "r", name: "R", slug: "r", rewayat: [stream("hafs"), stream("warsh")])
        func playing(id: String = "t", source: AudioSourceKind = .main, rewayah: String?) -> AudioTrack {
            AudioTrack(
                id: id, source: source, title: "", subtitle: "", artist: "", url: "",
                surah: 1, reciterId: "r", rewayahId: rewayah
            )
        }
        func isCurrent(_ rewayatId: String?, _ track: AudioTrack?) -> Bool {
            SavedRowPlayback.isCurrent(surah: 1, reciterId: "r", rewayatId: rewayatId, reciter: reciter, track: track)
        }
        XCTAssertTrue(isCurrent("warsh", playing(rewayah: "warsh")))
        XCTAssertFalse(isCurrent("hafs", playing(rewayah: "warsh")))
        XCTAssertTrue(isCurrent(nil, playing(rewayah: "hafs")), "No rewayah means the first one")
        XCTAssertFalse(isCurrent(nil, playing(rewayah: "warsh")))
        XCTAssertTrue(isCurrent("hafs", playing(rewayah: nil)))
        XCTAssertFalse(isCurrent("warsh", playing(id: "upload-1", rewayah: "warsh")))
        XCTAssertFalse(isCurrent("warsh", nil))
    }

    private func downloadStatus(_ taskId: String, _ state: DownloadTaskState) -> DownloadStatusModel {
        DownloadStatusModel(
            taskId: taskId,
            kind: .surahAudio,
            state: state,
            bytesDone: 0,
            bytesTotal: 100,
            attempt: 1,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: "/docs/\(taskId).mp3",
            updatedAtMs: 0
        )
    }

    func testSavedDownloadBatchCountsFailuresButNotCancellations() {
        let batch = SavedDownloadBatch(taskIds: ["a", "b"])
        func result(
            _ a: DownloadTaskState,
            _ b: DownloadTaskState,
            of batch: SavedDownloadBatch
        ) -> SavedDownloadResult? {
            batch.result(in: ["a": downloadStatus("a", a), "b": downloadStatus("b", b)], isOffline: false)
        }
        XCTAssertEqual(result(.completed, .completed, of: batch), .complete(downloaded: 2))
        XCTAssertEqual(result(.completed, .failed, of: batch), .partial(downloaded: 1, failed: 1))
        XCTAssertEqual(result(.failed, .cancelled, of: batch), .failed(isOffline: false))
        XCTAssertNil(result(.completed, .cancelled, of: batch))
        XCTAssertNil(result(.cancelled, .cancelled, of: batch))

        let unplanned = SavedDownloadBatch(taskIds: ["a", "b"], failedToStart: 1)
        XCTAssertEqual(result(.completed, .completed, of: unplanned), .partial(downloaded: 2, failed: 1))
        let running = ["a": downloadStatus("a", .completed), "b": downloadStatus("b", .downloading)]
        XCTAssertEqual(unplanned.finishedCount(in: running), 2)
        XCTAssertEqual(unplanned.total, 3)
    }

    @MainActor
    func testSavedDownloadsSkipFilesOnDeviceAndRefuseOffline() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let subject = try XCTUnwrap(reciters(engine).first(where: { $0.rewayat.first?.surahList.contains(1) == true }))
        let executor = BayaanDownloadExecutor(engine: engine, documentsDirectory: tempDir, cachesDirectory: tempDir)
        defer { executor.invalidate() }
        try playlist(
            [
                (id: "row", reciterId: subject.id, surah: 1, uploadId: nil),
                (id: "upload", reciterId: subject.id, surah: 2, uploadId: "u"),
            ],
            engine: engine
        )
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let saved = try XCTUnwrap(store.playlists.first)
        let recitations = store.downloadableRecitations(of: saved)
        XCTAssertEqual(recitations.map(\.surah), [1], "Uploads are not downloaded")
        XCTAssertNotNil(recitations.first?.rewayatId)

        let network = NetworkStatusMonitor(autoStart: false)
        network.applyPathStatus(isOnline: false, isConnected: false)
        let downloads = SavedDownloads(network: network)
        let source = SavedDownloadSource.playlist(id: saved.id)
        XCTAssertEqual(downloads.state(of: source, recitations: recitations, executor: executor), .available)
        XCTAssertEqual(downloads.state(of: source, recitations: [], executor: executor), .nothingToDownload)

        downloads.start(source, recitations: recitations, executor: executor)
        XCTAssertEqual(downloads.lastSummary?.result, .failed(isOffline: true))
        XCTAssertTrue(executor.tasks.isEmpty)

        let plan = try engine.downloadPlanSurah(
            reciterId: subject.id,
            rewayatId: recitations.first?.rewayatId,
            surah: 1,
            docsDir: tempDir.path
        )
        try Data("mp3".utf8).write(to: URL(fileURLWithPath: try XCTUnwrap(plan.specs.first).finalPath))
        XCTAssertEqual(downloads.state(of: source, recitations: recitations, executor: executor), .downloaded)
        downloads.start(source, recitations: recitations, executor: executor)
        XCTAssertEqual(downloads.lastSummary?.result, .alreadyDownloaded)
        XCTAssertTrue(downloads.batches.isEmpty)
        XCTAssertTrue(executor.tasks.isEmpty)
    }

    @MainActor
    func testStoppingOneBatchLeavesOtherDownloadsAlone() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let subject = try XCTUnwrap(reciters(engine).first(where: { reciter in
            Set([1, 2, 3]).isSubset(of: reciter.rewayat.first?.surahList ?? [])
        }))
        let stream = try XCTUnwrap(subject.rewayat.first)
        // One slot, taken by a surah picked on its own, so the batches only wait and nothing is fetched.
        let executor = BayaanDownloadExecutor(
            engine: engine,
            documentsDirectory: tempDir,
            cachesDirectory: tempDir,
            maxConcurrentTransfers: 1
        )
        defer { executor.invalidate() }
        func recitation(_ surah: UInt16) -> SavedRecitation {
            SavedRecitation(reciterId: subject.id, rewayatId: stream.id, surah: surah)
        }
        func isRunning(_ surah: UInt16) -> Bool {
            executor.activeSurahTasks.surahTask(reciterId: subject.id, rewayatId: stream.id, surah: surah) != nil
        }
        try executor.downloadSurah(
            serverUrl: "https://example.invalid/a",
            reciterId: subject.id,
            rewayatId: stream.id,
            surah: 1
        )

        let downloads = SavedDownloads(network: NetworkStatusMonitor(autoStart: false))
        let first = SavedDownloadSource.playlist(id: "first")
        downloads.start(first, recitations: [recitation(1), recitation(2), recitation(2)], executor: executor)
        downloads.start(.loved, recitations: [recitation(2), recitation(3)], executor: executor)
        XCTAssertEqual(downloads.batches[first]?.total, 2)
        XCTAssertEqual(downloads.batches[.loved]?.total, 2)

        downloads.stop(first)
        XCTAssertNil(downloads.batches[first])
        XCTAssertTrue(isRunning(1), "It was picked on its own")
        XCTAssertTrue(isRunning(2), "Loved still waits for it")

        downloads.stop(.loved)
        XCTAssertTrue(isRunning(1))
        XCTAssertFalse(isRunning(2))
        XCTAssertFalse(isRunning(3))
        XCTAssertNil(downloads.lastSummary, "Stopping gives no message")
    }

    @MainActor
    func testSavedDownloadMessagesAreLocalized() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let playlists = [UserPlaylist(id: "p", name: "Fajr")]
        func message(
            _ result: SavedDownloadResult,
            _ source: SavedDownloadSource,
            _ language: LanguageCode
        ) -> SavedDownloadResultModifier.Message? {
            engine.setLanguage(language)
            return SavedDownloadText.message(
                SavedDownloads.Summary(source: source, result: result),
                playlists: playlists,
                engine: engine,
                language: language
            )
        }
        let mine = SavedDownloadSource.playlist(id: "p")
        XCTAssertEqual(
            message(.complete(downloaded: 1), mine, .en)?.text,
            "Successfully downloaded 1 item from \"Fajr\"."
        )
        XCTAssertEqual(
            message(.partial(downloaded: 2, failed: 1), mine, .en)?.text,
            "Downloaded 2 of 3 from \"Fajr\". Try again to download the rest."
        )
        XCTAssertEqual(
            message(.failed(isOffline: true), mine, .en)?.text,
            "You're offline. Connect to the internet and try again."
        )
        XCTAssertEqual(message(.complete(downloaded: 2), .loved, .ar)?.text, "تم تنزيل جميع السور المحبّبة.")
        XCTAssertEqual(message(.failed(isOffline: true), .loved, .en)?.title, "Download Error")
        XCTAssertNil(message(.alreadyDownloaded, .playlist(id: "deleted"), .en))
    }

    @MainActor
    func testFavoriteRecitersKeepTheOrderTheyWereAddedIn() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_favorites_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: directory)

        for id in ["yasser", "alafasy", "maher"] {
            store.toggleFavoriteReciter(id)
        }
        XCTAssertEqual(store.favoriteRecitersOrdered, ["yasser", "alafasy", "maher"])

        // Removed and added again, a reciter goes to the end.
        store.toggleFavoriteReciter("yasser")
        store.toggleFavoriteReciter("yasser")
        XCTAssertEqual(store.favoriteRecitersOrdered, ["alafasy", "maher", "yasser"])

        let reopened = UserCollectionStore(engine: engine, documentsDirectory: directory)
        XCTAssertEqual(reopened.favoriteRecitersOrdered, ["alafasy", "maher", "yasser"])
        XCTAssertEqual(reopened.favoriteReciterIds, ["alafasy", "maher", "yasser"])
    }

    @MainActor
    func testClampedPlaylistNameIsSavedAsTyped() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        // Beh with a fatha: one character, two scalars.
        let syllable = "\u{0628}\u{064E}"

        let clamped = UserCollectionStore.clampPlaylistName(String(repeating: syllable, count: 35))
        XCTAssertEqual(clamped, String(repeating: syllable, count: 25))
        XCTAssertEqual(try engine.validatePlaylistName(clamped), clamped)

        // A letter that does not fit goes with its mark.
        let odd = UserCollectionStore.clampPlaylistName("a" + String(repeating: syllable, count: 30))
        XCTAssertEqual(odd, "a" + String(repeating: syllable, count: 24))
        XCTAssertEqual(UserCollectionStore.clampPlaylistName("Fajr"), "Fajr")

        // A mark typed on a full name is refused; its letter stays.
        let full = String(repeating: syllable, count: 25)
        let marked = UserCollectionStore.clampPlaylistName(full + "\u{0651}", after: full)
        XCTAssertEqual(marked, full)
        // Text pasted onto a shorter name is still cut to fit.
        let pasted = UserCollectionStore.clampPlaylistName("ab" + String(repeating: "c", count: 60), after: "ab")
        XCTAssertEqual(pasted, "ab" + String(repeating: "c", count: 48))
    }

    @MainActor
    func testFavoriteReciterRowsKeepWhoLeftTheCatalogueAndNameTheFirstRewayah() throws {
        let (engine, tempDir) = try openEngine()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let reciters = try engine.listRecitersSortedByName(arabic: false)
        let several = try XCTUnwrap(
            reciters.first { M5Formatting.uniqueRewayatNames(in: $0.rewayat).count > 1 }
        )

        let shown = CollectionFavoriteRecitersView.resolvedFavorites(
            ids: ["left-the-catalogue", several.id],
            engine: engine
        )
        XCTAssertEqual(shown.map(\.id), ["left-the-catalogue", several.id], "As many as Collection counts, in their order")
        XCTAssertEqual(shown.first?.name, "Reciter", "Never the id")
        XCTAssertEqual(shown.first?.rewayat, [])
        XCTAssertNil(shown.first.flatMap { CollectionFavoriteRecitersView.optionsSubtitle($0, engine: engine, language: .en) })
        func found(_ query: String) -> [String] {
            CollectionFavoriteRecitersView.matching(shown, query: query, engine: engine).map(\.id)
        }
        XCTAssertEqual(found(" "), shown.map(\.id))
        XCTAssertEqual(found("recite"), ["left-the-catalogue"])
        XCTAssertEqual(found(several.name).first, several.id)

        let names = M5Formatting.uniqueRewayatNames(in: several.rewayat, engine: engine, language: .en)
        XCTAssertEqual(
            M5Formatting.browseReciterCardSubtitle(several, engine: engine, language: .en),
            "\(names.count) rewayat available"
        )
        let subtitle = CollectionFavoriteRecitersView.optionsSubtitle(several, engine: engine, language: .en)
        XCTAssertEqual(subtitle, names.first)
    }
}
