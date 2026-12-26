// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import UniformTypeIdentifiers
import XCTest

final class ParityUploadsTests: XCTestCase {
    private func upload(
        title: String = "voice_012",
        surahId: UInt16? = nil,
        startAyah: UInt16? = nil,
        endAyah: UInt16? = nil,
        rewayah: String = "hafs",
        reciterId: String? = nil,
        customReciterId: String? = nil,
        style: String? = nil,
        type: UserUploadTypeKind? = nil,
        category: UserUploadCategoryKind? = nil,
        recordingType: UploadRecordingTypeKind? = nil,
        durationMs: UInt64? = nil,
        originalFilename: String = "voice_012.m4a"
    ) -> UserAudioUpload {
        UserAudioUpload(
            id: "u1",
            title: title,
            surahId: surahId,
            startAyah: startAyah,
            endAyah: endAyah,
            rewayahId: rewayah,
            localFilename: "u1.m4a",
            fileSizeBytes: 1,
            originalFilename: originalFilename,
            reciterId: reciterId,
            customReciterId: customReciterId,
            style: style,
            uploadType: type,
            category: category,
            recordingType: recordingType,
            durationMs: durationMs
        )
    }

    private func makeEngine() throws -> (engine: UniFfiBayaanEngine, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_parity_uploads_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let engine = try UniFfiBayaanEngine(userDbPath: directory.appendingPathComponent("user.db").path)
        engine.setLanguage(.en)
        return (engine, directory)
    }

    func testUploadRowSubtitleSaysWhatIsMissing() throws {
        let (engine, directory) = try makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        func subtitle(_ upload: UserAudioUpload, _ reciter: String? = nil) -> String {
            UploadRowText.subtitle(upload, reciterName: reciter, engine: engine, language: .en)
        }

        XCTAssertEqual(subtitle(upload()), "Untagged")
        XCTAssertEqual(subtitle(upload(durationMs: 192_000)), "Untagged · 3:12")
        XCTAssertEqual(subtitle(upload(), "Imam Ahmed"), "Imam Ahmed · Untagged")
        XCTAssertEqual(subtitle(upload(type: .surah), "Imam Ahmed"), "Imam Ahmed")
        XCTAssertEqual(subtitle(upload(surahId: 2, type: .surah)), "voice_012")
        XCTAssertEqual(
            subtitle(upload(title: "Friday Lecture", type: .other, originalFilename: "\(UUID().uuidString).m4a")),
            "Friday Lecture"
        )
    }

    func testUploadRowRewayahLineIsOnlyForSurahs() throws {
        let (engine, directory) = try makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        func line(_ upload: UserAudioUpload) -> String? {
            UploadRowText.rewayahLine(upload, engine: engine, language: .en)
        }

        XCTAssertNil(line(upload(style: "murattal", type: .other, category: .lecture)))
        XCTAssertNil(line(upload()))
        XCTAssertNil(line(upload(rewayah: "", style: "murattal", type: .surah)))
        XCTAssertNotNil(line(upload(surahId: 2, type: .surah)), "Hafs is shown too")
        XCTAssertEqual(line(upload(surahId: 2, style: "murattal", type: .surah))?.hasSuffix(" · Murattal"), true)
    }

    func testUploadOptionsSubtitleListsEveryDetail() throws {
        let (engine, directory) = try makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        func subtitle(_ upload: UserAudioUpload, _ reciter: String? = nil) -> String {
            UploadRowText.optionsSubtitle(upload, reciterName: reciter, engine: engine, language: .en)
        }

        let salah = upload(
            surahId: 2,
            startAyah: 255,
            endAyah: 257,
            type: .surah,
            recordingType: .salah,
            durationMs: 192_000
        )
        XCTAssertEqual(subtitle(salah, "Imam Ahmed"), "Imam Ahmed · Verses 255-257 · Salah · 3:12")
        XCTAssertEqual(subtitle(upload(surahId: 2, startAyah: 255, type: .surah)), "Verse 255")
        XCTAssertEqual(subtitle(upload()), "Untagged")
        XCTAssertEqual(subtitle(upload(type: .other, category: .lecture)), "Lecture")
    }

