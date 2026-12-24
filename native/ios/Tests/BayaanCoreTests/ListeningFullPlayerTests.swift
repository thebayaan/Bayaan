// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class ListeningFullPlayerTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_full_player_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func bundledDataDir(filePath: StaticString = #filePath) throws -> URL {
        let dir = URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: dir.appendingPathComponent("data/surahInfo.json").path),
            "Expected staged bayaan_data at \(dir.path)"
        )
        return dir
    }

    private func makeBundledEngine() throws -> UniFfiBayaanEngine {
        let engine = try UniFfiBayaanEngine.openFast(
            try bundledDataDir().path,
            userDbPath: try makeTempDir().appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return engine
    }

    private func loadedRows(
        _ engine: UniFfiBayaanEngine,
        surah: UInt16,
        rewayah: BayaanCoreModels.RewayahId
    ) throws -> (verses: [PlayerRewayahVerseModel], basmala: String) {
        let load = PlayerVerseRows.load(engine: engine, studyService: nil, surah: surah, rewayah: rewayah)
        guard case let .ready(key, verses, basmala) = load else {
            throw NSError(domain: "rows of \(surah) \(rewayah.rawValue) did not load", code: 0)
        }
        XCTAssertEqual(key, PlayerVerseRows.key(surah: surah, rewayah: rewayah))
        return (verses, basmala)
    }

    private func scalars(_ text: String) -> [UInt32] {
        text.unicodeScalars.map(\.value)
    }

    private func word(_ surah: UInt16, _ ayah: UInt16, _ position: UInt16) -> BayaanCoreModels.WbwWord {
        BayaanCoreModels.WbwWord(
            id: UInt32(surah) * 100_000 + UInt32(ayah) * 100 + UInt32(position),
            verseKey: BayaanCoreModels.VerseKey(surah: surah, ayah: ayah),
            position: position,
            textUthmani: "",
            translation: "",
            transliteration: ""
        )
    }

    private func row(
        _ unitKey: String,
        hafsKeys: [String],
        anchor: String,
        words: [BayaanCoreModels.WbwWord]
    ) -> PlayerRewayahVerseModel {
        PlayerRewayahVerseModel(
            verseKey: words[0].verseKey,
            rowKey: unitKey,
            unitKey: unitKey,
            displayLabel: unitKey,
            rewayahAyah: UInt16(unitKey.split(separator: ":")[1]),
            isUnnumberedBasmala: false,
            hafsKeys: hafsKeys,
            hafsAnchor: anchor,
            arabicText: "",
            words: words
        )
    }

    /// Hafs 1:7 is two verses in Warsh.
    private var warshFatihaEnd: [PlayerRewayahVerseModel] {
        [
            row("1:6", hafsKeys: ["1:7"], anchor: "1:7:1", words: (1...4).map { word(1, 7, $0) }),
            row("1:7", hafsKeys: ["1:7"], anchor: "1:7:5", words: (5...9).map { word(1, 7, $0) }),
        ]
    }

    // MARK: - Verse text

    func testHafsVersesAreDrawnFromTheDigitalKhattWords() throws {
        let engine = try makeBundledEngine()
        let verses = try loadedRows(engine, surah: 2, rewayah: .hafs).verses
        XCTAssertEqual(verses.count, 286)
        XCTAssertEqual(verses[3].unitKey, "2:4")
        XCTAssertEqual(
            verses[3].arabicText,
            try engine.verseArabicText(rewayah: .hafs, verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 4))
        )

        // 2:2: open fathatan on huda, and the pause mark attached to its word.
        let words = verses[1].words.map(\.textUthmani)
        XCTAssertEqual(scalars(words[5]), [0x0647, 0x064F, 0x062F, 0x08F0, 0x0649])
        XCTAssertEqual(scalars(words[3]), [0x0631, 0x064E, 0x064A, 0x0652, 0x0628, 0x064E, 0x06DB])

        for surah: UInt16 in [2, 3, 4, 7, 25] {
            for verse in try loadedRows(engine, surah: surah, rewayah: .hafs).verses {
                XCTAssertFalse(verse.arabicText.unicodeScalars.contains("\u{FFFD}"), verse.rowKey)
                for word in verse.words {
                    XCTAssertFalse(word.textUthmani.unicodeScalars.contains("\u{FFFD}"), verse.rowKey)
                }
            }
        }
    }

    func testBasmalaFollowsTheRewayah() throws {
        let engine = try makeBundledEngine()
        let hafs = try loadedRows(engine, surah: 112, rewayah: .hafs).basmala
        let warsh = try loadedRows(engine, surah: 112, rewayah: .warsh).basmala
        XCTAssertEqual(hafs.split(separator: " ").count, 4)
        XCTAssertEqual(warsh.split(separator: " ").count, 4)
        XCTAssertNotEqual(hafs, warsh)
        // The sukun of bism is U+06DF in the Warsh words, U+0652 in the Hafs ones.
        XCTAssertTrue(warsh.unicodeScalars.contains("\u{06DF}"))
        XCTAssertFalse(warsh.unicodeScalars.contains("\u{0652}"))
        XCTAssertEqual(try loadedRows(engine, surah: 1, rewayah: .hafs).basmala, "")
        XCTAssertEqual(try loadedRows(engine, surah: 9, rewayah: .warsh).basmala, "")
    }

    func testRowsOfAnotherSurahOrRewayahAreNotShownWhileLoading() {
        let ready = PlayerVerseRows.Load.ready(key: "2|warsh", verses: warshFatihaEnd, basmala: "")
        func isLoading(_ load: PlayerVerseRows.Load) -> Bool {
            if case .loading = load { return true }
            return false
        }
        XCTAssertFalse(isLoading(ready.current(for: "2|warsh")))
        XCTAssertTrue(isLoading(ready.current(for: "3|warsh")))
        XCTAssertTrue(isLoading(ready.current(for: "2|hafs")))
        XCTAssertTrue(isLoading(PlayerVerseRows.Load.failed(key: "2|warsh").current(for: "3|warsh")))
    }

    // MARK: - Word by word

    func testGlossesOfAMergedVerseComeFromEachWordsOwnHafsVerse() throws {
        let engine = try makeBundledEngine()
        let first = try loadedRows(engine, surah: 2, rewayah: .warsh).verses[0]
        XCTAssertEqual(first.hafsKeys, ["2:1", "2:2"])

        let glosses = PlayerVerseRows.glosses(for: first.words) {
            engine.wbwForVerse(verseKey: $0, language: .en)
        }
        let secondVerse = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        XCTAssertEqual(
            glosses[PlayerVerseRows.WordSlot(verseKey: secondVerse, position: 1)],
            engine.wbwForVerse(verseKey: secondVerse, language: .en).first?.translation
        )
        for word in first.words {
            let gloss = glosses[PlayerVerseRows.WordSlot(verseKey: word.verseKey, position: word.position)]
            XCTAssertFalse((gloss ?? "").isEmpty, "\(word.verseKey.keyString):\(word.position)")
        }
    }

    func testWordStudyOpensOnTheRowsOwnVerse() {
        let sixth = warshFatihaEnd[0]
        let word = sixth.words[1]
        let study = PlayerVerseRows.studyPayload(for: sixth, rewayah: .warsh, word: word)
        XCTAssertEqual(study.unitKeys, ["1:6"])
        XCTAssertEqual(study.rangeLabel, "1:6")
        XCTAssertEqual(study.verseKey.keyString, "1:7")
        XCTAssertEqual(study.hafsKeys.map(\.keyString), ["1:7"])
        XCTAssertEqual(study.wordPosition, 2)
        XCTAssertEqual(study.initialScreen, .words)

        let hub = PlayerVerseRows.studyPayload(for: sixth, rewayah: .warsh)
        XCTAssertEqual(hub.unitKeys, ["1:6"])
        XCTAssertNil(hub.wordPosition)
        XCTAssertEqual(hub.initialScreen, .hub)
    }

    // MARK: - Annotation marks

    private func bookmark(_ key: String, _ rewayah: BayaanCoreModels.RewayahId) -> FlatBookmarkModel {
        FlatBookmarkModel(
            id: "\(rewayah.rawValue)-\(key)",
            verseKey: key,
            surahNumber: 1,
            ayahNumber: 7,
            rewayahId: rewayah,
            createdAtMs: 0,
            updatedAtMs: 0
        )
    }

    private func highlight(
        _ key: String,
        _ color: HighlightColorKind,
        _ rewayah: BayaanCoreModels.RewayahId
    ) -> AnnotatedHighlightModel {
        AnnotatedHighlightModel(
            id: "\(rewayah.rawValue)-\(key)",
            verseKey: key,
            surahNumber: 1,
            ayahNumber: 7,
            color: color,
            rewayahId: rewayah,
            createdAtMs: 0,
            updatedAtMs: 0
        )
    }

    private func note(_ keys: [String], _ content: String) -> MultiVerseNoteModel {
        MultiVerseNoteModel(
            id: keys.joined(separator: ","),
            verseKey: keys[0],
            surahNumber: 2,
            ayahNumber: 4,
            content: content,
            verseKeys: keys,
            createdAtMs: 0,
            updatedAtMs: 0
        )
    }

    func testMarksOfASplitHafsVerse() {
        let rows = warshFatihaEnd
        func bookmarked(_ bookmark: FlatBookmarkModel) -> [String] {
            PlayerVerseRows.marks(
                for: rows,
                annotations: SurahAnnotationsBundleModel(bookmarks: [bookmark]),
                rewayah: .warsh
            )
            .filter(\.value.isBookmarked).keys.sorted()
        }
        XCTAssertEqual(bookmarked(bookmark("1:7:5", .warsh)), ["1:7"])
        XCTAssertEqual(bookmarked(bookmark("1:7:1", .warsh)), ["1:6"])
        XCTAssertEqual(bookmarked(bookmark("1:7", .hafs)), ["1:6", "1:7"])
        XCTAssertEqual(bookmarked(bookmark("1:7:5", .qalun)), ["1:7"])
        XCTAssertEqual(bookmarked(bookmark("1:6", .hafs)), [])

        let colors = PlayerVerseRows.marks(
            for: rows,
            annotations: SurahAnnotationsBundleModel(
                highlights: [highlight("1:7", .green, .hafs), highlight("1:7:5", .blue, .warsh)]
            ),
            rewayah: .warsh
        )
        XCTAssertEqual(colors["1:6"]?.highlight, .green)
        XCTAssertEqual(colors["1:7"]?.highlight, .blue)
    }

    func testMarksOfHafsVerses() {
        let rows = (4...6).map { ayah in
            row("2:\(ayah)", hafsKeys: ["2:\(ayah)"], anchor: "2:\(ayah)", words: [word(2, ayah, 1)])
        }
        let marks = PlayerVerseRows.marks(
            for: rows,
            annotations: SurahAnnotationsBundleModel(
                notes: [note(["2:4", "2:5"], "reflection"), note(["2:6"], "  ")],
                highlights: [highlight("2:4", .orange, .hafs)]
            ),
            rewayah: .hafs
        )
        XCTAssertEqual(marks["2:4"], PlayerVerseMarks(hasNote: true, highlight: .orange))
        XCTAssertEqual(marks["2:5"], PlayerVerseMarks(hasNote: true))
        XCTAssertNil(marks["2:6"], "A note with no text marks nothing")
    }

    // MARK: - Reading settings

    @MainActor
    func testPlayerFollowsTheMushafReadingSettings() throws {
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = try makeTempDir().appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: config)
        let language = engine.currentLanguage()

        try engine.updateAppSettings(
            AppSettingsPatchModel(arabicFontScale: 1.4, translationFontScale: 22.0 / 18.0, showWbw: true)
        )
        try engine.updateReadingAidsForLanguage(language, patch: ReadingAidsPatchModel(showTranslation: false))

        var options = FullPlayerView.loadPersistedDisplayOptions(from: engine)
        XCTAssertTrue(options.showWordByWord)
        XCTAssertFalse(options.showTranslation)
        XCTAssertEqual(options.arabicFontSize, 36.4, accuracy: 0.01)
        XCTAssertEqual(options.translationFontSize, 22)

        options.showWordByWord = false
        options.showTranslation = true
        options.arabicFontSize = 26
        FullPlayerView.savePersistedDisplayOptions(options, to: engine)
        XCTAssertFalse(try engine.getAppSettings().showWbw)
        XCTAssertEqual(try engine.getAppSettings().arabicFontScale, 1, accuracy: 0.001)
        XCTAssertTrue(try engine.getReadingAidsForLanguage(language).showTranslation)

        let relaunched = try UniFfiBayaanEngine(config: config)
        XCTAssertEqual(FullPlayerView.loadPersistedDisplayOptions(from: relaunched), options)
    }

    @MainActor
    func testTranslationIsOffByDefaultInArabicAndKeptPerLanguage() throws {
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = try makeTempDir().appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: config)
        func isTranslationShown() -> Bool {
            FullPlayerView.loadPersistedDisplayOptions(from: engine).showTranslation
        }

        engine.setLanguage(.ar)
        XCTAssertFalse(isTranslationShown())
        engine.setLanguage(.en)
        XCTAssertTrue(isTranslationShown())

        engine.setLanguage(.ar)
        var options = FullPlayerView.loadPersistedDisplayOptions(from: engine)
        options.showTranslation = true
        FullPlayerView.savePersistedDisplayOptions(options, to: engine)
        engine.setLanguage(.en)
        options.showTranslation = false
        FullPlayerView.savePersistedDisplayOptions(options, to: engine)
        XCTAssertFalse(isTranslationShown())
        engine.setLanguage(.ar)
        XCTAssertTrue(isTranslationShown())
    }

    /// The player and its verse sheet each keep a list; they must change in the same way.
    @MainActor
    func testTranslationChoicesFollowTheVerseSheet() throws {
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = try makeTempDir().appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: config)
        let sheet = VerseStudyStore(
            initialVerseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 255),
            initialSelectedTranslationIds: ["saheeh"],
            engine: engine
        )
        var saved = ["saheeh"]

        for id in ["85", "20", "saheeh", "20", "85"] {
            sheet.toggleTranslationEdition(id)
            saved = FullPlayerView.togglingTranslation(id, in: saved)
            XCTAssertEqual(saved, sheet.selectedTranslationIds)
        }
        XCTAssertEqual(saved, ["85"], "The last edition stays selected")

        sheet.toggleTranslationEdition("20")
        sheet.toggleTranslationEdition("saheeh")
        saved = sheet.selectedTranslationIds
        for (from, to) in [(0, 2), (2, 1), (1, 1), (0, 3)] {
            sheet.reorderTranslationEdition(fromIndex: from, toIndex: to)
            saved = FullPlayerView.movingTranslation(from: from, to: to, in: saved)
            XCTAssertEqual(saved, sheet.selectedTranslationIds)
        }
        XCTAssertEqual(saved, ["20", "85", "saheeh"])
    }

    // MARK: - Share link

    private func track(
        surah: UInt16?,
        reciterId: String?,
        rewayatId: String?,
        source: BayaanCoreModels.AudioSourceKind = .main
    ) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: "share-test",
            source: source,
            title: "Al-Baqarah",
            subtitle: "",
            artist: "",
            url: "https://example.com/002.mp3",
            surah: surah,
            reciterId: reciterId,
            rewayahId: rewayatId
        )
    }

    @MainActor
    func testShareSendsTheRecitationLink() throws {
        let engine = try makeBundledEngine()
        let reciters = try engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )
        let reciter = try XCTUnwrap(reciters.first { !$0.slug.isEmpty && !$0.rewayat.isEmpty })
        let rewayatId = reciter.rewayat[0].id

        func link(_ track: BayaanCoreModels.AudioTrack, positionMs: UInt64) -> String? {
            FullPlayerView.recitationShareURL(for: track, positionMs: positionMs, engine: engine)?.absoluteString
        }

        let playing = track(surah: 2, reciterId: reciter.id, rewayatId: rewayatId)
        XCTAssertEqual(
            link(playing, positionMs: 35_900),
            "https://app.thebayaan.com/reciter/\(reciter.slug)/2?rewayah=\(rewayatId)&t=35"
        )
        XCTAssertEqual(
            link(playing, positionMs: 0),
            "https://app.thebayaan.com/reciter/\(reciter.slug)/2?rewayah=\(rewayatId)"
        )
        XCTAssertNil(link(track(surah: nil, reciterId: nil, rewayatId: nil), positionMs: 0))
        XCTAssertNil(link(track(surah: 2, reciterId: "no-such-reciter", rewayatId: rewayatId), positionMs: 0))
        XCTAssertNil(link(track(surah: 2, reciterId: reciter.id, rewayatId: "no-such-rewayat"), positionMs: 0))
        XCTAssertNil(
            link(track(surah: 2, reciterId: reciter.id, rewayatId: rewayatId, source: .adhkar), positionMs: 0)
        )
    }

    // MARK: - Controls

    @MainActor
    func testRepeatButtonSaysItsMode() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let previous = engine.currentLanguage()
        defer { engine.setLanguage(previous) }
        func values(_ language: BayaanCoreModels.LanguageCode) -> [String] {
            engine.setLanguage(language)
            return [BayaanCoreModels.RepeatMode.off, .all, .one].map {
                FullPlayerView.repeatModeValue($0, engine: engine, language: language)
            }
        }
        XCTAssertEqual(values(.en), ["Off", "All", "One"])
        XCTAssertEqual(values(.ar), ["إيقاف", "الكل", "واحد"])
    }

    // MARK: - Edit Details of an upload

    @MainActor
    func testEditDetailsOpensWithTheStoredRecordNotTheTrack() {
        let playing = BayaanCoreModels.AudioTrack(
            id: "upload-u1",
            source: .main,
            title: "Al-Baqarah",
            subtitle: "",
            artist: "My Reciter",
            url: "/uploads/u1.mp3",
            surah: 2,
            ayah: 1,
            localPath: "/uploads/u1.mp3",
            reciterId: "custom-reciter",
            rewayahId: "catalogue-stream"
        )
        let record = UserUploadRecord(
            id: "u1",
            localPath: "u1.mp3",
            originalFilename: "voice memo.m4a",
            customReciterId: "custom-reciter",
            rewayah: nil,
            createdAtMs: 5,
            updatedAtMs: 5
        )

        let stored = FullPlayerView.uploadToOrganize(track: playing, uploadId: "u1", record: record)
        XCTAssertEqual(stored.title, "voice memo.m4a")
        XCTAssertNil(stored.surahId)
        XCTAssertNil(stored.startAyah)
        XCTAssertNil(stored.reciterId)
        XCTAssertEqual(stored.customReciterId, "custom-reciter")
        XCTAssertEqual(stored.rewayahId, "hafs")
        XCTAssertEqual(stored.localFilename, "u1.mp3")
        XCTAssertEqual(stored.createdAtMs, 5)

        let withoutRecord = FullPlayerView.uploadToOrganize(track: playing, uploadId: "u1", record: nil)
        XCTAssertEqual(withoutRecord.title, "Al-Baqarah")
        XCTAssertEqual(withoutRecord.surahId, 2)
        XCTAssertEqual(withoutRecord.reciterId, "custom-reciter")
        XCTAssertEqual(withoutRecord.rewayahId, "hafs")
        XCTAssertEqual(withoutRecord.localFilename, "u1.mp3")
    }

    // MARK: - Learn About Surah

    func testSurahInfoShowsTheBundledArticle() throws {
        let json = try Data(contentsOf: try bundledDataDir().appendingPathComponent("data/surahInfo.json"))
        for surah: UInt16 in 1...114 {
            XCTAssertFalse(PlayerSurahArticle.blocks(surah: surah, json: json).isEmpty, "\(surah)")
        }
        let baqarah = PlayerSurahArticle.blocks(surah: 2, json: json)
        XCTAssertEqual(baqarah.first, .heading("Name"))
        let length = baqarah.reduce(0) { total, block in
            switch block {
            case let .heading(text), let .paragraph(text), let .quranQuote(text): total + text.count
            }
        }
        XCTAssertGreaterThan(length, 5_000)
        XCTAssertTrue(PlayerSurahArticle.blocks(surah: 115, json: json).isEmpty)
    }
}
