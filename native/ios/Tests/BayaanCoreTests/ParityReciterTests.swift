// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class ParityReciterTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_reciter_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeUpload(
        title: String = "rec_0412",
        surahId: UInt16? = nil,
        startAyah: UInt16? = nil,
        endAyah: UInt16? = nil,
        uploadType: UserUploadTypeKind? = nil,
        category: UserUploadCategoryKind? = nil
    ) -> UserAudioUpload {
        UserAudioUpload(
            title: title,
            surahId: surahId,
            startAyah: startAyah,
            endAyah: endAyah,
            localFilename: "a.m4a",
            fileSizeBytes: 1,
            originalFilename: "rec_0412.m4a",
            uploadType: uploadType,
            category: category,
            durationMs: 303_000
        )
    }

    @MainActor
    func testReciterUploadTextShowsNumberTagsAndLocalizedDigits() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)
        engine.setLanguage(.en)

        let tagged = makeUpload(surahId: 36, startAyah: 1, endAyah: 12, uploadType: .surah, category: .dua)
        XCTAssertEqual(
            ReciterUploadText.numberedTitle(tagged, displayTitle: "Ya-Sin", engine: engine),
            "36. Ya-Sin"
        )
        XCTAssertEqual(ReciterUploadText.tags(tagged, engine: engine, language: .en), ["1-12"])
        XCTAssertFalse(ReciterUploadText.subtitle(tagged, engine: engine, language: .en).contains("Untagged"))
        XCTAssertTrue(ReciterUploadText.subtitle(tagged, engine: engine, language: .en).hasSuffix(" · 5:03"))
        XCTAssertTrue(
            ReciterUploadText.matches(tagged, query: "ya-sin", displayTitle: "Ya-Sin", engine: engine)
        )

        let untagged = makeUpload(title: "rec_0412.m4a")
        XCTAssertEqual(
            ReciterUploadText.numberedTitle(untagged, displayTitle: "rec_0412", engine: engine),
            "rec_0412"
        )
        XCTAssertEqual(ReciterUploadText.subtitle(untagged, engine: engine, language: .en), "Untagged · 5:03")

        let surahWithoutType = makeUpload(surahId: 36)
        XCTAssertEqual(
            ReciterUploadText.subtitle(surahWithoutType, engine: engine, language: .en),
            "Untagged · 5:03"
        )

        let lecture = makeUpload(title: "Friday talk", uploadType: .other, category: .lecture)
        XCTAssertEqual(ReciterUploadText.subtitle(lecture, engine: engine, language: .en), "5:03")
        XCTAssertEqual(ReciterUploadText.tags(lecture, engine: engine, language: .en), ["Lecture"])

        engine.setLanguage(.ar)
        XCTAssertEqual(
            ReciterUploadText.numberedTitle(tagged, displayTitle: "يس", engine: engine),
            "٣٦. يس"
        )
        XCTAssertEqual(ReciterUploadText.verseLabel(tagged, engine: engine, language: .ar), "١-١٢")
        XCTAssertTrue(ReciterUploadText.subtitle(tagged, engine: engine, language: .ar).hasSuffix("٥:٠٣"))
    }

    @MainActor
    func testReciterUploadOptionsOfferLovedAndCollectionOnlyWithASurah() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)

        var performed: [ReciterUploadAction] = []
        let surahItems = ReciterUploadOptions.items(
            hasSurah: true,
            isLoved: false,
            engine: engine,
            language: .en,
            perform: { performed.append($0) }
        )
        XCTAssertEqual(
            surahItems.map(\.id),
            ["play", "organize", "queue", "love", "collection", "surah_info", "delete"]
        )
        XCTAssertEqual(surahItems.filter(\.isDestructive).map(\.id), ["delete"])
        surahItems.last?.action()
        XCTAssertEqual(performed, [.delete])

        let untaggedItems = ReciterUploadOptions.items(
            hasSurah: false,
            isLoved: false,
            engine: engine,
            language: .en,
            perform: { _ in }
        )
        XCTAssertEqual(untaggedItems.map(\.id), ["play", "organize", "queue", "delete"])
    }

    @MainActor
    func testReciterUploadDeleteRemovesTheAudioFile() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)
        let store = UserCollectionStore(
            engine: engine,
            uploadsDirectory: dir.appendingPathComponent("user-recitations", isDirectory: true)
        )
        let source = dir.appendingPathComponent("rec_0412.mp3")
        try Data("ID3-sample-audio-bytes".utf8).write(to: source)
        let upload = try store.importAudioFile(from: source)
        let path = store.localURL(for: upload).path
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))

        _ = store.deleteUploadsCascade(ids: [upload.id])

        XCTAssertTrue(store.uploads.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }
}
