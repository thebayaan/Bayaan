// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class IrabLoadFailureRegressionTests: XCTestCase {
    private struct Unreadable: Error {}

    private func openEngine() throws -> UniFfiBayaanEngine {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_irab_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return engine
    }

    @MainActor
    private func loadedStore(_ source: IrabFailureSource, _ keys: [VerseKey]) throws -> VerseStudyStore {
        let store = VerseStudyStore(
            initialVerseKey: keys[0], hafsKeys: keys, engine: try openEngine(), dataSource: source
        )
        store.loadForVerse()
        return store
    }

    func testOnlyAThrownReadIsAFailure() {
        XCTAssertFalse(StudyRead.fails { [Int]() })
        XCTAssertTrue(StudyRead.fails { () throws -> [Int] in throw Unreadable() })
        XCTAssertFalse(StudyRead.fails { () throws -> [Int] in throw CancellationError() })
    }

    @MainActor
    func testFailedBooksAreNotKeptAndTryAgainLoadsThem() throws {
        let source = IrabFailureSource()
        source.failing = true
        let store = try loadedStore(source, [VerseKey(surah: 2, ayah: 2)])
        store.openScreen(.wordStudy)
        store.selectWordStudyTab(.books)
        XCTAssertEqual(store.wordStudyBooksTab?.loadFailed, true)
        XCTAssertFalse(store.booksTabLoaded)

        source.failing = false
        store.loadBooksTabIfNeeded()
        XCTAssertEqual(store.wordStudyBooksTab?.loadFailed, false)
        XCTAssertEqual(store.wordStudyBooksTab?.books.count, 1)
        XCTAssertTrue(store.booksTabLoaded)

        let reads = source.bookReads
        store.loadBooksTabIfNeeded()
        XCTAssertEqual(source.bookReads, reads)
    }

    @MainActor
    func testVersesWithoutAPassageAreNotAFailure() throws {
        let source = IrabFailureSource()
        source.books = []
        let store = try loadedStore(source, [VerseKey(surah: 2, ayah: 2)])
        store.openScreen(.wordStudy)
        store.selectWordStudyTab(.books)
        XCTAssertEqual(store.wordStudyBooksTab?.loadFailed, false)
        XCTAssertTrue(store.booksTabLoaded)
    }

    @MainActor
    func testTryAgainReadsTheIrabOfTheShownVerse() throws {
        let source = IrabFailureSource()
        source.failing = true
        let store = try loadedStore(source, [VerseKey(surah: 2, ayah: 2)])
        store.openScreen(.wordStudy)
        store.selectWord(position: 2)
        XCTAssertEqual(store.wordStudyWordsTab?.irabLoadFailed, true)

        source.failing = false
        store.retryWordStudyLoad()
        XCTAssertEqual(store.wordStudyWordsTab?.irabLoadFailed, false)
        XCTAssertEqual(store.selectedWordPosition, 2)
        XCTAssertEqual(store.activeScreen, .wordStudy)
    }

    @MainActor
    func testAnotherVerseDoesNotKeepTheFailure() throws {
        let keys = [VerseKey(surah: 2, ayah: 2), VerseKey(surah: 2, ayah: 3)]
        let source = IrabFailureSource()
        source.failing = true
        let store = try loadedStore(source, keys)
        XCTAssertEqual(store.wordStudyWordsTab?.irabLoadFailed, true)

        source.failing = false
        store.selectStudyVerse(keys[1])
        XCTAssertEqual(store.wordStudyWordsTab?.verseKey, keys[1])
        XCTAssertEqual(store.wordStudyWordsTab?.irabLoadFailed, false)
    }
}

/// Answers the two Word Study tabs as a source does whose i'rab cannot be read while `failing`.
private final class IrabFailureSource: MushafStudyDataSource, @unchecked Sendable {
    var failing = false
    var bookReads = 0
    var books = [
        IrabBookPassagesModel(
            bookId: 1,
            bookNameAr: "كتاب",
            authorAr: "مؤلف",
            passages: [IrabPassageModel(id: 1, bookId: 1, bookNameAr: "كتاب", authorAr: "مؤلف", text: "نص")]
        ),
    ]