    @MainActor
    func testUploadRowLeavesOutAReciterWithoutAName() throws {
        let (engine, directory) = try makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: directory)
        XCTAssertNil(
            UploadRowText.reciterName(upload(), catalogReciter: nil, store: store, language: .en)
        )
        XCTAssertNil(
            UploadRowText.reciterName(
                upload(customReciterId: "deleted"),
                catalogReciter: nil,
                store: store,
                language: .en
            )
        )
    }

    func testAudioPickerOffersOnlyTheTypesRnAccepts() throws {
        func isOffered(_ fileExtension: String) throws -> Bool {
            let type = try XCTUnwrap(UTType(filenameExtension: fileExtension))
            return BayaanUploadMetadataOptions.importContentTypes.contains { type.conforms(to: $0) }
        }

        XCTAssertFalse(BayaanUploadMetadataOptions.importContentTypes.contains(.audio))
        for fileExtension in ["mp3", "m4a", "wav", "aac"] {
            XCTAssertTrue(try isOffered(fileExtension), fileExtension)
        }
        XCTAssertFalse(try isOffered("mid"))
    }

    func testOrganizeSurahLabelUsesTheAppsDigits() throws {
        let (engine, directory) = try makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        let surah = try engine.surah(number: 18)
        XCTAssertEqual(OrganizeSearch.surahLabel(surah, engine: engine, language: .en), "18. \(surah.name)")
        engine.setLanguage(.ar)
        XCTAssertTrue(OrganizeSearch.surahLabel(surah, engine: engine, language: .ar).hasPrefix("١٨. "))
    }

    func testOrganizeSearchFindsCustomReciters() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        for name in ["Imam Ahmed Khalil", "Ahmed", "أَحْمَد"] {
            try engine.upsertCustomReciter(CustomReciterRecord(id: name, name: name, createdAtMs: 0))
        }
        func names(_ query: String) throws -> [String] {
            try engine.searchCustomReciters(query: query, limit: 3).map(\.name)
        }

        XCTAssertEqual(try names("ahmed").first, "Ahmed", "A full match comes first")
        XCTAssertTrue(try names("ahmed").contains("Imam Ahmed Khalil"))
        XCTAssertEqual(try names("khalil").first, "Imam Ahmed Khalil")
        XCTAssertTrue(try names("احمد").contains("أَحْمَد"))
        XCTAssertEqual(try names("Yusuf"), [])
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

    /// The queue keeps the tags a recording was queued with; the player shows the ones it has now.
    @MainActor
    func testThePlayerShowsTheTagsARecordingHasNow() throws {
        let (engine, directory) = try makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: directory)
        let source = directory.appendingPathComponent("evening.mp3")
        try Data([0, 1, 2]).write(to: source)
        let imported = try store.importAudioFile(from: source)
        let tagged = try XCTUnwrap(store.organizeUploadThrowing(
            uploadId: imported.id,
            update: UserUploadOrganizeUpdateModel(uploadType: .set(.surah), surahNumber: .set(2))
        ))

        let suite = "bayaan_shown_track_\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: RecordingPlayerBackend(),
            documentsDirectory: directory,
            sessionPersistenceDefaults: try XCTUnwrap(UserDefaults(suiteName: suite))
        )
        player.playPlaylist(tracks: [store.audioTrack(for: tagged)], autoPlay: false)
        let queued = try XCTUnwrap(player.currentTrackSummary)
        func shown() throws -> BayaanCoreModels.AudioTrack { try XCTUnwrap(FullPlayerView.shownTrack(of: player, uploads: store)) }
        XCTAssertEqual(try shown().surah, 2)
        XCTAssertTrue(FullPlayerView.verseTimesFit(try shown(), player: player))

        let reciter = try store.createCustomReciter(name: "Grandfather")
        _ = try store.organizeUploadThrowing(
            uploadId: imported.id,
            update: UserUploadOrganizeUpdateModel(customReciterId: .set(reciter.id), surahNumber: .set(36))
        )
        XCTAssertEqual(player.currentTrackSummary?.surah, 2, "The queue still has the old tag")
        let retagged = try shown()
        XCTAssertEqual(retagged.surah, 36)
        XCTAssertEqual(retagged.title, M5Formatting.surahDisplayName(try engine.surah(number: 36), language: .en))
        XCTAssertEqual(retagged.artist, "Grandfather")
        XCTAssertEqual(retagged.id, queued.id)
        XCTAssertEqual(retagged.url, queued.url)
        XCTAssertEqual(retagged.localPath, queued.localPath)
        // The times of Al-Baqarah must not mark or start verses of Ya-Sin.
        XCTAssertFalse(FullPlayerView.verseTimesFit(retagged, player: player))

        _ = try store.organizeUploadThrowing(
            uploadId: imported.id,
            update: UserUploadOrganizeUpdateModel(uploadType: .set(.other), title: .set("Lecture"))
        )
        XCTAssertNil(try shown().surah, "Without a surah there is no text to show")
        XCTAssertEqual(try shown().title, "Lecture")

        // Not in the store, or no recording of the user's: as queued.
        XCTAssertEqual(FullPlayerView.shownTrack(of: player, uploads: nil), queued)
        let catalogue = makeMainTrack(id: "alafasy-18", title: "Al-Kahf", surah: 18)
        XCTAssertEqual(store.shownTrack(catalogue), catalogue)
        let unknown = makeMainTrack(id: "upload-gone", title: "Gone", surah: 18)
        XCTAssertEqual(store.shownTrack(unknown), unknown)
    }

    /// The repeat of the queue's track would replace the recording, or loop verses that are not on screen.
    @MainActor
    func testNoVerseRepeatForARecordingThatGotAnotherSurah() throws {
        let (engine, directory) = try makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: directory)
        // Queued without a surah, or as Al-Baqarah; then tagged as Ya-Sin.
        for queuedSurah in [nil, 2] as [UInt16?] {
            let source = directory.appendingPathComponent("\(UUID().uuidString).mp3")
            try Data([0, 1, 2]).write(to: source)
            var upload = try store.importAudioFile(from: source)
            if let queuedSurah {
                upload = try XCTUnwrap(store.organizeUploadThrowing(
                    uploadId: upload.id,
                    update: UserUploadOrganizeUpdateModel(uploadType: .set(.surah), surahNumber: .set(queuedSurah))
                ))
            }
            let suite = "bayaan_no_repeat_\(UUID().uuidString)"
            defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
            let player = BayaanAudioPlayer(
                engine: engine,
                backend: RecordingPlayerBackend(),
                documentsDirectory: directory,
                sessionPersistenceDefaults: try XCTUnwrap(UserDefaults(suiteName: suite))
            )
            player.playPlaylist(tracks: [store.audioTrack(for: upload)], autoPlay: false)
            let before = FullPlayerView.shownTrack(of: player, uploads: store)
            XCTAssertTrue(FullPlayerView.mayRepeatVerses(of: before, player: player))
            XCTAssertNil(player.activeNotice)

            _ = try store.organizeUploadThrowing(
                uploadId: upload.id,
                update: UserUploadOrganizeUpdateModel(uploadType: .set(.surah), surahNumber: .set(36))
            )
            let shown = FullPlayerView.shownTrack(of: player, uploads: store)
            XCTAssertTrue(FullPlayerView.supportsSurahControls(shown), "The repeat button is there")
            XCTAssertFalse(FullPlayerView.mayRepeatVerses(of: shown, player: player))
            XCTAssertNotNil(player.activeNotice)
            XCTAssertEqual(player.queueTracks.map(\.id), ["upload-\(upload.id)"])
        }
    }

    /// An import has its file before its row, so the weekly clean-up would take the recording for a leftover.
    @MainActor
    func testCleanUpLeavesEverythingWhileARecordingIsImported() async throws {
        let (engine, directory) = try makeEngine()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = UserCollectionStore(engine: engine, documentsDirectory: directory)
        let fm = FileManager.default
        try fm.createDirectory(at: store.uploadsDirectory, withIntermediateDirectories: true)
        let withoutRow = store.uploadsDirectory.appendingPathComponent("\(UUID().uuidString).mp3")
        try Data([0, 1, 2]).write(to: withoutRow)
        let source = directory.appendingPathComponent("source.mp3")
        try Data([0, 1, 2]).write(to: source)

        // An import that runs already.
        store.audioImportsInFlight += 1
        store.runUploadOrphanCheckIfDue()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(fm.fileExists(atPath: withoutRow.path))
        store.audioImportsInFlight -= 1

        // An import that begins, and here also ends, while the folder is scanned.
        store.runUploadOrphanCheckIfDue()
        let imported = try store.importAudioFile(from: source)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(fm.fileExists(atPath: withoutRow.path))
        XCTAssertTrue(try engine.shouldRunUploadOrphanCheck(nowMs: UserCollectionStore.nowMs()), "It is tried again")

        store.runUploadOrphanCheckIfDue()
        for _ in 0..<50 where fm.fileExists(atPath: withoutRow.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertFalse(fm.fileExists(atPath: withoutRow.path))
        XCTAssertTrue(fm.fileExists(atPath: store.localURL(for: imported).path))
    }
}
