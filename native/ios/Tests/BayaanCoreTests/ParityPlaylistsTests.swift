// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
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
}
