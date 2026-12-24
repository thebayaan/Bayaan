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

    @MainActor
    func testReciterSurahOptionsOrderAndDownloadStates() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)
        engine.setLanguage(.en)

        var performed: [ReciterSurahAction] = []
        func items(
            hasRewayah: Bool = true,
            isDownloaded: Bool = false,
            isDownloading: Bool = false,
            canOpenMushaf: Bool = true,
            language: LanguageCode = .en
        ) -> [CollectionOptionItem] {
            ReciterSurahOptions.items(
                hasRewayah: hasRewayah,
                isLoved: false,
                isDownloaded: isDownloaded,
                isDownloading: isDownloading,
                downloadProgress: 0.45,
                canOpenMushaf: canOpenMushaf,
                engine: engine,
                language: language,
                perform: { performed.append($0) }
            )
        }

        let idle = items()
        XCTAssertEqual(
            idle.map(\.id),
            ["love", "download", "queue", "collection", "share", "surah_info", "play", "mushaf"]
        )
        XCTAssertTrue(idle.allSatisfy { !$0.isDisabled && !$0.isDestructive })
        idle[2].action()
        XCTAssertEqual(performed, [.queue])

        let downloading = items(isDownloading: true)
        XCTAssertEqual(downloading[1].label, "Downloading 45%")
        XCTAssertTrue(downloading[1].isDisabled)

        let downloaded = items(isDownloaded: true)
        XCTAssertEqual(downloaded[1].label, "Downloaded")
        XCTAssertTrue(downloaded[1].isDisabled)
        XCTAssertEqual(downloaded.filter(\.isDestructive).map(\.id), ["remove_download"])

        XCTAssertEqual(items(hasRewayah: false, canOpenMushaf: false).map(\.id), ["surah_info"])

        engine.setLanguage(.ar)
        XCTAssertTrue(items(isDownloading: true, language: .ar)[1].label.contains("٤٥"))
    }

    @MainActor
    func testReciterQueueGoesRoundToTheEarlierSurahs() {
        let all = Array(1...114)
        XCTAssertEqual(ReciterDetailView.rotatedQueue(all, startingAt: 113), [114] + Array(1...113))
        XCTAssertEqual(ReciterDetailView.rotatedQueue(all, startingAt: 0), all)
        XCTAssertEqual(ReciterDetailView.rotatedQueue([1, 2, 3], startingAt: 2), [3, 1, 2])
        XCTAssertEqual(ReciterDetailView.rotatedQueue([Int](), startingAt: 0), [])
    }

    @MainActor
    func testReciterTrackStreamsAgainAfterItsDownloadIsRemoved() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("036_rec_rw.mp3")
        try Data("audio".utf8).write(to: file)
        let remote = "https://cdn.thebayaan.com/rw/036.mp3"

        let address = try XCTUnwrap(ReciterDetailView.trackURL(remote: remote) { file })
        let track = AudioTrack(
            id: "rec-rw-36",
            source: .main,
            title: "Ya-Sin",
            subtitle: "Hafs",
            artist: "Reciter",
            url: address,
            surah: 36,
            reciterId: "rec",
            rewayahId: "rw"
        )
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: track, documentsDirectory: dir, bundledDataRoots: [])?.path,
            file.path
        )
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(
            BayaanAudioURLResolver.resolvePlayableURL(for: track, documentsDirectory: dir, bundledDataRoots: [])?
                .absoluteString,
            remote
        )

        // The player streams `?v=` addresses even when downloaded, so the file's address is kept.
        XCTAssertEqual(
            ReciterDetailView.trackURL(remote: remote + "?v=2") { file },
            file.absoluteString
        )
        XCTAssertEqual(ReciterDetailView.trackURL(remote: remote + "?v=2") { nil }, remote + "?v=2")
        XCTAssertNil(ReciterDetailView.trackURL(remote: nil) { nil })
    }
}
