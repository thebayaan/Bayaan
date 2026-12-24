// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class ParityUploadsTests: XCTestCase {
    private func upload(
        title: String = "voice_012",
        surahId: UInt16? = nil,
        rewayah: String = "hafs",
        reciterId: String? = nil,
        customReciterId: String? = nil,
        style: String? = nil,
        type: UserUploadTypeKind? = nil,
        category: UserUploadCategoryKind? = nil,
        originalFilename: String = "voice_012.m4a"
    ) -> UserAudioUpload {
        UserAudioUpload(
            id: "u1",
            title: title,
            surahId: surahId,
            rewayahId: rewayah,
            localFilename: "u1.m4a",
            fileSizeBytes: 1,
            originalFilename: originalFilename,
            reciterId: reciterId,
            customReciterId: customReciterId,
            style: style,
            uploadType: type,
            category: category
        )
    }

    func testOrganizeDraftKeepsUntaggedUploadUntagged() {
        let source = upload()
        var draft = OrganizeUploadDraft(upload: source)
        XCTAssertNil(draft.uploadType)
        XCTAssertNil(draft.category)
        XCTAssertEqual(draft.title, "", "The file name is not a title")
        XCTAssertEqual(draft, OrganizeUploadDraft(upload: source))

        draft.toggleType(.other)
        draft.toggleCategory(.dua)
        XCTAssertNotEqual(draft, OrganizeUploadDraft(upload: source))
        XCTAssertEqual(draft.update(versesCount: 286).uploadType, .set(.other))
        XCTAssertEqual(draft.update(versesCount: 286).category, .set(.dua))

        draft.toggleCategory(.dua)
        XCTAssertEqual(draft.update(versesCount: 286).category, .clear)
        draft.toggleType(.other)
        XCTAssertEqual(draft.update(versesCount: 286).uploadType, .clear)
        XCTAssertEqual(draft, OrganizeUploadDraft(upload: source))
    }

    func testOrganizeDraftTitlePatch() {
        let long = String(repeating: "a", count: 150)
        XCTAssertEqual(
            OrganizeUploadDraft(upload: upload(title: long, type: .surah)).update(versesCount: 7).title,
            .clear
        )
        XCTAssertEqual(
            OrganizeUploadDraft(upload: upload(title: long, type: .other)).update(versesCount: 7).title,
            .set(String(repeating: "a", count: 100))
        )

        var draft = OrganizeUploadDraft(upload: upload(title: "Morning Adhkar", type: .other))
        XCTAssertEqual(draft.update(versesCount: 7).title, .set("Morning Adhkar"))
        draft.title = "  "
        XCTAssertEqual(draft.update(versesCount: 7).title, .clear)

        // Shadda and fatha: three scalars in each visible letter.
        let vocalized = String(repeating: "\u{0628}\u{0651}\u{064E}", count: 60)
        XCTAssertEqual(
            OrganizeUploadDraft.limitedTitle(vocalized),
            String(repeating: "\u{0628}\u{0651}\u{064E}", count: 33)
        )
    }

    func testOrganizeDraftKeepsTheRealNameOfASharedFile() {
        var draft = OrganizeUploadDraft(
            upload: upload(title: "Friday Lecture", originalFilename: "\(UUID().uuidString).m4a")
        )
        XCTAssertEqual(draft.title, "Friday Lecture")
        draft.toggleType(.surah)
        XCTAssertEqual(draft.update(versesCount: 7).title, .set("Friday Lecture"))
        draft.toggleType(.other)
        draft.title = ""
        XCTAssertEqual(draft.update(versesCount: 7).title, .set("Friday Lecture"))
    }

    func testOrganizeDraftParsesVerses() {
        XCTAssertEqual(OrganizeUploadDraft.parseVerse("٥", max: 30), 5)
        XCTAssertEqual(OrganizeUploadDraft.parseVerse("۵", max: 30), 5)
        XCTAssertEqual(OrganizeUploadDraft.parseVerse("300", max: 30), 30)
        XCTAssertEqual(OrganizeUploadDraft.parseVerse("99999", max: 30), 30)
        XCTAssertNil(OrganizeUploadDraft.parseVerse("0", max: 30))
        XCTAssertNil(OrganizeUploadDraft.parseVerse("", max: 30))
        XCTAssertEqual(OrganizeUploadDraft.verseFieldText("١٢", max: 30), "12")
        XCTAssertEqual(OrganizeUploadDraft.verseFieldText("0", max: 30), "")

        var draft = OrganizeUploadDraft(upload: upload(surahId: 67, type: .surah))
        draft.startVerseText = "١٠"
        draft.endVerseText = "٥"
        let update = draft.update(versesCount: 30)
        XCTAssertEqual(update.startVerse, .set(5))
        XCTAssertEqual(update.endVerse, .set(10))
    }

    func testOrganizeDraftResetsRecitationOptionsWithReciter() {
        XCTAssertEqual(
            BayaanUploadMetadataOptions.rewayat21.first?.raw,
            BayaanUploadMetadataOptions.defaultRewayah
        )
        XCTAssertTrue(OrganizeUploadDraft(upload: upload()).hasDefaultRecitationOptions)
        let source = upload(rewayah: "Warsh A'n Nafi'", reciterId: "r1", style: "mojawwad", type: .surah)
        XCTAssertFalse(OrganizeUploadDraft(upload: source).hasDefaultRecitationOptions)

        var custom = OrganizeUploadDraft(upload: source)
        custom.selectCustomReciter(id: "custom-1")
        XCTAssertTrue(custom.hasDefaultRecitationOptions)
        XCTAssertEqual(custom.update(versesCount: 7).reciterId, .clear)

        var created = OrganizeUploadDraft(upload: source)
        created.selectNewReciter(name: "Imam Ahmed")
        XCTAssertTrue(created.hasDefaultRecitationOptions)
        created.rewayah = "Warsh A'n Nafi'"
        created.resolvePendingReciter(id: "custom-2")
        XCTAssertEqual(created.update(versesCount: 7).customReciterId, .set("custom-2"))
        XCTAssertEqual(created.update(versesCount: 7).rewayah, .set("Warsh A'n Nafi'"))

        var cleared = OrganizeUploadDraft(upload: source)
        cleared.clearReciter()
        XCTAssertTrue(cleared.hasDefaultRecitationOptions)
        XCTAssertEqual(cleared.update(versesCount: 7).isPersonal, true)
    }

    func testOrganizeDraftKeepsOnlyTheCustomReciterWhenBothAreStored() {
        let update = OrganizeUploadDraft(
            upload: upload(reciterId: "custom-1", customReciterId: "custom-1", type: .other)
        ).update(versesCount: 7)
        XCTAssertEqual(update.reciterId, .clear)
        XCTAssertEqual(update.customReciterId, .set("custom-1"))
        XCTAssertEqual(update.isPersonal, false)
    }

    @MainActor
    func testOrganizeSavesLongFileNameUploadAndClearsTitle() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_uploads_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine(userDbPath: tempDir.appendingPathComponent("user.db").path)
        let store = UserCollectionStore(engine: engine, documentsDirectory: tempDir)
        let stem = String(repeating: "n", count: 120)
        let source = tempDir.appendingPathComponent("\(stem).mp3")
        try Data([0, 1, 2]).write(to: source)
        let imported = try store.importAudioFile(from: source)

        var draft = OrganizeUploadDraft(upload: imported)
        draft.toggleType(.surah)
        draft.selectSurah(67)
        draft.startVerseText = "٥"
        let saved = try XCTUnwrap(
            store.organizeUploadThrowing(uploadId: imported.id, update: draft.update(versesCount: 30))
        )
        XCTAssertEqual(saved.uploadType, .surah)
        XCTAssertEqual(saved.startAyah, 5)

        draft = OrganizeUploadDraft(upload: saved)
        draft.toggleType(.other)
        draft.title = "Friday Lecture"
        let titled = try XCTUnwrap(
            store.organizeUploadThrowing(uploadId: imported.id, update: draft.update(versesCount: 286))
        )
        XCTAssertEqual(titled.title, "Friday Lecture")
        XCTAssertNil(titled.category)

        draft = OrganizeUploadDraft(upload: titled)
        draft.title = ""
        let cleared = try XCTUnwrap(
            store.organizeUploadThrowing(uploadId: imported.id, update: draft.update(versesCount: 286))
        )
        XCTAssertEqual(cleared.title, stem)
    }
}
