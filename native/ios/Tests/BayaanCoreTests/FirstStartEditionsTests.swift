// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

/// On the first start the bundled translations and tafseer are installed last. What was opened before that
/// must fill itself when the app is told a second time that its data is there.
final class FirstStartEditionsTests: XCTestCase {
    @MainActor
    func testTheVerseSheetFillsItself() {
        let source = InstallingSource()
        let verse = VerseKey(surah: 2, ayah: 255)
        let store = VerseStudyStore(
            initialVerseKey: verse, hafsKeys: [verse], engine: PreviewBayaanEngine(), dataSource: source
        )
        store.loadForVerse()
        store.openScreen(.translation)
        XCTAssertEqual(store.shownTranslations.filter { !$0.text.isEmpty }, [])
        XCTAssertTrue(store.availableTafaseer.isEmpty)

        source.isInstalled = true
        store.reloadContentEditions()
        XCTAssertEqual(store.shownTranslations.map(\.text), ["Translation of 2:255"])
        XCTAssertEqual(store.availableTranslations.map(\.identifier), ["clear-quran"])
        XCTAssertEqual(store.availableTafaseer.map(\.identifier), ["169"])
        XCTAssertEqual(store.tafseer?.plainText, "Tafseer of 2:255")
        XCTAssertEqual(store.activeScreen, .translation)
    }

    /// The list's rows are built once for one key, so the second event has to change it.
    @MainActor
    func testTheListBuildsItsRowsAgain() async {
        let source = InstallingSource()
        let build: ReadingListRowLoader.Build = { page, key, _ in
            let verse = VerseKey(surah: 2, ayah: page)
            let row = VerseByVerseRowItem(
                verseKey: verse,
                arabicText: "",
                translations: ReadingListRowBuilder.translations(of: [verse], key: key) {
                    source.getParallelTranslations(verseKey: $0, editionIds: $1)
                },
                wbwWords: [],
                isSurahStart: false,
                showBismillah: false
            )
            return ReadingListPageContent(rows: [row], shadedThemeVerses: [])
        }
        let loader = ReadingListRowLoader()
        func show(dataRevision: Int) async {
            loader.configure(key: Self.key(dataRevision: dataRevision), build: build)
            loader.focus(on: 5, radius: 0, totalPages: 604)
            await loader.waitUntilIdle()
        }

        await show(dataRevision: 1)
        XCTAssertEqual(loader.rows(on: 5).first?.translations.map(\.text), [])

        source.isInstalled = true
        await show(dataRevision: 1)
        XCTAssertEqual(loader.rows(on: 5).first?.translations.map(\.text), [])
        await show(dataRevision: 2)
        XCTAssertEqual(loader.rows(on: 5).first?.translations.map(\.text), ["Translation of 2:5"])
    }

    private static func key(dataRevision: Int) -> ReadingListContentKey {
        ReadingListContentKey(
            script: .madani1405,
            rewayah: .hafs,
            totalPages: 604,
            isDark: false,
            tajweedEnabled: false,
            showThemes: false,
            translationIds: ["clear-quran"],
            language: .en,
            showTransliteration: false,
            showInlineWords: false,
            dataRevision: dataRevision
        )
    }
}

/// Has no edition until `isInstalled`.
private final class InstallingSource: MushafStudyDataSource, @unchecked Sendable {
    private let lock = NSLock()
    private var installed = false

    var isInstalled: Bool {
        get { lock.withLock { installed } }
        set { lock.withLock { installed = newValue } }
    }

    func getAvailableTranslations() -> [TranslationEditionModel] {
        guard isInstalled else { return [] }
        return [TranslationEditionModel(
            identifier: "clear-quran", name: "The Clear Quran", englishName: "The Clear Quran", language: "en"
        )]
    }

    func getAvailableTafaseer() -> [TafseerEditionModel] {
        guard isInstalled else { return [] }
        return [TafseerEditionModel(
            identifier: "169", name: "Ibn Kathir", englishName: "Ibn Kathir", language: "en", direction: .ltr
        )]
    }

    func getParallelTranslations(verseKey: VerseKey, editionIds: [String]) -> [VerseTranslationModel] {
        guard isInstalled, editionIds.contains("clear-quran") else { return [] }
        return [VerseTranslationModel(
            editionId: "clear-quran",
            editionName: "The Clear Quran",
            language: "en",
            direction: .ltr,
            verseKey: verseKey,
            text: "Translation of \(verseKey.keyString)"
        )]
    }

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
            plainText: isInstalled ? "Tafseer of \(verseKey.keyString)" : ""
        )
    }

    func getWbwWords(verseKey: VerseKey, language: LanguageCode) -> [WbwWord] { [] }

    func getWordStudy(verseKey: VerseKey) -> WordStudyBundleModel {
        WordStudyBundleModel(
            verseKey: verseKey, irabWords: [], irabPassages: [], gharibEntries: [], rasmNotes: [], sources: []
        )
    }

    func getVerseArabicText(verseKey: VerseKey, script: MushafScript, rewayah: RewayahId) -> String { "نص" }
    func getSimilarVerses(verseKey: VerseKey) -> [SimilarVerseGroupModel] { [] }
    func getAvailableReciters() -> [ReciterOptionModel] { [] }
    func setVerseHighlight(verseKey: VerseKey, swatchKeyOrHex: String, pageNumber: UInt16?) {}
    func removeHighlight(verseKey: VerseKey) {}
    func buildWbwAudioUrl(verseKey: VerseKey, wordPosition: UInt16, explicitUrl: String?) -> String { "" }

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
