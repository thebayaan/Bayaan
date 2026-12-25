import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class DataStudyShareTests: XCTestCase {
    // MARK: - R3 Regression Tests (M5 / M6 / M7)

    @MainActor
    func testR3VerseStudyStoreSupportsMultipleIndependentNotesPerVerse() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_multi_notes")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let verse = VerseKey(surah: 2, ayah: 255)
        let store = VerseStudyStore(
            initialVerseKey: verse,
            rewayah: .hafs,
            engine: engine
        )

        // Create two independent notes on the same verse.
        store.noteDraft = "First independent tafseer reflection"
        let first = try XCTUnwrap(store.saveNote(createNew: true))
        XCTAssertEqual(store.verseNotes.count, 1)

        store.noteDraft = "Second independent memorization note"
        let second = try XCTUnwrap(store.saveNote(createNew: true))
        XCTAssertNotEqual(first.id, second.id, "Each 'Add Note' save must mint a distinct note ID")
        XCTAssertEqual(store.verseNotes.count, 2)

        let persisted = try engine.multiVerseNotesForVerse(anchor: "2:255")
        XCTAssertEqual(persisted.count, 2, "UserDb must store both independent notes for 2:255")
        XCTAssertTrue(persisted.contains(where: { $0.id == first.id && $0.content == "First independent tafseer reflection" }))
        XCTAssertTrue(persisted.contains(where: { $0.id == second.id && $0.content == "Second independent memorization note" }))

        // Editing the first note updates ONLY the first note without overwriting the second.
        store.activeNoteId = first.id
        store.noteDraft = "Updated first reflection"
        _ = store.saveNote(createNew: false)
        let afterEdit = try engine.multiVerseNotesForVerse(anchor: "2:255")
        XCTAssertEqual(afterEdit.count, 2)
        XCTAssertTrue(afterEdit.contains(where: { $0.id == first.id && $0.content == "Updated first reflection" }))
        XCTAssertTrue(afterEdit.contains(where: { $0.id == second.id && $0.content == "Second independent memorization note" }))

        // Deleting the first note leaves the second note intact.
        store.deleteNote(id: first.id)
        XCTAssertEqual(store.verseNotes.count, 1)
        XCTAssertEqual(store.verseNotes.first?.id, second.id)
    }

    @MainActor
    func testR3ShareAsTextInputNeverDoublesCitationForHafsOrWarsh() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_share_text")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let hafsInput = StudioShareCardInput(
            verses: [StudioVerseEntryModel(surahNumber: 2, verseKey: "2:3", text: "ٱلَّذِينَ يُؤْمِنُونَ بِٱلْغَيْبِ", basmallahText: nil)],
            rewayah: .hafs,
            verseRefText: "Al-Baqarah 2:3",
            linkRefText: "Al-Baqarah 2:3"
        )
        let hafsText = engine.shareFormatAsTextMessage(
            verseTexts: hafsInput.verses.map(\.text),
            translation: hafsInput.translation,
            verseRef: hafsInput.verseRefText,
            rewayahSlug: hafsInput.rewayah.rawValue,
            rewayahShortLabel: hafsInput.rewayahShortLabel
        )
        XCTAssertTrue(hafsText.hasSuffix("-- Quran Al-Baqarah 2:3"), "Expected single Hafs citation, got: \(hafsText)")
        XCTAssertFalse(hafsText.contains("Quran Quran"))

        let warshInput = StudioShareCardInput(
            verses: [StudioVerseEntryModel(surahNumber: 2, verseKey: "2:3", text: "ٱلَّذِينَ يُومِنُونَ بِٱلْغَيْبِ", basmallahText: nil)],
            rewayah: .warsh,
            verseRefText: "Al-Baqarah 2:3",
            linkRefText: "Al-Baqarah 2:3"
        )
        let warshText = engine.shareFormatAsTextMessage(
            verseTexts: warshInput.verses.map(\.text),
            translation: warshInput.translation,
            verseRef: warshInput.verseRefText,
            rewayahSlug: warshInput.rewayah.rawValue,
            rewayahShortLabel: warshInput.rewayahShortLabel
        )
        XCTAssertTrue(warshText.hasSuffix("-- Quran Al-Baqarah 2:3 · Warsh"), "Expected single Warsh citation, got: \(warshText)")
        XCTAssertFalse(warshText.contains("Quran Quran"))
        XCTAssertFalse(warshText.contains("· Warsh · Warsh"))

        // Legacy ShareCardContent bridge also passes raw verseRefText and never doubles citations.
        let legacyInput = StudioShareCardInput(
            from: ShareCardContent(
                surahNumber: 2,
                surahName: "Al-Baqarah",
                ayahStart: 3,
                ayahEnd: 3,
                arabicText: "ٱلَّذِينَ يُومِنُونَ بِٱلْغَيْبِ",
                translations: []
            ),
            rewayah: .warsh
        )
        XCTAssertEqual(legacyInput.verseRefText, "Al-Baqarah 2:3")
        let legacyText = engine.shareFormatAsTextMessage(
            verseTexts: legacyInput.verses.map(\.text),
            translation: legacyInput.translation,
            verseRef: legacyInput.verseRefText,
            rewayahSlug: legacyInput.rewayah.rawValue,
            rewayahShortLabel: legacyInput.rewayahShortLabel
        )
        XCTAssertTrue(legacyText.hasSuffix("-- Quran Al-Baqarah 2:3 · Warsh"))
    }

    @MainActor
    func testR3CustomReciterDisplayNamesResolvedInPlaylistsAndLoved() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r3_custom_reciter")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = UserCollectionStore(engine: engine)
        let customId = "custom-1765000000-r3imam"
        let customName = "Sheikh Local Imam"
        try engine.upsertCustomReciter(CustomReciterRecord(
            id: customId,
            name: customName,
            createdAtMs: 1_000
        ))

        let uploadId = "upload-r3-custom-1"
        try engine.upsertUserUpload(UserUploadRecord(
            id: uploadId,
            localPath: "user-recitations/local_kahf.mp3",
            originalFilename: "local_kahf.mp3",
            title: "Friday Al-Kahf Recording",
            reciterId: nil,
            customReciterId: customId,
            surahNumber: 18,
            uploadType: .surah,
            createdAtMs: 1_100,
            updatedAtMs: 1_100
        ))

        // Love the custom-reciter upload and add it to a playlist.
        XCTAssertTrue(try engine.toggleLovedRecitation(
            surahNumber: 18,
            reciterId: customId,
            rewayatId: "",
            userRecitationId: uploadId,
            nowMs: 1_200
        ))
        try engine.createPlaylist(UserPlaylistRecord(
            id: "pl-custom-r3",
            name: "Local Recordings",
            color: "#6366F1",
            createdAtMs: 1_300,
            updatedAtMs: 1_300
        ))
        _ = try engine.addPlaylistTrackDedup(
            PlaylistTrackRecord(
                id: "pt-custom-r3",
                playlistId: "pl-custom-r3",
                surahNumber: 18,
                reciterId: customId,
                rewayatId: "",
                userRecitationId: uploadId,
                orderIndex: 0,
                addedAtMs: 1_400
            ),
            nowMs: 1_400
        )

        store.refreshFromEngine()

        let loved = try XCTUnwrap(store.lovedTracks.first(where: { $0.userRecitationId == uploadId }))
        XCTAssertEqual(loved.reciterName, customName, "Loved upload must display human custom reciter name, never raw 'custom-...' ID")
        XCTAssertFalse(loved.reciterName.hasPrefix("custom-"))
        XCTAssertEqual(loved.surahName, "Friday Al-Kahf Recording")

        let playlist = try XCTUnwrap(store.playlists.first(where: { $0.id == "pl-custom-r3" }))
        let track = try XCTUnwrap(playlist.items.first)
        XCTAssertEqual(track.reciterName, customName, "Playlist upload must display human custom reciter name, never raw 'custom-...' ID")
        XCTAssertFalse(track.reciterName.hasPrefix("custom-"))
        XCTAssertEqual(track.surahName, "Friday Al-Kahf Recording")
    }

    @MainActor
    func testR4VerseStudyStoreNonHafsRewayahAndSplitVerseHighlightPersistenceAndRemoval() throws {
        let (engine, tempDir) = try openHydratedTestEngine(prefix: "bayaan_r4_warsh_highlights")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let anchorVerse = VerseKey(surah: 2, ayah: 2)
        let splitAnchors = ["2:2:1", "2:2:3"]

        let warshStore = VerseStudyStore(
            initialVerseKey: anchorVerse,
            rewayah: .warsh,
            unitKeys: splitAnchors,
            hafsKeys: [anchorVerse],
            engine: engine
        )

        // Persist a highlight across split-verse `"S:A:W"` anchors under `.warsh`.
        warshStore.setHighlightColor("blue", pageNumber: 2)
        let active = try XCTUnwrap(warshStore.activeHighlight)
        XCTAssertFalse(active.colorHex.isEmpty)

        let persisted = try engine.annotatedHighlightsForSurah(2)
        for anchor in splitAnchors {
            let record = try XCTUnwrap(
                persisted.first(where: { $0.verseKey == anchor }),
                "Expected persisted annotated highlight for split anchor \(anchor)"
            )
            XCTAssertEqual(record.rewayahId, .warsh)
            XCTAssertEqual(record.color, .blue)
            XCTAssertEqual(record.pageNumber, 2)
            XCTAssertEqual(record.surahNumber, 2)
            XCTAssertEqual(record.ayahNumber, 2)
        }

        // Rehydrating a fresh VerseStudyStore for the same non-Hafs split anchors restores it.
        let reloadedStore = VerseStudyStore(
            initialVerseKey: anchorVerse,
            rewayah: .warsh,
            unitKeys: splitAnchors,
            hafsKeys: [anchorVerse],
            engine: engine
        )
        reloadedStore.loadForVerse()
        XCTAssertNotNil(reloadedStore.activeHighlight)
        XCTAssertEqual(reloadedStore.activeHighlight?.colorHex, active.colorHex)

        // Removing the highlight clears both split `"S:A:W"` anchors cleanly from UserDb.
        reloadedStore.clearHighlight()
        XCTAssertNil(reloadedStore.activeHighlight)
        let afterClear = try engine.annotatedHighlightsForSurah(2)
        for anchor in splitAnchors {
            XCTAssertFalse(
                afterClear.contains(where: { $0.verseKey == anchor }),
                "Expected split anchor \(anchor) to be deleted after clearHighlight()"
            )
        }
    }
}
