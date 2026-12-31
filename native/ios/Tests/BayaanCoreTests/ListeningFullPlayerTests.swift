// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class FullPlayerSeekBackend: AudioExecutionBackend {
    var effects: [AudioEffect] = []

    func execute(effect: AudioEffect) {
        effects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 {
        0
    }
}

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
        words: [BayaanCoreModels.WbwWord],
        translationParts: [ReadingTranslationPartModel] = []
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
            words: words,
            translationParts: translationParts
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

    func testAFailedLoadShowsNoRows() throws {
        let engine = try makeBundledEngine()
        let load = PlayerVerseRows.load(engine: engine, studyService: nil, surah: 115, rewayah: .warsh)
        guard case let .failed(key) = load else {
            return XCTFail("expected a failed load")
        }
        XCTAssertEqual(key, "115|warsh")
    }

    // MARK: - Shared translations

    func testASharedTranslationShowsOnceWithItsNoteUnderBothRows() throws {
        let engine = try makeBundledEngine()
        let rows = try loadedRows(engine, surah: 1, rewayah: .warsh).verses
        XCTAssertEqual(rows.count, 8)
        XCTAssertTrue(rows[0].isUnnumberedBasmala)
        XCTAssertEqual(rows[6].unitKey, "1:6")
        XCTAssertEqual(rows[6].words.count, 4)
        XCTAssertEqual(rows[7].words.count, 5)

        let holders = PlayerVerseRows.translationHolders(of: rows)
        let end = BayaanCoreModels.VerseKey(surah: 1, ayah: 7)
        XCTAssertEqual(holders[end], ["1:6", "1:7"])
        XCTAssertEqual(
            PlayerVerseRows.translationParts(of: rows[6], holders: holders),
            [PlayerVerseRows.TranslationPart(keys: [end], dividedKey: end, dividedBetween: ["1:6", "1:7"])]
        )
        XCTAssertEqual(
            PlayerVerseRows.translationParts(of: rows[7], holders: holders),
            [PlayerVerseRows.TranslationPart(keys: [], dividedKey: end, dividedBetween: ["1:6", "1:7"])]
        )
        XCTAssertEqual(
            PlayerVerseRows.translationParts(of: rows[1], holders: holders),
            [PlayerVerseRows.TranslationPart(keys: [BayaanCoreModels.VerseKey(surah: 1, ayah: 2)])]
        )
    }

    func testARowHoldingTheEndOfOneVerseKeepsTheNextTranslationAfterItsNote() {
        func part(_ hafsKey: String, owned: Bool, shared: Bool) -> ReadingTranslationPartModel {
            ReadingTranslationPartModel(hafsKey: hafsKey, ownedHere: owned, shared: shared)
        }
        let rows = [
            row(
                "2:1", hafsKeys: ["2:1"], anchor: "2:1", words: [word(2, 1, 1)],
                translationParts: [part("2:1", owned: true, shared: true)]
            ),
            row(
                "2:2", hafsKeys: ["2:1", "2:2"], anchor: "2:1:2", words: [word(2, 1, 2), word(2, 2, 1)],
                translationParts: [part("2:1", owned: false, shared: true), part("2:2", owned: true, shared: false)]
            ),
        ]
        let holders = PlayerVerseRows.translationHolders(of: rows)
        let first = BayaanCoreModels.VerseKey(surah: 2, ayah: 1)
        let second = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        XCTAssertEqual(
            PlayerVerseRows.translationParts(of: rows[1], holders: holders),
            [
                PlayerVerseRows.TranslationPart(keys: [], dividedKey: first, dividedBetween: ["2:1", "2:2"]),
                PlayerVerseRows.TranslationPart(keys: [second]),
            ]
        )
    }

    @MainActor
    func testTheClearQuranStandsInForAnEditionThatIsNotOnTheDevice() throws {
        let engine = try makeBundledEngine()
        let view = PlayerQuranView(
            surahNumber: 1,
            activeAyah: nil,
            followAlongLocked: false,
            showTranslation: true,
            activeTranslationIds: ["not-downloaded"],
            engine: engine,
            onTapVerse: {},
            onTapAyahPlay: { _ in }
        )
        let records = view.resolveTranslationRecords(for: [BayaanCoreModels.VerseKey(surah: 1, ayah: 7)])
        XCTAssertEqual(records.map(\.editionName), ["The Clear Quran"])
        XCTAssertFalse(records.first?.rawHtml.isEmpty ?? true)
    }

    @MainActor
    func testTheClearQuranShowsNoFootnoteMarkersThatOpenNothing() throws {
        let engine = try makeBundledEngine()
        let view = PlayerQuranView(
            surahNumber: 2,
            activeAyah: nil,
            followAlongLocked: false,
            showTranslation: true,
            activeTranslationIds: ["clear-quran"],
            engine: engine,
            onTapVerse: {},
            onTapAyahPlay: { _ in }
        )
        let records = view.resolveTranslationRecords(for: [BayaanCoreModels.VerseKey(surah: 2, ayah: 248)])
        XCTAssertEqual(records.map(\.editionName), ["The Clear Quran"])
        let html = records.first?.rawHtml ?? ""
        XCTAssertTrue(html.contains("Ark"), html)
        XCTAssertFalse(html.contains("<sup"), html)
    }

    func testAPlayerVerseIsSavedUnderItsOwnHafsAnchor() throws {
        let engine = try makeBundledEngine()
        func anchors(surah: UInt16, unit: String) throws -> [String] {
            let rows = try loadedRows(engine, surah: surah, rewayah: .warsh).verses
            let row = try XCTUnwrap(rows.first { $0.unitKey == unit })
            let payload = PlayerVerseRows.studyPayload(for: row, rewayah: .warsh)
            return VerseAnnotationAnchors(
                unitKeys: payload.unitKeys,
                hafsKeys: payload.hafsKeys,
                rewayah: payload.rewayah,
                units: { (try? engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: $0)) ?? [] }
            ).anchors
        }
        XCTAssertEqual(try anchors(surah: 2, unit: "2:5"), ["2:6"])
        XCTAssertEqual(try anchors(surah: 1, unit: "1:7"), ["1:7:5"])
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

    func testTheHafsNoticeNamesTheVersesOfARowThatIsNotExactlyOne() {
        func keys(_ rows: [PlayerRewayahVerseModel], _ index: Int) -> String? {
            PlayerVerseRows.wordByWordHafsKeys(of: rows[index], holders: PlayerVerseRows.translationHolders(of: rows))
        }
        XCTAssertEqual(keys(warshFatihaEnd, 0), "1:7")
        XCTAssertEqual(keys(warshFatihaEnd, 1), "1:7")
        let merged = [row("2:1", hafsKeys: ["2:1", "2:2"], anchor: "2:1", words: [word(2, 1, 1), word(2, 2, 1)])]
        XCTAssertEqual(keys(merged, 0), "2:1, 2:2")
        let same = [row("2:5", hafsKeys: ["2:5"], anchor: "2:5", words: [word(2, 5, 1)])]
        XCTAssertNil(keys(same, 0))
        let renumbered = [row("2:5", hafsKeys: ["2:6"], anchor: "2:6", words: [word(2, 6, 1)])]
        XCTAssertEqual(keys(renumbered, 0), "2:6")
    }

    @MainActor
    func testWordByWordCaptionsFollowTheReadingAids() throws {
        let engine = try makeBundledEngine()
        func style(_ rewayah: BayaanCoreModels.RewayahId) -> PlayerTextStyle {
            PlayerTextStyle.load(engine: engine, rewayah: rewayah, tajweedEnabled: false)
        }
        XCTAssertTrue(style(.hafs).wordMeaning)
        XCTAssertFalse(style(.hafs).wordTransliteration)

        _ = try engine.updateReadingAidsForLanguage(
            .en,
            patch: ReadingAidsPatchModel(wbwShowTranslation: false, wbwShowTransliteration: true)
        )
        XCTAssertFalse(style(.hafs).wordMeaning)
        XCTAssertFalse(style(.warsh).wordMeaning)
        XCTAssertTrue(style(.hafs).wordTransliteration)
        // The transliteration spells the Hafs reading.
        XCTAssertFalse(style(.warsh).wordTransliteration)

        let verseKey = BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        let words = engine.wbwForVerse(verseKey: verseKey, language: .en)
        let spelled = PlayerVerseRows.glosses(for: words, field: \.transliteration) { _ in words }
        let first = try XCTUnwrap(words.first)
        XCTAssertFalse(first.transliteration.isEmpty)
        XCTAssertEqual(
            spelled[PlayerVerseRows.WordSlot(verseKey: verseKey, position: first.position)],
            first.transliteration
        )
    }

    func testTheUnnumberedBasmalaHasTheMeaningsAndTranslationOfHafs11() throws {
        let engine = try makeBundledEngine()
        let rows = try loadedRows(engine, surah: 1, rewayah: .warsh).verses
        let basmala = try XCTUnwrap(rows.first)
        let verseKey = BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        XCTAssertTrue(basmala.isUnnumberedBasmala)
        XCTAssertEqual(basmala.words.map(\.verseKey), Array(repeating: verseKey, count: 4))
        XCTAssertEqual(basmala.words.map(\.position), [1, 2, 3, 4])

        let glosses = PlayerVerseRows.glosses(for: basmala.words) {
            engine.wbwForVerse(verseKey: $0, language: .en)
        }
        XCTAssertEqual(glosses.values.filter { !$0.isEmpty }.count, 4)

        let holders = PlayerVerseRows.translationHolders(of: rows)
        XCTAssertEqual(PlayerVerseRows.wordByWordHafsKeys(of: basmala, holders: holders), "1:1")
        XCTAssertEqual(
            PlayerVerseRows.translationParts(of: basmala, holders: holders),
            [PlayerVerseRows.TranslationPart(keys: [verseKey])]
        )
        XCTAssertTrue(
            DigitalKhattBasmalaGlyphs.isCanonicalHafsBasmala(try loadedRows(engine, surah: 2, rewayah: .hafs).basmala)
        )
    }

    func testTheWordUnderStudyIsMarkedOnlyWhereItWasOpened() {
        let studied = word(1, 7, 5)
        let fromRow = PlayerVerseRows.studyPayload(for: warshFatihaEnd[1], rewayah: .warsh, word: studied)
        XCTAssertTrue(PlayerVerseRows.isStudied(studied, by: fromRow, inBasmala: false))
        XCTAssertFalse(PlayerVerseRows.isStudied(word(1, 7, 4), by: fromRow, inBasmala: false))
        XCTAssertFalse(PlayerVerseRows.isStudied(studied, by: fromRow, inBasmala: true))
        XCTAssertFalse(PlayerVerseRows.isStudied(studied, by: nil, inBasmala: false))
        // The verse's own sheet marks no word.
        let hub = PlayerVerseRows.studyPayload(for: warshFatihaEnd[1], rewayah: .warsh)
        XCTAssertFalse(PlayerVerseRows.isStudied(studied, by: hub, inBasmala: false))
    }

    @MainActor
    func testTranslationsOfSeveralHafsVersesStandOnTheirOwnLines() throws {
        let engine = try makeBundledEngine()
        let view = PlayerQuranView(
            surahNumber: 2,
            activeAyah: nil,
            followAlongLocked: false,
            showTranslation: true,
            engine: engine,
            onTapVerse: {},
            onTapAyahPlay: { _ in }
        )
        let keys = [BayaanCoreModels.VerseKey(surah: 2, ayah: 1), BayaanCoreModels.VerseKey(surah: 2, ayah: 2)]
        let html = try XCTUnwrap(view.resolveTranslationRecords(for: keys).first).rawHtml
        XCTAssertEqual(html.components(separatedBy: "\n").count, 2, html)
    }

    // MARK: - Reciter switcher

    @MainActor
    func testReciterSwitcherListsOnlyTheRewayahSearchedFor() throws {
        let engine = try makeBundledEngine()
        func streams(_ reciter: CatalogReciter, _ query: String) -> [CatalogRewayatStream] {
            PlayerReciterSwitcherSheet.streams(of: reciter, matching: query) { _ in "" }
        }
        let reciters = PlayerReciterSwitcherSheet.reciters(matching: "warsh", engine: engine)
        let mixed = try XCTUnwrap(reciters.first { reciter in
            reciter.rewayat.contains { $0.rawName.contains("Warsh") }
                && reciter.rewayat.contains { $0.rawName.contains("Hafs") }
        })
        let warsh = streams(mixed, "warsh")
        XCTAssertFalse(warsh.isEmpty)
        XCTAssertTrue(warsh.allSatisfy { $0.rawName.contains("Warsh") }, "\(warsh.map(\.rawName))")
        XCTAssertEqual(streams(mixed, "\(mixed.name) warsh").map(\.id), warsh.map(\.id))
        XCTAssertEqual(streams(mixed, mixed.name).count, mixed.rewayat.count)
        XCTAssertEqual(streams(mixed, "").count, mixed.rewayat.count)
        XCTAssertEqual(streams(mixed, "zzzz").count, mixed.rewayat.count)
    }

    @MainActor
    func testReciterSwitcherSearchFindsArabicNamesTypedWithoutHamza() throws {
        let engine = try makeBundledEngine()
        for (typed, written) in [("احمد", "أحمد"), ("ابراهيم", "إبراهيم")] {
            let found = PlayerReciterSwitcherSheet.reciters(matching: typed, engine: engine)
            XCTAssertTrue(found.contains { $0.nameArabic?.contains(written) == true }, typed)
        }
        XCTAssertGreaterThan(
            PlayerReciterSwitcherSheet.reciters(matching: "", engine: engine).count,
            PlayerReciterSwitcherSheet.reciters(matching: "احمد", engine: engine).count
        )
    }

    @MainActor
    func testReciterSwitcherSearchRanksCommonLatinSpellings() throws {
        let engine = try makeBundledEngine()
        for (typed, name) in [
            ("sudais", "Abdulrahman Alsudaes"),
            ("husary", "Mahmoud Khalil Al-Hussary"),
            ("alafasy", "Mishary Alafasi"),
            ("muaiqly", "Maher Al Meaqli"),
        ] {
            XCTAssertEqual(PlayerReciterSwitcherSheet.reciters(matching: typed, engine: engine).first?.name, name, typed)
        }
    }

    // MARK: - Play from Here

    @MainActor
    func testPlayFromHereSeeksThePlayingRecitation() throws {
        let backend = FullPlayerSeekBackend()
        let player = BayaanAudioPlayer(
            engine: try UniFfiBayaanEngine.inMemory(),
            backend: backend,
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        let tracks = [UInt16(112), 113].map { (surah: UInt16) -> BayaanCoreModels.AudioTrack in
            return BayaanCoreModels.AudioTrack(
                id: "from-here-\(surah)",
                source: .main,
                title: "Surah \(surah)",
                subtitle: "",
                artist: "Reciter X",
                url: "https://example.invalid/x/\(surah).mp3",
                durationMs: 90_000,
                surah: surah,
                reciterId: "reciter-x",
                rewayahId: BayaanAudioPlayer.defaultRewayahId
            )
        }
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: false)

        let third = BayaanCoreModels.VerseKey(surah: 112, ayah: 3)
        let payload = VerseSelectionPayload(verseKey: third, unitKeys: ["112:3"], hafsKeys: [third])
        func seeks() -> [UInt64] {
            backend.effects.compactMap { effect in
                if case let .seekToMs(_, position) = effect { return position }
                return nil
            }
        }

        // No timings yet: nothing moves and Follow Along is to be offered.
        backend.effects.removeAll()
        XCTAssertFalse(FullPlayerView.playFromHere(third, payload: payload, player: player))
        XCTAssertEqual(seeks(), [])
        XCTAssertNotEqual(player.playbackState.status, .playing)

        player.applyCdnTimestampsJson(
            rewayahId: BayaanAudioPlayer.defaultRewayahId,
            surah: 112,
            json: """
            {"ayahs":[
                {"ayah_number":1,"timestamp_from":0,"timestamp_to":4200},
                {"ayah_number":2,"timestamp_from":4200,"timestamp_to":8900},
                {"ayah_number":3,"timestamp_from":8900,"timestamp_to":12400},
                {"ayah_number":4,"timestamp_from":12400,"timestamp_to":17000}
            ]}
            """
        )
        // A verse the timings do not reach says why, and the paused recitation stays paused.
        let untimed = BayaanCoreModels.VerseKey(surah: 112, ayah: 9)
        backend.effects.removeAll()
        XCTAssertTrue(
            FullPlayerView.playFromHere(untimed, payload: VerseSelectionPayload(verseKey: untimed), player: player)
        )
        XCTAssertEqual(seeks(), [])
        XCTAssertNotEqual(player.playbackState.status, .playing)
        XCTAssertNotNil(player.activeNotice)

        backend.effects.removeAll()
        XCTAssertTrue(FullPlayerView.playFromHere(third, payload: payload, player: player))
        XCTAssertEqual(seeks().last, 8900)
        XCTAssertEqual(player.playbackState.status, .playing)
        XCTAssertEqual(player.playbackState.currentTrack?.id, "from-here-112")
        XCTAssertEqual(player.playbackState.currentTrack?.reciterId, "reciter-x")
        XCTAssertEqual(player.playbackState.queueLen, 2)

        // The player has moved on since the sheet was opened.
        let other = BayaanCoreModels.VerseKey(surah: 2, ayah: 3)
        backend.effects.removeAll()
        XCTAssertTrue(
            FullPlayerView.playFromHere(other, payload: VerseSelectionPayload(verseKey: other), player: player)
        )
        XCTAssertEqual(seeks(), [])
        XCTAssertEqual(player.playbackState.currentTrack?.id, "from-here-112")
        XCTAssertEqual(player.activeNotice?.message, "The player is now on another surah.")
    }

    // MARK: - Verse tracking

    @MainActor
    func testTheVerseListSaysWhenASurahCannotBeFollowed() throws {
        let engine = try makeBundledEngine()
        _ = try engine.rawEngine.loadRecitersJson(json: """
        [{"id": "tracking-reciter", "name": "Tracking Test", "rewayat": [
          {"id": "tracking-timed", "name": "Hafs", "server": "https://example.invalid/a", "has_timestamps": true},
          {"id": "tracking-untimed", "name": "Warsh", "server": "https://example.invalid/b", "has_timestamps": false}
        ]}]
        """)
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: FullPlayerSeekBackend(),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
        )
        func play(_ rewayatId: String) {
            let track = BayaanCoreModels.AudioTrack(
                id: rewayatId,
                source: .main,
                title: "Surah 112",
                subtitle: "",
                artist: "Reciter",
                url: "https://example.invalid/112.mp3",
                durationMs: 17_000,
                surah: 112,
                reciterId: "tracking-reciter",
                rewayahId: rewayatId
            )
            player.loadQueue(source: .main, tracks: [track], startIndex: 0, autoPlay: false)
        }
        func isUnavailable() -> Bool {
            FullPlayerView.isVerseTrackingUnavailable(player: player)
        }

        player.followAlongEnabled = true
        play("tracking-timed")
        player.applyCdnTimestampsJson(
            rewayahId: "tracking-timed",
            surah: 112,
            json: """
            {"ayahs":[
                {"ayah_number":1,"timestamp_from":0,"timestamp_to":4200},
                {"ayah_number":2,"timestamp_from":4200,"timestamp_to":8900},
                {"ayah_number":3,"timestamp_from":8900,"timestamp_to":12400},
                {"ayah_number":4,"timestamp_from":12400,"timestamp_to":17000}
            ]}
            """
        )
        XCTAssertFalse(isUnavailable())

        // The load ended with no timings.
        player.clearLoadedTimings()
        XCTAssertTrue(isUnavailable())
        player.followAlongEnabled = false
        XCTAssertFalse(isUnavailable())
        player.followAlongEnabled = true

        // Numbering that cannot be established, once no set vote is pending.
        func disabled(needsSetClass: Bool) -> SurahTimingMappingModel {
            SurahTimingMappingModel(
                surah: 112,
                mode: .disabled,
                reciterRewayahSlug: nil,
                reason: "test",
                needsSetClass: needsSetClass,
                hasBasmalaIntro: false,
                entries: []
            )
        }
        player.currentSurahMapping = disabled(needsSetClass: true)
        XCTAssertFalse(isUnavailable())
        player.currentSurahMapping = disabled(needsSetClass: false)
        XCTAssertTrue(isUnavailable())

        // A reciter without verse timings has nothing to report.
        play("tracking-untimed")
        XCTAssertFalse(isUnavailable())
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
        XCTAssertEqual(options.arabicFontSize, 34, "Step 7 of 10, as in the Mushaf's list")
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
        source: BayaanCoreModels.AudioSourceKind = .main,
        id: String = "share-test"
    ) -> BayaanCoreModels.AudioTrack {
        BayaanCoreModels.AudioTrack(
            id: id,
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
        // An own recording that is tagged like the catalogue's.
        XCTAssertNil(link(track(surah: 2, reciterId: reciter.id, rewayatId: rewayatId, id: "upload-1"), positionMs: 0))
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
        struct Entry: Decodable {
            let text: String
        }
        let json = try Data(contentsOf: try bundledDataDir().appendingPathComponent("data/surahInfo.json"))
        let entries = try JSONDecoder().decode([String: Entry].self, from: json)
        for surah in 1...114 {
            XCTAssertFalse(SurahEssayParser.parse(entries["\(surah)"]?.text ?? "").isEmpty, "\(surah)")
        }
    }

    // MARK: - Follow Along

    @MainActor
    func testFollowAlongIsOfferedBeforeTheTimingsAreIn() throws {
        let engine = try makeBundledEngine()
        _ = try engine.rawEngine.loadRecitersJson(json: """
        [{"id": "follow-along-reciter", "name": "Follow Along Test", "rewayat": [
          {"id": "timed", "name": "Hafs", "server": "https://example.invalid/a", "has_timestamps": true},
          {"id": "untimed", "name": "Warsh", "server": "https://example.invalid/b", "has_timestamps": false}
        ]}]
        """)

        func isOffered(_ reciterId: String?, _ rewayatId: String?) -> Bool {
            let track = BayaanCoreModels.AudioTrack(
                id: "t",
                source: .main,
                title: "Al-Kahf",
                subtitle: "",
                artist: "",
                url: "https://example.invalid/a/018.mp3",
                surah: 18,
                reciterId: reciterId,
                rewayahId: rewayatId
            )
            // No timings are loaded and nothing is played: the catalogue alone decides.
            return FullPlayerView.hasFollowAlongTimings(track: track, engine: engine)
        }
        XCTAssertTrue(isOffered("follow-along-reciter", "timed"))
        XCTAssertFalse(isOffered("follow-along-reciter", "untimed"))
        XCTAssertFalse(isOffered("follow-along-reciter", "no-such-rewayah"))
        XCTAssertFalse(isOffered("no-such-reciter", "timed"))
        XCTAssertFalse(isOffered(nil, nil))
        XCTAssertFalse(FullPlayerView.hasFollowAlongTimings(track: nil, engine: engine))
    }

    // MARK: - Reading settings of the verse text

    @MainActor
    func testVerseTextFollowsTheMushafSettings() throws {
        let engine = try makeBundledEngine()
        func style(_ rewayah: BayaanCoreModels.RewayahId, tajweed: Bool = false) -> PlayerTextStyle {
            PlayerTextStyle.load(engine: engine, rewayah: rewayah, tajweedEnabled: tajweed)
        }
        XCTAssertEqual(style(.hafs), PlayerTextStyle())
        XCTAssertTrue(style(.hafs, tajweed: true).tajweed)
        XCTAssertFalse(style(.warsh, tajweed: true).tajweed)

        _ = try engine.updateAppSettings(AppSettingsPatchModel(
            mushafScript: .indoPak,
            setAllahNameHighlight: true,
            allahNameHighlightColor: .emerald,
            arabicTextWeight: "bold"
        ))
        _ = try engine.updateReadingAidsForLanguage(.en, patch: ReadingAidsPatchModel(showTransliteration: true))
        let hafs = style(.hafs)
        XCTAssertEqual(hafs.renderer, .dkIndopak)
        XCTAssertEqual(hafs.weight, .bold)
        XCTAssertEqual(hafs.allahNames, .emerald)
        XCTAssertNotNil(hafs.transliterationSize)
        XCTAssertEqual(hafs.strokeWidth(fontSize: 25), 0.7, accuracy: 0.001)
        XCTAssertNil(style(.warsh).transliterationSize)

        _ = try engine.updateAppSettings(AppSettingsPatchModel(rewayah: .warsh, rewayahHighlightsEnabled: true))
        XCTAssertTrue(style(.warsh).differences)
        XCTAssertFalse(style(.hafs).differences)
        XCTAssertFalse(style(.qalun).differences)
        _ = try engine.updateAppSettings(AppSettingsPatchModel(rewayahHighlightsEnabled: false))
        XCTAssertFalse(style(.warsh).differences)
    }

    private func readingVerses(
        _ engine: UniFfiBayaanEngine,
        page: UInt16
    ) throws -> [ReadingVerseProjectionModel] {
        func spans(_ spans: [BayaanFFI.FfiTajweedSpan]) -> [LineTajweedSpanModel] {
            spans.map {
                LineTajweedSpanModel(
                    ruleKey: "\($0.ruleId)",
                    colorHex: "",
                    colorArgb: $0.colorArgb,
                    startChar: $0.startChar,
                    endChar: $0.endChar
                )
            }
        }
        let projection = try engine.rawEngine.getVerseByVersePageForRewayah(
            script: .madani1421,
            rewayah: .hafs,
            page: page,
            darkMode: false,
            tajweedEnabled: true,
            numbering: .latn
        )
        return projection.entries.compactMap { entry in
            guard case let .verse(verse) = entry else { return nil }
            return ReadingVerseProjectionModel(
                verseKey: BayaanCoreModels.VerseKey(surah: verse.verseKey.surah, ayah: verse.verseKey.ayah),
                arabicText: verse.arabicText,
                tajweedSpans: spans(verse.tajweedSpans),
                allahNameSpans: verse.allahNameSpans.map {
                    AllahNameSpanModel(
                        startByte: $0.startByte,
                        endByte: $0.endByte,
                        startChar: $0.startChar,
                        endChar: $0.endChar
                    )
                },
                readingWords: verse.words.map {
                    ReadingWordProjectionModel(
                        wordId: $0.wordId,
                        verseKey: BayaanCoreModels.VerseKey(surah: $0.verseKey.surah, ayah: $0.verseKey.ayah),
                        dkPosition: $0.dkPosition,
                        qulPosition: $0.qulPosition,
                        text: $0.text,
                        isAyahEnd: $0.isAyahEnd,
                        startChar: $0.startChar,
                        endChar: $0.endChar,
                        tajweedSpans: spans($0.tajweedSpans)
                    )
                }
            )
        }
    }

    func testTajweedAndAllahNamesLandOnTheSameLettersOfTheRow() throws {
        let engine = try makeBundledEngine()
        var style = PlayerTextStyle()
        style.tajweed = true
        style.allahNames = .gold

        for (surah, page) in [(UInt16(1), UInt16(1)), (2, 3)] {
            let rows = try loadedRows(engine, surah: surah, rewayah: .hafs).verses
            let verses = try readingVerses(engine, page: page)
            var words: [UInt32: PlayerWordDecoration] = [:]
            for verse in verses {
                PlayerVerseRows.addDecorations(of: verse, surah: surah, style: style, to: &words)
            }
            XCTAssertFalse(words.isEmpty)
            for verse in verses where verse.verseKey.surah == surah {
                let row = try XCTUnwrap(rows.first { $0.verseKey == verse.verseKey })
                XCTAssertEqual(scalars(row.arabicText), scalars(verse.arabicText), row.rowKey)
                let letters = Array(row.arabicText.unicodeScalars)
                func coloured(_ ranges: [(UInt32, UInt32)]) -> Set<Int> {
                    Set(ranges.flatMap { Int($0.0)..<Int($0.1) }.filter { letters[$0] != " " })
                }
                let composed = PlayerVerseRows.verseDecoration(
                    text: row.arabicText,
                    words: row.words,
                    decorations: words
                ).spans
                XCTAssertEqual(
                    coloured(composed.tajweed.map { ($0.startChar, $0.endChar) }),
                    coloured(verse.tajweedSpans.map { ($0.startChar, $0.endChar) }),
                    row.rowKey
                )
                XCTAssertEqual(
                    coloured(composed.allahNames.map { ($0.startChar, $0.endChar) }),
                    coloured(verse.allahNameSpans.map { ($0.startChar, $0.endChar) }),
                    row.rowKey
                )
                if row.rowKey == "1:1" {
                    XCTAssertFalse(composed.tajweed.isEmpty)
                    XCTAssertFalse(composed.allahNames.isEmpty)
                }
            }
        }
    }

    func testRewayahDifferencesAndSilahLandOnTheirWords() throws {
        let engine = try makeBundledEngine()
        let rows = try loadedRows(engine, surah: 2, rewayah: .bazzi).verses
        var words: [UInt32: PlayerWordDecoration] = [:]
        for page: UInt16 in 2...5 {
            let diffs = try engine.rawEngine.getPageRewayahDiffs(script: .madani1421, rewayah: .bazzi, pageNumber: page)
            func key(_ verse: BayaanFFI.VerseKey) -> BayaanCoreModels.VerseKey {
                BayaanCoreModels.VerseKey(surah: verse.surah, ayah: verse.ayah)
            }
            let model = PageRewayahDiffsModel(
                pageNumber: page,
                script: .madani1421,
                rewayah: .bazzi,
                wordDiffs: diffs.wordDiffs.map {
                    RewayahWordDiffSpanModel(
                        lineNumber: $0.lineNumber,
                        wordId: $0.wordId,
                        verseKey: key($0.verseKey),
                        position: $0.position,
                        startChar: $0.startChar,
                        endChar: $0.endChar,
                        colorArgb: $0.colorArgb
                    )
                },
                silahSpans: diffs.silahSpans.map {
                    RewayahSilahSpanModel(
                        lineNumber: $0.lineNumber,
                        wordId: $0.wordId,
                        verseKey: key($0.verseKey),
                        position: $0.position,
                        startChar: $0.startChar,
                        endChar: $0.endChar,
                        colorArgb: $0.colorArgb
                    )
                }
            )
            let layout = { try? engine.loadPage(script: .madani1421, rewayah: .bazzi, pageNumber: page) }
            PlayerVerseRows.addDifferences(model, layout: layout, surah: 2, to: &words)
        }

        let rowWords = Dictionary(rows.flatMap(\.words).map { ($0.id, $0.textUthmani) }) { first, _ in first }
        XCTAssertTrue(words.values.contains(where: \.isDifferent))
        var silahLetters: Set<UInt32> = []
        for (id, decoration) in words {
            guard let text = rowWords[id] else { continue }
            let letters = scalars(text)
            for span in decoration.tajweed {
                XCTAssertLessThan(span.startChar, span.endChar)
                XCTAssertLessThanOrEqual(Int(span.endChar), letters.count, text)
                silahLetters.formUnion(letters[Int(span.startChar)..<min(Int(span.endChar), letters.count)])
            }
        }
        // The small waw and small yeh that write the silah.
        XCTAssertTrue(silahLetters.contains(0x06E5), "\(silahLetters.sorted())")
        XCTAssertTrue(silahLetters.contains(0x06E6) || silahLetters.contains(0x06E7), "\(silahLetters.sorted())")
    }
}