    func getWordStudyWordsTab(verseKey: VerseKey, language: LanguageCode?) -> WordStudyWordsTabModel {
        WordStudyWordsTabModel(
            verseKey: verseKey,
            wbwWords: getWbwWords(verseKey: verseKey, language: language ?? .en),
            irabLoadFailed: failing
        )
    }

    func getWordStudyBooksTab(verseKeys: [VerseKey]) -> WordStudyBooksTabModel {
        bookReads += 1
        return WordStudyBooksTabModel(verseKeys: verseKeys, books: failing ? [] : books, loadFailed: failing)
    }

    func getWbwWords(verseKey: VerseKey, language: LanguageCode) -> [WbwWord] {
        (1...3).map { position in
            WbwWord(
                id: UInt32(position),
                verseKey: verseKey,
                position: UInt16(position),
                textUthmani: "كلمة",
                translation: "word",
                transliteration: "kalima"
            )
        }
    }

    func getWordStudy(verseKey: VerseKey) -> WordStudyBundleModel {
        WordStudyBundleModel(
            verseKey: verseKey, irabWords: [], irabPassages: [], gharibEntries: [], rasmNotes: [], sources: []
        )
    }

    func getVerseArabicText(verseKey: VerseKey, script: MushafScript, rewayah: RewayahId) -> String { "نص" }
    func getAvailableTranslations() -> [TranslationEditionModel] { [] }
    func getAvailableTafaseer() -> [TafseerEditionModel] { [] }
    func getParallelTranslations(verseKey: VerseKey, editionIds: [String]) -> [VerseTranslationModel] { [] }
    func getSimilarVerses(verseKey: VerseKey) -> [SimilarVerseGroupModel] { [] }
    func getAvailableReciters() -> [ReciterOptionModel] { [] }
    func setVerseHighlight(verseKey: VerseKey, swatchKeyOrHex: String, pageNumber: UInt16?) {}
    func removeHighlight(verseKey: VerseKey) {}
    func buildWbwAudioUrl(verseKey: VerseKey, wordPosition: UInt16, explicitUrl: String?) -> String { "" }

    func getVerseTafseer(verseKey: VerseKey, editionId: String) -> VerseTafseerModel {
        VerseTafseerModel(
            editionId: editionId,
            editionName: "",
            language: "en",
            direction: .ltr,
            surahNumber: verseKey.surah,
            fromAyah: verseKey.ayah,
            toAyah: verseKey.ayah,
            groupVerseKey: verseKey.keyString,
            rawHtml: "",
            plainText: ""
        )
    }

    func getAyahTheme(verseKey: VerseKey) -> AyahThemeInfo {
        AyahThemeInfo(
            verseKey: verseKey,
            themeTitle: "",
            summary: "",
            surahId: verseKey.surah,
            ayahFrom: verseKey.ayah,
            ayahTo: verseKey.ayah,
            tags: [],
            relatedVerses: []
        )
    }

    // The store draws no mushaf page.
    func shapeMushafPage(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        widthPx: Float,
        fontSizePx: Float,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> ShapedPageModel? { nil }
    func getPageDecorations(script: MushafScript, page: UInt16) -> PageDecorationsModel { fatalError("unused") }
    func getPageTajweedSpans(script: MushafScript, page: UInt16, darkMode: Bool) -> [LineTajweedSpansModel] { [] }
    func getPageSpread(script: MushafScript, page: UInt16) -> PageSpreadModel { fatalError("unused") }
    func getVerseByVersePage(
        script: MushafScript,
        rewayah: RewayahId,
        page: UInt16,
        darkMode: Bool,
        tajweedEnabled: Bool
    ) -> ReadingPageProjectionModel { fatalError("unused") }
}
