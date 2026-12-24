import BayaanCoreModels
import Foundation
import Observation

/// Drill-in screens inside Bayaan's exact `origin/develop` `VerseActionsSheetView`.
///
/// - `.menu` presents the 4 stacked grouped cards (`LISTEN`, `STUDY`, `EXPLORE`, `SHARE`).
/// - `.wordStudy` hosts BOTH internal tabs (`'words'` & `'books'` classical I'rab).
/// - `.similarVerses` (`'similar'` / `matching-ayah.db`) and `.sharedPhrases` (`'phrases'` / `mutashabihat.db`)
///   are strictly TWO DISTINCT screens matching `origin/develop`.
/// - RFC-018 `community-reflections` is intentionally omitted.
public enum VerseSheetScreen: String, CaseIterable, Hashable, Sendable, Identifiable {
    case menu
    case highlight
    case note
    case share
    case translation
    case tafseer
    case theme
    case wordByWord
    case wordStudy
    case rootSearch
    case similarVerses
    case sharedPhrases

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .menu: return ""
        case .highlight: return "Highlight"
        case .note: return "Add Note"
        case .share: return "Share"
        case .translation: return "Translation"
        case .tafseer: return "Tafseer"
        case .theme: return "Theme"
        case .wordByWord: return "Word by Word"
        case .wordStudy: return "Word Study"
        case .rootSearch: return "Root Search"
        case .similarVerses: return "Similar Verses"
        case .sharedPhrases: return "Shared Phrases"
        }
    }

    public func localizedTitle(
        engine: (any BayaanEngineProtocol)? = nil,
        language: LanguageCode
    ) -> String {
        switch self {
        case .menu:
            return ""
        case .highlight:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.highlight", engine: engine, language: language, en: "Highlight", ar: "تظليل")
        case .note:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.addNote", engine: engine, language: language, en: "Add Note", ar: "إضافة ملاحظة")
        case .share:
            return BayaanPlayerStudyL10n.t("common:actions.share", engine: engine, language: language, en: "Share", ar: "مشاركة")
        case .translation:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.translation", engine: engine, language: language, en: "Translation", ar: "الترجمة")
        case .tafseer:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.tafseer", engine: engine, language: language, en: "Tafseer", ar: "التفسير")
        case .theme:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.theme", engine: engine, language: language, en: "Theme", ar: "الموضوع")
        case .wordByWord:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.wordByWord", engine: engine, language: language, en: "Word by Word", ar: "كلمة بكلمة")
        case .wordStudy:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.wordStudy", engine: engine, language: language, en: "Word Study", ar: "دراسة الكلمات")
        case .rootSearch:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.rootSearch", engine: engine, language: language, en: "Root search", ar: "البحث بالجذر")
        case .similarVerses:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.similarVerses", engine: engine, language: language, en: "Similar Verses", ar: "آيات متشابهة")
        case .sharedPhrases:
            return BayaanPlayerStudyL10n.t("sheets:verseActions.sharedPhrases", engine: engine, language: language, en: "Shared Phrases", ar: "عبارات مشتركة")
        }
    }

    /// True for full-height (85% detent) exploration screens (`origin/develop` `isFullScreen`).
    public var isFullHeight: Bool {
        switch self {
        case .translation, .tafseer, .theme, .wordByWord, .wordStudy, .rootSearch:
            return true
        case .menu, .highlight, .note, .share, .similarVerses, .sharedPhrases:
            return false
        }
    }

    public static func from(initialScreen: VerseActionsInitialScreen) -> (screen: VerseSheetScreen, tab: WordStudyInternalTab) {
        switch initialScreen {
        case .hub: return (.menu, .words)
        case .words: return (.wordStudy, .words)
        case .books: return (.wordStudy, .books)
        case .wbw: return (.wordByWord, .words)
        case .translation: return (.translation, .words)
        case .tafseer: return (.tafseer, .words)
        case .theme: return (.theme, .words)
        case .similar: return (.similarVerses, .words)
        case .phrases: return (.sharedPhrases, .words)
        case .highlight: return (.highlight, .words)
        case .note: return (.note, .words)
        case .share: return (.share, .words)
        case .root: return (.rootSearch, .words)
        }
    }
}

/// Finds the names of Allah in a verse text (Rust `find_text_allah_name_spans`). A data source that
/// does adds the divine-name colour to the sheet's verse preview.
public protocol VerseTextAllahNameSource {
    func allahNameSpans(inText text: String) -> [AllahNameSpanModel]
}

/// Authoritative `@Observable` state controller driving `VerseActionsSheetView` and all
/// `origin/develop` Study screens (`Translation`, `Tafseer`, `Theme`, `Word by Word`,
/// `Word Study ['words' + 'books']`, `Root Search`, `Similar Verses`, `Shared Phrases`).
///
/// Backed 100% by Rust `BayaanEngineProtocol` + `MushafStudyDataSource` (zero dead Swift fallback helpers).
@MainActor
@Observable
public final class VerseStudyStore {
    public let engine: any BayaanEngineProtocol
    public let dataSource: (any MushafStudyDataSource)?

    // MARK: - Selection & Mode Context

    public var verseKey: VerseKey
    public var rewayah: RewayahId
    public var unitKeys: [String]
    public var hafsKeys: [VerseKey]
    public var rangeLabel: String
    /// True for unnumbered Fatiha Basmala (`1:0`) opened from Reading List / Player QuranView:
    /// opens strictly on Word Study (`'words'`) + Root Search; menu is NEVER shown; Back closes sheet.
    public let wordStudyOnly: Bool

    public var activeScreen: VerseSheetScreen
    public var wordStudyTab: WordStudyInternalTab
    public var wordStudyShowAll: Bool = false
    public var wordStudyFromWbw: Bool = false

    // MARK: - Verse Text, Translations & Tafseer

    public var arabicText: String = ""
    public var verseArabicByKey: [VerseKey: String] = [:]
    /// The selected verses of a rewayah other than Hafs, each with its own text. Empty for Hafs.
    private(set) var selectedRewayahVerses: [SelectedRewayahVerse] = []
    /// How many verses of a rewayah other than Hafs the selection holds; 0 for Hafs or before loading.
    private var selectedUnitCount = 0
    public var verseTransliteration: String = ""
    public var translations: [VerseTranslationModel] = []
    public var availableTranslations: [TranslationEditionModel] = []
    public var selectedTranslationIds: [String]
    public var tafseer: VerseTafseerModel?
    public var availableTafaseer: [TafseerEditionModel] = []
    public var selectedTafseerId: String = "169"

    // MARK: - Translation & Tafseer Pager

    /// The verse the Translation and Tafseer screens show. The two screens page on their own, so the
    /// selection that Bookmark, Note, Copy and Play act on never moves with them.
    private(set) var pagerPage: VersePagerPage?
    private var pagerTranslations: [VerseTranslationModel] = []
    private var pagerArabicText: String = ""
    /// The shown page in the editions that are not selected, which the Translation screen lists below
    /// the selected ones; empty on every other screen.
    private(set) var shownOtherTranslations: [VerseTranslationModel] = []

    // MARK: - Word Study ('words' & lazy 'books'), WBW, Readings & Sources

    /// The words of `verseKey` that Word Study steps through: all of them, or in another rewayah those of
    /// the selected verses.
    public var wbwWords: [WbwWord] = []
    /// All words of `verseKey`, which Word by Word shows.
    private(set) var verseWbwWords: [WbwWord] = []
    /// The words of every selected Hafs verse, in reading order. Empty when there is only one.
    private var selectionStudyWords: [StudyWordPosition] = []
    public var wordStudy: WordStudyBundleModel?
    public var wordStudyWordsTab: WordStudyWordsTabModel?
    public var wordStudyBooksTab: WordStudyBooksTabModel?
    public private(set) var booksTabLoaded: Bool = false
    public var rewayahReadings: [WordReadingSlotModel] = []
    public var gharibSources: [WordStudySourceModel] = []
    public var rasmSources: [WordStudySourceModel] = []
    public var selectedWordPosition: UInt16?
    /// Word by Word of one verse that spans several Hafs verses: the words of each. Empty otherwise.
    private(set) var wordByWordParts: [WordByWordPart] = []

    // MARK: - Root Search (Opened from WordCard Morphology Root Chip)

    public var rootTarget: RootSearchTarget?
    public var matchedRoot: QuranRootModel?
    public var rootLemmas: [QuranRootLemmaModel] = []
    public var selectedRootLemma: String?
    public var selectedRootLemmaId: UInt32?
    public var rootSearchHits: [SearchHit] = []
    public private(set) var rootSearchState: RootSearchState = .done
    @ObservationIgnored public private(set) var rootSearchTask: Task<Void, Never>?

    // MARK: - Two Distinct Similarity Screens ('similar' vs 'phrases') & Theme

    public var hasSimilarVerses: Bool = false
    public var similarVerseMatches: [SimilarVerseMatchModel] = []
    public var hasSharedPhrases: Bool = false
    public var sharedPhraseGroups: [SharedPhraseGroupModel] = []
    /// Arabic text of each shared phrase, keyed by `phraseId`.
    public private(set) var sharedPhraseTexts: [UInt32: String] = [:]
    public var similarArabicPreviews: [VerseKey: String] = [:]
    public var ayahTheme: AyahThemeInfo?

    // MARK: - Annotations & UI State

    public var isBookmarked: Bool = false
    public var activeHighlight: VerseHighlight?
    public var existingNote: VerseNote?
    public var noteDraft: String = ""
    public var fontScale: Float = 1.0
    public var isLoading: Bool = false
    public var surahs: [SurahMeta] = []

    // MARK: - Cached Rust Tajweed Spans (Zero Pure-Swift Tajweed Parsing)

    private var cachedTajweedSpansByKey: [String: [LineTajweedSpanModel]] = [:]

    // MARK: - Derived Properties

    /// Whether several verses are selected, counted in the shown rewayah: one of its verses that spans
    /// two Hafs verses is no range.
    public var isRange: Bool {
        if rewayah != .hafs {
            if selectedUnitCount > 0 { return selectedUnitCount > 1 }
            if !unitKeys.isEmpty { return unitKeys.count > 1 }
        }
        return hafsKeys.count > 1 || unitKeys.count > 1
    }

    /// First Hafs verse key of the active selection (`2:1` for `2:1–3` or merged Warsh `2:1`).
    public var selectionStartVerse: VerseKey {
        hafsKeys.first ?? verseKey
    }

    /// Last Hafs verse key of the active selection (`2:3` for `2:1–3`, `2:2` for merged Warsh `2:1`).
    public var selectionEndVerse: VerseKey {
        hafsKeys.last ?? verseKey
    }

    /// All Hafs verse keys represented by the active selection (`hafsKeys` when it includes `verseKey`, else `[verseKey]`).
    public var effectiveSelectionKeys: [VerseKey] {
        hafsKeys.contains(verseKey) ? hafsKeys : [verseKey]
    }

    public var surahTitle: String {
        localizedSurahTitle(language: engine.currentLanguage())
    }

    public func localizedSurahTitle(language: LanguageCode) -> String {
        if let surah = surahs.first(where: { $0.id == verseKey.surah }) {
            return M5Formatting.surahDisplayName(surah, language: language)
        }
        return BayaanPlayerStudyL10n.surahNumberLabel(verseKey.surah, engine: engine, language: language)
    }

    public var confirmedRasmNotes: [RasmNoteModel] {
        let notes = wordStudyWordsTab?.rasmNotes ?? wordStudy?.rasmNotes ?? []
        return notes.filter { $0.basis.isShown }
    }

    /// Gharib-only source citation lookup keyed by `gharib-v1.db` source ID.
    /// Kept isolated from `rasmSources` because each SQLite DB starts `sources.id` at `1`.
    public var gharibSourcesById: [UInt32: WordStudySourceModel] {
        Dictionary(gharibSources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Rasm-only source citation lookup keyed by `rasm-v1.db` source ID.
    /// Kept isolated from `gharibSources` because each SQLite DB starts `sources.id` at `1`.
    public var rasmSourcesById: [UInt32: WordStudySourceModel] {
        Dictionary(rasmSources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Verse reference under the title: the page of the pager screens, otherwise the selection.
    var shownLabel: String {
        pagerPage?.label ?? rangeLabel
    }

    var shownArabicText: String {
        pagerPage == nil ? arabicText : pagerArabicText
    }

    var shownTranslations: [VerseTranslationModel] {
        pagerPage == nil ? translations : pagerTranslations
    }

    /// The first translation of the whole selection, as one paragraph.
    public var primaryTranslationText: String? {
        translations.first?.text
    }

    /// True when pressing Back should dismiss the sheet (`origin/develop` `backCloses`).
    public var backClosesSheet: Bool {
        activeScreen == .menu || (wordStudyOnly && activeScreen == .wordStudy)
    }

    public var orderedWordPositions: [UInt16] {
        let fromWbw = wbwWords.map(\.position)
        if !fromWbw.isEmpty { return fromWbw }
        let fromIrab = Set((wordStudyWordsTab?.irabWords ?? wordStudy?.irabWords ?? []).map(\.position)).sorted()
        return fromIrab
    }

    public init(
        initialVerseKey: VerseKey,
        initialWordPosition: UInt16? = nil,
        initialSelectedTranslationIds: [String] = ["saheeh"],
        rewayah: RewayahId = .hafs,
        initialScreen: VerseActionsInitialScreen? = nil,
        wordStudyOnly: Bool = false,
        unitKeys: [String] = [],
        hafsKeys: [VerseKey] = [],
        rangeLabel: String? = nil,
        engine: any BayaanEngineProtocol,
        dataSource: (any MushafStudyDataSource)? = nil
    ) {
        self.verseKey = initialVerseKey
        self.rewayah = rewayah
        self.wordStudyOnly = wordStudyOnly
        // A Hafs key is not a verse number of another rewayah, so it is no unit key there.
        self.unitKeys = unitKeys.isEmpty && !wordStudyOnly && rewayah == .hafs
            ? [initialVerseKey.keyString]
            : unitKeys
        self.hafsKeys = hafsKeys.isEmpty ? [initialVerseKey] : hafsKeys
        self.rangeLabel = rangeLabel ?? initialVerseKey.keyString
        self.selectedWordPosition = initialWordPosition
        self.selectedTranslationIds = initialSelectedTranslationIds.isEmpty ? ["saheeh"] : initialSelectedTranslationIds
        self.engine = engine
        self.dataSource = dataSource
        self.surahs = engine.surahs()

        if wordStudyOnly {
            self.activeScreen = .wordStudy
            self.wordStudyTab = .words
        } else if let initialScreen {
            let mapped = VerseSheetScreen.from(initialScreen: initialScreen)
            self.activeScreen = mapped.screen
            self.wordStudyTab = mapped.tab
        } else if initialWordPosition != nil {
            self.activeScreen = .wordStudy
            self.wordStudyTab = .words
        } else {
            self.activeScreen = .menu
            self.wordStudyTab = .words
        }

        self.selectedTafseerId = Self.savedTafseerId(in: engine)
    }

    private static func savedTafseerId(in engine: any BayaanEngineProtocol) -> String {
        if let savedId = (try? engine.getAppSettings())?.activeTafseerId, !savedId.isEmpty {
            return savedId
        }
        // Empty when every tafseer was removed, so none is selected.
        return (try? engine.getPreference(key: activeTafseerClearedKey)) == "1" ? "" : "169"
    }

    /// Set by `AppSettingsStore` when the reader removes every tafseer.
    private static let activeTafseerClearedKey = "settings.activeTafseerCleared"

    public convenience init(
        payload: VerseSelectionPayload,
        initialSelectedTranslationIds: [String] = ["saheeh"],
        engine: any BayaanEngineProtocol,
        dataSource: (any MushafStudyDataSource)? = nil
    ) {
        self.init(
            initialVerseKey: payload.verseKey,
            initialWordPosition: payload.wordPosition,
            initialSelectedTranslationIds: initialSelectedTranslationIds,
            rewayah: payload.rewayah,
            initialScreen: payload.initialScreen,
            wordStudyOnly: payload.wordStudyOnly,
            unitKeys: payload.unitKeys,
            hafsKeys: payload.hafsKeys,
            rangeLabel: payload.rangeLabel,
            engine: engine,
            dataSource: dataSource
        )
    }

    // MARK: - Rust Data Loading (Zero Dead Fallback Helpers)

    public func loadForVerse(
        _ targetKey: VerseKey? = nil,
        script: MushafScript = .madani1421,
        rewayah overrideRewayah: RewayahId? = nil,
        language: LanguageCode? = nil
    ) {
        let key = targetKey ?? verseKey
        let resolvedRewayah = overrideRewayah ?? self.rewayah
        let leavesSelection = key != verseKey && !hafsKeys.contains(key)
        if leavesSelection || resolvedRewayah != self.rewayah {
            pagerPage = nil
        }
        verseKey = key
        self.rewayah = resolvedRewayah
        if leavesSelection {
            // Another verse was opened: marks, text and label must not stay on the old selection.
            selectHafsVerse(key)
        }
        isLoading = true

        let resolvedLang = language ?? engine.currentLanguage()

        // 1. Arabic text across the selected verse(s) directly from Rust
        var arabicMap: [VerseKey: String] = [:]
        let keysToRead = effectiveSelectionKeys
        for vk in keysToRead {
            arabicMap[vk] = hafsVerseArabicText(vk, script: script)
        }
        verseArabicByKey = arabicMap
        let selection = annotationAnchors()
        let units = selectedRewayahUnits(selection)
        selectedUnitCount = units.count
        selectedRewayahVerses = rewayahVerses(of: units)
        if let unitLabel = SelectedRewayahVerse.rangeLabel(of: units) {
            // The rewayah's own verses: only their words, under their own numbers.
            rangeLabel = unitLabel
            arabicText = selectedRewayahVerses.map(\.text).joined(separator: " ")
        } else {
            arabicText = keysToRead.compactMap { arabicMap[$0] }.filter { !$0.isEmpty }.joined(separator: " ")
        }
        cachedTajweedSpansByKey.removeAll()

        // 2. Translations & Tafaseer catalogs + active entries aggregated across all selected Hafs keys
        availableTranslations = dataSource?.getAvailableTranslations() ?? []
        availableTafaseer = dataSource?.getAvailableTafaseer() ?? []
        translations = loadAggregatedTranslations(for: keysToRead, editionIds: selectedTranslationIds)
        reloadTafseer()

        // 3. Word Study `'words'` tab payload directly from Rust (`getWordStudyWordsTab`)
        let wordsTab = dataSource?.getWordStudyWordsTab(verseKey: key, language: resolvedLang)
        wordStudyWordsTab = wordsTab
        if let wordsTab, !wordsTab.wbwWords.isEmpty {
            verseWbwWords = wordsTab.wbwWords
        } else {
            verseWbwWords = allWbwWords(of: key, language: resolvedLang)
        }
        wbwWords = studyWords(verseWbwWords, of: key, units: units)
        rewayahReadings = wordsTab?.rewayahReadings ?? (dataSource?.getVerseReadings(verseKey: key) ?? [])
        if resolvedRewayah == .hafs {
            if keysToRead.count <= 1 {
                verseTransliteration = (wordsTab?.transliteration.isEmpty == false)
                    ? wordsTab!.transliteration
                    : (dataSource?.getVerseTransliteration(verseKey: key) ?? "")
            } else {
                var seenKeys: Set<VerseKey> = []
                let parts = keysToRead
                    .filter { seenKeys.insert($0).inserted }
                    .map { (dataSource?.getVerseTransliteration(verseKey: $0) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                verseTransliteration = parts.joined(separator: " ")
            }
        } else {
            verseTransliteration = ""
        }

        gharibSources = dataSource?.getGharibSources() ?? []
        rasmSources = dataSource?.getRasmSources() ?? []

        if let wordsTab {
            wordStudy = WordStudyBundleModel(
                verseKey: key,
                irabWords: wordsTab.irabWords,
                irabPassages: wordStudyBooksTab?.books.flatMap(\.passages) ?? [],
                gharibEntries: wordsTab.gharibEntries,
                rasmNotes: wordsTab.rasmNotes,
                sources: gharibSources + rasmSources
            )
        } else {
            wordStudy = dataSource?.getWordStudy(verseKey: key)
        }

        if selectedWordPosition == nil || !orderedWordPositions.contains(selectedWordPosition!) {
            selectedWordPosition = orderedWordPositions.first
        }
        selectionStudyWords = keysToRead.count > 1
            ? keysToRead.flatMap { wordPositions(of: $0, units: units, language: resolvedLang) }
            : []

        // 4. Separate `'similar'` (matching-ayah) & `'phrases'` (mutashabihat) availability gates
        //    QUL similarity is single whole Hafs verse only (`origin/develop` contract).
        if !wordStudyOnly && isOneWholeHafsVerse(units), let ds = dataSource {
            hasSimilarVerses = ds.hasSimilarVerses(verseKey: key)
            hasSharedPhrases = ds.hasSharedPhrases(verseKey: key)
        } else {
            hasSimilarVerses = false
            hasSharedPhrases = false
        }
        similarVerseMatches = []
        sharedPhraseGroups = []
        sharedPhraseTexts = [:]
        similarArabicPreviews = [:]

        wordByWordParts = !isRange && keysToRead.count > 1
            ? keysToRead.map { wordByWordPart(of: $0, language: resolvedLang) }
            : []

        // 5. Ayah Theme from Rust (no hardcoded Swift fallback catalog)
        if let rawTheme = dataSource?.getAyahTheme(verseKey: key), !rawTheme.themeTitle.isEmpty {
            ayahTheme = rawTheme
        } else {
            ayahTheme = nil
        }

        // 6. User Annotations from Rust UserDb (flat 1-tap bookmarks, rewayah-aware highlights & multi-verse notes preserving split anchors)
        let multiNotes = notes(for: selection)
        verseNotes = multiNotes
        activeNoteId = nil
        noteDraft = ""
        if let latest = multiNotes.first {
            existingNote = VerseNote(
                id: latest.id,
                verseKey: key,
                body: latest.content,
                tags: latest.tags,
                updatedAtMs: latest.updatedAtMs
            )
        } else if let legacy = engine.getNote(for: key), !legacy.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            existingNote = legacy
        } else {
            existingNote = nil
        }

        let verses = verseSelections(of: selection)
        let flatBookmarks = (try? engine.listFlatBookmarks()) ?? []
        if !flatBookmarks.isEmpty {
            isBookmarked = !verses.isEmpty && verses.allSatisfy { Self.isBookmarked($0, in: flatBookmarks) }
        } else {
            let allBookmarks = engine.listBookmarks()
            isBookmarked = keysToRead.allSatisfy { vk in allBookmarks.contains { $0.verseKey == vk } }
        }
        activeHighlight = resolveActiveHighlight(
            for: key,
            selection: verses.first ?? selection,
            rewayah: resolvedRewayah
        )

        // 7. If opened directly on a lazily-loaded sub-screen, fetch its data now
        booksTabLoaded = false
        wordStudyBooksTab = nil
        if activeScreen == .wordStudy && wordStudyTab == .books {
            loadBooksTabIfNeeded()
        } else if activeScreen == .similarVerses {
            loadSimilarVerses(script: script)
        } else if activeScreen == .sharedPhrases {
            loadSharedPhrases(script: script)
        }
        updatePager(script: script)

        isLoading = false
    }

    /// Similar Verses and Shared Phrases are kept per Hafs verse, so they belong to a selection only when
    /// it is exactly one whole Hafs verse (`qulVerseKey`).
    private func isOneWholeHafsVerse(_ units: [VerseUnitModel]) -> Bool {
        guard !isRange, effectiveSelectionKeys.count == 1 else { return false }
        guard let unit = units.first else { return true }
        return unit.hafsKeys.count == 1 && pager.page(of: unit).dividedVerses.isEmpty
    }

    private func wordByWordPart(of key: VerseKey, language: LanguageCode) -> WordByWordPart {
        WordByWordPart(
            verseKey: key,
            words: allWbwWords(of: key, language: language),
            wordStudy: dataSource?.getWordStudy(verseKey: key)
        )
    }

    private func allWbwWords(of key: VerseKey, language: LanguageCode) -> [WbwWord] {
        dataSource?.getWbwWords(verseKey: key, language: language)
            ?? engine.wbwForVerse(verseKey: key, language: language)
    }

    /// The words of a Hafs verse that belong to the selected verses (`units`, empty for Hafs).
    private func studyWords(_ words: [WbwWord], of key: VerseKey, units: [VerseUnitModel]) -> [WbwWord] {
        guard !units.isEmpty else { return words }
        let surahUnits = (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: key.surah)) ?? []
        let slots = WordStudySequence.heldSlots(of: key, selected: units, surahUnits: surahUnits)
        return WordStudySequence.words(words, of: key, in: slots)
    }

    private func wordPositions(
        of key: VerseKey,
        units: [VerseUnitModel],
        language: LanguageCode
    ) -> [StudyWordPosition] {
        let positions = key == verseKey
            ? orderedWordPositions
            : studyWords(allWbwWords(of: key, language: language), of: key, units: units).map(\.position)
        return positions.map { StudyWordPosition(verseKey: key, position: $0) }
    }

    /// Text of the words of one Hafs verse in the shown rewayah.
    private func hafsVerseArabicText(_ key: VerseKey, script: MushafScript) -> String {
        dataSource?.getVerseArabicText(verseKey: key, script: script, rewayah: rewayah)
            ?? (try? engine.verseArabicText(rewayah: rewayah, verseKey: key))
            ?? ""
    }

    // MARK: - Lazily Loaded Study Screens ('books', 'similar', 'phrases', 'root')

    /// Lazily loads classical I'rab books across all selected verses (`origin/develop` `useIrabBooks`).
    public func loadBooksTabIfNeeded() {
        guard !booksTabLoaded else { return }
        booksTabLoaded = true
        let targetKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        let tab = dataSource?.getWordStudyBooksTab(verseKeys: targetKeys)
            ?? WordStudyBooksTabModel(verseKeys: targetKeys, books: [])
        wordStudyBooksTab = tab
        if let existing = wordStudy {
            wordStudy = WordStudyBundleModel(
                verseKey: existing.verseKey,
                irabWords: existing.irabWords,
                irabPassages: tab.books.flatMap(\.passages),
                gharibEntries: existing.gharibEntries,
                rasmNotes: existing.rasmNotes,
                sources: existing.sources
            )
        }
    }

    /// Loads `'similar'` (`matching-ayah.db`) matches distinct from `'phrases'`.
    public func loadSimilarVerses(minScore: UInt16 = 0, script: MushafScript = .madani1421) {
        guard let ds = dataSource else { return }
        let matches = ds.getSimilarVerseMatches(verseKey: verseKey, minScore: minScore)
            .filter { $0.matchedVerseKey != verseKey }
        similarVerseMatches = matches
        hasSimilarVerses = !matches.isEmpty
        // At most 31 (the refrain verses of surah 55), and the cards cannot load their own.
        populateArabicPreviews(for: matches.map(\.matchedVerseKey), script: script)
    }

    /// Loads `'phrases'` (`mutashabihat.db`) shared phrase groups distinct from `'similar'`.
    public func loadSharedPhrases(script: MushafScript = .madani1421) {
        guard let ds = dataSource else { return }
        let groups = ds.getSharedPhrases(verseKey: verseKey)
        sharedPhraseGroups = groups
        sharedPhraseTexts = Dictionary(
            groups.map { group in
                let text = SharedPhraseText.join(
                    slots: ds.getMushafWordSlots(verseKey: group.sourceVerseKey, rewayah: rewayah),
                    sourceVerse: group.sourceVerseKey,
                    from: group.sourceFrom,
                    to: group.sourceTo,
                    rewayah: rewayah
                )
                return (group.phraseId, text)
            },
            uniquingKeysWith: { first, _ in first }
        )
        hasSharedPhrases = groups.contains { g in g.matches.contains { $0.matchedVerseKey != verseKey } }
        let previewKeys = groups.flatMap(\.matches)
            .map(\.matchedVerseKey)
            .filter { $0 != verseKey }
        populateArabicPreviews(for: Array(previewKeys.prefix(30)), script: script)
    }

    public func arabicPreview(for target: VerseKey, script: MushafScript = .madani1421) -> String {
        if let cached = similarArabicPreviews[target] {
            return cached
        }
        let text = dataSource?.getVerseArabicText(verseKey: target, script: script, rewayah: rewayah)
            ?? ((try? engine.verseArabicText(rewayah: rewayah, verseKey: target)) ?? "")
        if !text.isEmpty {
            similarArabicPreviews[target] = text
        }
        return text
    }

    private func populateArabicPreviews(for keys: [VerseKey], script: MushafScript) {
        for vk in keys where similarArabicPreviews[vk] == nil {
            let text = dataSource?.getVerseArabicText(verseKey: vk, script: script, rewayah: rewayah)
                ?? ((try? engine.verseArabicText(rewayah: rewayah, verseKey: vk)) ?? "")
            if !text.isEmpty {
                similarArabicPreviews[vk] = text
            }
        }
    }

    // MARK: - Root Search (Opened from Word Study Morphology Root Chip)

    /// Opens Root Search strictly via Rust's morphological root/lemma postings index
    /// (`searchRoot` / `searchRootById`) so all morphological derivatives (e.g. الرحمن/الرحيم/يرحم for "ر ح م")
    /// are returned accurately rather than collapsing into a plain-text substring query.
    public func openRootSearch(root: String, initialLemma: String? = nil) {
        let cleanedRoot = root.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedRoot.isEmpty else { return }
        rootTarget = RootSearchTarget(
            root: cleanedRoot,
            initialLemma: initialLemma,
            returnVerseKey: verseKey,
            returnWordPosition: selectedWordPosition
        )
        selectedRootLemma = nil
        selectedRootLemmaId = nil
        matchedRoot = nil
        rootLemmas = []
        rootSearchHits = []
        activeScreen = .rootSearch

        guard let ds = dataSource else {
            rootSearchHits = engine.searchQuran(query: cleanedRoot, limit: 40, offset: 0)
            return
        }
        rootSearchState = .searching
        runRootLookup {
            try RootLookup.find(root: cleanedRoot, initialLemma: initialLemma, in: ds)
        } publish: { store, found in
            store.matchedRoot = found.root
            store.rootLemmas = found.lemmas
            store.selectedRootLemma = found.selectedLemma
            store.selectedRootLemmaId = found.selectedLemmaId
            store.rootSearchHits = found.hits
        }
    }

    /// Runs one root lookup off the main actor; a newer lookup drops the answer of an older one. A
    /// lookup that fails publishes nothing, so the screen says that it failed, not that there is no root.
    func runRootLookup(
        _ lookup: @escaping @Sendable () throws -> RootLookup,
        publish: @escaping @MainActor (VerseStudyStore, RootLookup) -> Void
    ) {
        rootSearchTask?.cancel()
        rootSearchTask = Task { [weak self] in
            let answer = await Task.detached(priority: .userInitiated) { Result { try lookup() } }.value
            guard !Task.isCancelled, let self else { return }
            switch answer {
            case .success(let found):
                publish(self, found)
                self.rootSearchState = .done
            case .failure:
                self.rootSearchState = .failed
            }
        }
    }

    public func filterRootByLemma(_ lemma: String?) {
        let trimmed = lemma?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else {
            filterRootByLemmaId(nil, lemmaText: nil)
            return
        }
        if let matched = RootLookup.lemma(named: trimmed, in: rootLemmas) {
            filterRootByLemmaId(matched.id, lemmaText: matched.lemma ?? trimmed)
            return
        }
        selectedRootLemma = trimmed
        selectedRootLemmaId = nil
        if let ds = dataSource, let rootId = matchedRoot?.id {
            runRootLookup {
                try RootLookup.filter(rootId: rootId, lemmaId: nil, rootText: nil, in: ds)
            } publish: { store, found in
                store.rootSearchHits = found.hits
            }
        } else {
            rootSearchHits = engine.searchQuran(query: trimmed, limit: 40, offset: 0)
        }
    }

    public func filterRootByLemmaId(_ lemmaId: UInt32?, lemmaText: String? = nil) {
        selectedRootLemmaId = lemmaId
        if let lemmaId {
            selectedRootLemma = lemmaText ?? rootLemmas.first(where: { $0.id == lemmaId })?.lemma
        } else {
            selectedRootLemma = nil
        }

        guard let ds = dataSource else {
            if let q = selectedRootLemma ?? rootTarget?.root {
                rootSearchHits = engine.searchQuran(query: q, limit: 40, offset: 0)
            }
            return
        }

        // The old hits stay until the answer is there.
        let rootId = matchedRoot?.id
        let rootText = rootTarget?.root
        runRootLookup {
            try RootLookup.filter(rootId: rootId, lemmaId: lemmaId, rootText: rootText, in: ds)
        } publish: { store, found in
            store.rootSearchHits = found.hits
            if let root = found.root { store.matchedRoot = root }
            if !found.lemmas.isEmpty { store.rootLemmas = found.lemmas }
        }
    }

    // MARK: - Rust Tajweed Spans for Study Surfaces (Zero Pure-Swift Tajweed Parsing)

    /// Returns Rust-computed character-offset Tajweed spans for a single verse string.
    /// Strictly returns empty for non-Hafs rewayat.
    public func rustTajweedSpans(
        forText text: String,
        verseKey target: VerseKey? = nil,
        darkMode: Bool
    ) -> [LineTajweedSpanModel] {
        guard rewayah == .hafs, !text.isEmpty, let ds = dataSource else { return [] }
        let resolvedKey = target ?? verseKey
        let cacheKey = "v:\(resolvedKey.keyString):\(darkMode ? 1 : 0):\(text)"
        if let cached = cachedTajweedSpansByKey[cacheKey] {
            return cached
        }
        let spans = ds.getVerseTajweedSpans(verseKey: resolvedKey, text: text, darkMode: darkMode)
        cachedTajweedSpansByKey[cacheKey] = spans
        return spans
    }

    /// Returns Rust-computed QPC-aligned Tajweed spans for a single word at exact 1-based `wordPosition`
    /// within `verseKey`. Strictly returns empty for non-Hafs rewayat.
    public func rustWordTajweedSpans(
        forText text: String,
        verseKey target: VerseKey? = nil,
        wordPosition: UInt16,
        darkMode: Bool
    ) -> [LineTajweedSpanModel] {
        guard rewayah == .hafs, wordPosition > 0, !text.isEmpty, let ds = dataSource else { return [] }
        let resolvedKey = target ?? verseKey
        let cacheKey = "w:\(resolvedKey.keyString):\(wordPosition):\(darkMode ? 1 : 0):\(text)"
        if let cached = cachedTajweedSpansByKey[cacheKey] {
            return cached
        }
        let spans = ds.getWordTajweedSpans(
            verseKey: resolvedKey,
            wordPosition: wordPosition,
            text: text,
            darkMode: darkMode
        )
        cachedTajweedSpansByKey[cacheKey] = spans
        return spans
    }

    /// Returns Rust-computed Tajweed spans of `shownArabicText`: the verse of the pager screens, or else
    /// aligned across the entire active selection (`arabicText`),
    /// computing each constituent Hafs verse against its own `VerseKey` and offsetting Unicode scalar
    /// ranges across joined multi-verse previews (`2:1–3`). Strictly returns empty for non-Hafs rewayat.
    public func rustSelectionArabicTajweedSpans(darkMode: Bool) -> [LineTajweedSpanModel] {
        guard rewayah == .hafs, !shownArabicText.isEmpty, let ds = dataSource else { return [] }
        if let page = pagerPage {
            return rustTajweedSpans(forText: pagerArabicText, verseKey: page.hafsKeys.first, darkMode: darkMode)
        }
        let keysToRead = effectiveSelectionKeys
        if keysToRead.count <= 1 {
            return rustTajweedSpans(forText: arabicText, verseKey: keysToRead.first ?? verseKey, darkMode: darkMode)
        }
        let cacheKey = "sel:\(keysToRead.map(\.keyString).joined(separator: ",")):\(darkMode ? 1 : 0):\(arabicText)"
        if let cached = cachedTajweedSpansByKey[cacheKey] {
            return cached
        }
        var combined: [LineTajweedSpanModel] = []
        var scalarOffset: UInt32 = 0
        var emittedAny = false
        for vk in keysToRead {
            guard let verseText = verseArabicByKey[vk], !verseText.isEmpty else { continue }
            if emittedAny {
                scalarOffset += 1 // single " " separator used when joining `arabicText`
            }
            let verseSpans = ds.getVerseTajweedSpans(verseKey: vk, text: verseText, darkMode: darkMode)
            for span in verseSpans {
                combined.append(
                    LineTajweedSpanModel(
                        ruleKey: span.ruleKey,
                        colorHex: span.colorHex,
                        colorArgb: span.colorArgb,
                        startChar: span.startChar + scalarOffset,
                        endChar: span.endChar + scalarOffset
                    )
                )
            }
            scalarOffset += UInt32(verseText.unicodeScalars.count)
            emittedAny = true
        }
        cachedTajweedSpansByKey[cacheKey] = combined
        return combined
    }

    /// The names of Allah in `shownArabicText`; empty while the data source cannot find them.
    func shownAllahNameSpans() -> [AllahNameSpanModel] {
        (dataSource as? any VerseTextAllahNameSource)?.allahNameSpans(inText: shownArabicText) ?? []
    }

    /// Returns per-word Rust Tajweed spans keyed by exact 1-based word position for `HafsWordGridView`.
    public func rustWordTajweedSpansByPosition(darkMode: Bool) -> [UInt16: [LineTajweedSpanModel]] {
        guard rewayah == .hafs, dataSource != nil, !verseWbwWords.isEmpty else { return [:] }
        var map: [UInt16: [LineTajweedSpanModel]] = [:]
        for word in verseWbwWords {
            map[word.position] = rustWordTajweedSpans(
                forText: word.textUthmani,
                verseKey: word.verseKey,
                wordPosition: word.position,
                darkMode: darkMode
            )
        }
        return map
    }

    // MARK: - Drill-In & Exact `origin/develop` Back Navigation

    public func openScreen(_ screen: VerseSheetScreen, wordPosition: UInt16? = nil, fromWbw: Bool = false) {
        if wordStudyOnly && screen != .wordStudy && screen != .rootSearch {
            return
        }
        if let wordPosition {
            selectedWordPosition = wordPosition
        }
        if screen == .wordStudy {
            wordStudyFromWbw = fromWbw
        } else if screen != .rootSearch {
            wordStudyFromWbw = false
        }
        activeScreen = screen
        updatePager()

        switch screen {
        case .note:
            startNewNoteDraft()
        case .wordStudy:
            startWordStudy(at: wordPosition)
        case .similarVerses:
            if similarVerseMatches.isEmpty {
                loadSimilarVerses()
            }
        case .sharedPhrases:
            if sharedPhraseGroups.isEmpty {
                loadSharedPhrases()
            }
        default:
            break
        }
    }

    /// Word Study opens anew each time (`WordStudyContent` is mounted with its screen): on the Words tab,
    /// one word at a time, on the given word or else the selection's first.
    private func startWordStudy(at position: UInt16?) {
        wordStudyTab = .words
        wordStudyShowAll = false
        if let position, hasStudyWord(position) { return }
        if let first = hafsKeys.first, first != verseKey {
            selectStudyVerse(first)
        }
        selectedWordPosition = orderedWordPositions.first
    }

    /// Whether `position` is a word of `verseKey` that Word Study shows; any is while none are loaded.
    private func hasStudyWord(_ position: UInt16) -> Bool {
        orderedWordPositions.isEmpty || orderedWordPositions.contains(position)
    }

    public func selectWordStudyTab(_ tab: WordStudyInternalTab) {
        wordStudyTab = tab
        if tab == .books {
            loadBooksTabIfNeeded()
        }
    }

    /// Exact `origin/develop` back rules (`mushaf_contract_reference.json:1002-1007`):
    /// 1. `rootSearch` -> `wordStudy` (restoring word)
    /// 2. `wordStudy && wordStudyFromWbw` -> `wordByWord`
    /// 3. `wordStudyOnly` -> returns `false` (dismisses sheet; menu is NEVER shown)
    /// 4. any other sub-screen -> `.menu` (hub)
    /// 5. `.menu` -> returns `false` (dismisses sheet)
    @discardableResult
    public func navigateBack() -> Bool {
        if activeScreen == .rootSearch {
            if let retPos = rootTarget?.returnWordPosition {
                selectedWordPosition = retPos
            }
            activeScreen = .wordStudy
            return true
        }
        if activeScreen == .wordStudy && wordStudyFromWbw {
            wordStudyFromWbw = false
            activeScreen = .wordByWord
            return true
        }
        if wordStudyOnly {
            return false
        }
        if activeScreen != .menu {
            activeScreen = .menu
            updatePager()
            // Word Study steps through the Hafs verses of the selection; the menu stays on its first.
            if hafsKeys.count > 1 {
                selectStudyVerse(selectionStartVerse)
            }
            return true
        }
        return false
    }

    /// Opens Word Study on a word of the Word by Word screen, which may belong to another Hafs verse of
    /// the selected verse.
    func openWordStudy(fromWordByWord position: UInt16, of key: VerseKey) {
        selectStudyVerse(key)
        openScreen(.wordStudy, wordPosition: position, fromWbw: true)
    }

    public func navigateBackToMenu() {
        _ = navigateBack()
    }

    public func setFontScale(_ scale: Float) {
        fontScale = min(max(0.8, scale), 1.6)
    }

    public func selectWord(position: UInt16) {
        // A quoted word outside the selected verse has no card.
        if hasStudyWord(position) {
            selectedWordPosition = position
        }
        wordStudyShowAll = false
    }

    /// The words Next and Previous go through: those of every selected verse.
    private var steppedWords: [StudyWordPosition] {
        guard selectionStudyWords.isEmpty else { return selectionStudyWords }
        return orderedWordPositions.map { StudyWordPosition(verseKey: verseKey, position: $0) }
    }

    private func stepIndex(in words: [StudyWordPosition]) -> Int {
        let position = selectedWordPosition ?? orderedWordPositions.first
        return words.firstIndex { $0.verseKey == verseKey && $0.position == position } ?? 0
    }

    /// The shown word's place in the selection, for the stepper's buttons and counter.
    var wordStepPosition: WordStepPosition {
        let words = steppedWords
        return WordStepPosition(number: stepIndex(in: words) + 1, total: max(words.count, 1))
    }

    /// Steps current word in reading order (`+1` = next word / physical Left arrow in RTL;
    /// `-1` = previous word / physical Right arrow in RTL), on into the neighbouring verse of the
    /// selection. Returns newly selected `WbwWord` if moved.
    @discardableResult
    public func stepWord(delta: Int) -> WbwWord? {
        let words = steppedWords
        guard !words.isEmpty else { return nil }
        let target = stepIndex(in: words) + delta
        guard words.indices.contains(target) else { return nil }
        let next = words[target]
        selectStudyVerse(next.verseKey)
        selectedWordPosition = next.position
        return wbwWords.first { $0.position == next.position }
    }

    /// Switches active verse chip inside a multi-verse Word Study selection.
    public func selectStudyVerse(_ target: VerseKey) {
        guard target != verseKey else { return }
        selectedWordPosition = nil
        loadForVerse(target, rewayah: rewayah)
    }

    // MARK: - Multi-Translation & Tafseer

    private func loadAggregatedTranslations(
        for keys: [VerseKey],
        editionIds: [String],
        separator: String = " "
    ) -> [VerseTranslationModel] {
        guard let ds = dataSource else { return [] }
        return VerseTranslationAggregator.aggregate(
            verseKeys: keys,
            editionIds: editionIds,
            separator: separator
        ) { vk, ids in
            ds.getParallelTranslations(verseKey: vk, editionIds: ids)
        }
    }

    private func reloadTranslations() {
        translations = loadAggregatedTranslations(for: effectiveSelectionKeys, editionIds: selectedTranslationIds)
        if let page = pagerPage {
            loadTranslations(of: page)
        }
    }

    /// A verse that spans several Hafs verses shows each translation on its own line (`joinPartTexts`).
    private func loadTranslations(of page: VersePagerPage) {
        pagerTranslations = loadAggregatedTranslations(
            for: page.hafsKeys, editionIds: selectedTranslationIds, separator: "\n"
        )
        // Only the Translation screen lists the other editions (`otherTranslationIds`).
        let others = activeScreen == .translation
            ? availableTranslations.map(\.identifier).filter { !selectedTranslationIds.contains($0) }
            : []
        shownOtherTranslations = others.isEmpty
            ? []
            : loadAggregatedTranslations(for: page.hafsKeys, editionIds: others, separator: "\n")
    }

    private func reloadTafseer() {
        guard let ds = dataSource else {
            tafseer = nil
            return
        }
        let language = engine.currentLanguage()
        tafseer = TafseerPassages.joined(
            (pagerPage?.hafsKeys ?? [verseKey]).map { ds.getVerseTafseer(verseKey: $0, editionId: selectedTafseerId) },
            rewayahVerse: pagerPage?.unit?.key
        ) { first, last in
            let hafs = BayaanPlayerStudyL10n.shortRewayah(.hafs, engine: engine, language: language)
            let range = HafsVerseRange.label(of: [first, last])
            return "\(hafs) \(ListeningFormatting.localizeDigits(range, language: language))"
        }
    }

    /// Reads the edition lists and texts again after the Translations & Tafaseer page closes.
    /// The selection, the shown verse and the screen stay.
    func reloadContentEditions() {
        if let settings = try? engine.getAppSettings() {
            let ids = settings.activeTranslationIds.filter { !$0.isEmpty }
            selectedTranslationIds = ids.isEmpty ? ["saheeh"] : ids
        }
        selectedTafseerId = Self.savedTafseerId(in: engine)
        availableTranslations = dataSource?.getAvailableTranslations() ?? []
        availableTafaseer = dataSource?.getAvailableTafaseer() ?? []
        reloadTranslations()
        reloadTafseer()
    }

    public func toggleTranslationEdition(_ editionId: String) {
        if let idx = selectedTranslationIds.firstIndex(of: editionId) {
            if selectedTranslationIds.count > 1 {
                selectedTranslationIds.remove(at: idx)
            }
        } else {
            selectedTranslationIds.append(editionId)
        }
        reloadTranslations()
    }

    public func reorderTranslationEdition(fromIndex: Int, toIndex: Int) {
        guard selectedTranslationIds.indices.contains(fromIndex),
              selectedTranslationIds.indices.contains(toIndex),
              fromIndex != toIndex else { return }
        let moved = selectedTranslationIds.remove(at: fromIndex)
        selectedTranslationIds.insert(moved, at: toIndex)
        reloadTranslations()
    }

    public func selectTafseerEdition(_ editionId: String) {
        selectedTafseerId = editionId
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(setActiveTafseer: true, activeTafseerId: editionId)
        )
        _ = try? engine.deletePreference(key: Self.activeTafseerClearedKey)
        reloadTafseer()
    }

    // MARK: - Adjacent Verse Stepping

    /// Turns the page of the Translation and Tafseer screens and returns its first Hafs verse, or `nil`
    /// when there is no such page. The selection stays.
    @discardableResult
    public func stepToAdjacentVerse(delta: Int) -> VerseKey? {
        guard let current = pagerPage, let next = pager.page(from: current, delta: delta) else { return nil }
        show(next)
        return next.hafsKeys.first
    }

    private var pager: VersePager {
        VersePager { [engine, rewayah] surah in
            (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
        }
    }

    /// Opens the pager on the first selected verse, keeps its page while one of its screens stays open, and
    /// drops the page on every other screen.
    private func updatePager(script: MushafScript = .madani1421) {
        guard activeScreen == .translation || activeScreen == .tafseer else {
            pagerPage = nil
            pagerTranslations = []
            shownOtherTranslations = []
            pagerArabicText = ""
            return
        }
        if let page = pagerPage {
            show(page, script: script)
        } else if let unit = selectedRewayahUnits(annotationAnchors()).first {
            show(pager.page(of: unit), script: script)
        } else {
            show(pager.page(ofHafsVerse: selectionStartVerse), script: script)
        }
    }

    private func show(_ page: VersePagerPage, script: MushafScript = .madani1421) {
        pagerPage = page
        if let unit = page.unit, let verse = rewayahVerses(of: [unit]).first {
            pagerArabicText = verse.text
        } else {
            pagerArabicText = page.hafsKeys
                .map { hafsVerseArabicText($0, script: script) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }
        loadTranslations(of: page)
        reloadTafseer()
    }

    /// Says for each Hafs verse of the page that the rewayah divides that its whole translation or tafsir is
    /// shown (`sharedHafsVerseNote`).
    func pagerNotes(language: LanguageCode) -> [String] {
        guard let page = pagerPage else { return [] }
        let isTafseer = activeScreen == .tafseer
        if isTafseer {
            guard let tafseer, TafseerPassages.hasText(tafseer) else { return [] }
        }
        return page.dividedVerses.map { sharedHafsVerseNote($0, isTafseer: isTafseer, language: language) }
    }

    private func sharedHafsVerseNote(
        _ divided: VersePagerPage.DividedVerse,
        isTafseer: Bool,
        language: LanguageCode
    ) -> String {
        BayaanPlayerStudyL10n.tWith(
            isTafseer ? "native:verseUnits.sharedTafseer" : "native:verseUnits.sharedTranslation",
            params: [
                TranslationParam(key: "hafs", value: divided.hafsKey.keyString),
                TranslationParam(
                    key: "rewayah",
                    value: BayaanPlayerStudyL10n.shortRewayah(rewayah, engine: engine, language: language)
                ),
                TranslationParam(key: "verses", value: Self.list(divided.unitKeys, language: language)),
            ],
            engine: engine,
            language: language,
            en: isTafseer
                ? "Tafsir of all of Hafs {{hafs}}, which {{rewayah}} divides between verses {{verses}}."
                : "Translation of all of Hafs {{hafs}}, which {{rewayah}} divides between verses {{verses}}.",
            ar: isTafseer
                ? "تفسير الآية {{hafs}} برواية حفص كاملةً، وهي في رواية {{rewayah}} مقسومة بين {{verses}}."
                : "ترجمة الآية {{hafs}} برواية حفص كاملةً، وهي في رواية {{rewayah}} مقسومة بين {{verses}}."
        )
    }

    /// "1:6 and 1:7" or "22:19, 22:20 and 22:21".
    private static func list(_ keys: [String], language: LanguageCode) -> String {
        guard let last = keys.last, keys.count > 1 else { return keys.first ?? "" }
        let head = keys.dropLast().joined(separator: language == .ar ? "، " : ", ")
        return language == .ar ? "\(head) و\(last)" : "\(head) and \(last)"
    }

    public nonisolated static func adjacentVerseKey(current: VerseKey, delta: Int) -> VerseKey? {
        guard delta != 0 else { return current }
        if delta > 0 {
            let maxAyah = QuranCatalog.verseCount(forSurah: current.surah)
            if current.ayah < maxAyah {
                return VerseKey(surah: current.surah, ayah: current.ayah + 1)
            } else if current.surah < 114 {
                return VerseKey(surah: current.surah + 1, ayah: 1)
            }
            return nil
        } else {
            if current.ayah > 1 {
                return VerseKey(surah: current.surah, ayah: current.ayah - 1)
            } else if current.surah > 1 {
                let prevSurah = current.surah - 1
                let lastAyah = QuranCatalog.verseCount(forSurah: prevSurah)
                return VerseKey(surah: prevSurah, ayah: lastAyah)
            }
            return nil
        }
    }

    // MARK: - Annotations (Flat 1-Tap Bookmarks, Highlights, Multi-Verse Notes, Clipboard, ShareCardPresenter)

    public var verseNotes: [MultiVerseNoteModel] = []
    public var activeNoteId: String?

    /// Hafs storage anchors of the selection, never the rewayah's own verse numbers.
    private func annotationAnchors() -> VerseAnnotationAnchors {
        annotationAnchors(unitKeys: unitKeys, hafsKeys: hafsKeys.isEmpty ? [verseKey] : hafsKeys)
    }

    private func annotationAnchors(unitKeys: [String], hafsKeys: [VerseKey]) -> VerseAnnotationAnchors {
        VerseAnnotationAnchors(
            unitKeys: unitKeys,
            hafsKeys: hafsKeys,
            rewayah: rewayah,
            units: { surah in
                (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
            }
        )
    }

    /// Makes one Hafs verse the selection. In another rewayah it stands for every verse holding its words.
    private func selectHafsVerse(_ key: VerseKey) {
        hafsKeys = [key]
        unitKeys = rewayah == .hafs && !wordStudyOnly ? [key.keyString] : []
        rangeLabel = key.keyString
    }

    /// The rewayah's own verses in the selection; empty for Hafs and for words that belong to no verse.
    private func selectedRewayahUnits(_ selection: VerseAnnotationAnchors) -> [VerseUnitModel] {
        guard rewayah != .hafs, !wordStudyOnly else { return [] }
        return SelectedRewayahVerse.units(named: selection.anchors) { surah in
            (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
        }
    }

    /// All verses with their text, or none when one of them cannot be read.
    private func rewayahVerses(of units: [VerseUnitModel]) -> [SelectedRewayahVerse] {
        var verses: [SelectedRewayahVerse] = []
        for unit in units {
            let text = SelectedRewayahVerse.text(of: unit) { verseKey in
                try? engine.verseShareText(rewayah: rewayah, verseKey: verseKey)
            }
            guard let text else { return [] }
            verses.append(SelectedRewayahVerse(unit: unit, text: text))
        }
        return verses
    }

    private func notes(for anchors: VerseAnnotationAnchors) -> [MultiVerseNoteModel] {
        var seen = Set<String>()
        return anchors.noteLookupKeys
            .flatMap { (try? engine.multiVerseNotesForVerse(anchor: $0)) ?? [] }
            .filter { seen.insert($0.id).inserted }
            .filter { !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.createdAtMs > $1.createdAtMs }
    }

    public func toggleBookmark(pageNumber: UInt16) {
        let selection = annotationAnchors()
        let targetKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        if isBookmarked {
            // Every row that marks the verse goes, or the verse would still look bookmarked. They go in
            // one transaction: after a failure the verse is still marked as before.
            let rows = ((try? engine.listFlatBookmarks()) ?? [])
                .filter { selection.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId) }
            let keys = Set(rows.map(\.verseKey) + selection.anchors).sorted()
            guard removeMarks(AnnotationBatchChangesModel(removeBookmarks: keys)) else { return }
            for vk in targetKeys {
                _ = engine.removeBookmark(verseKey: vk)
            }
            isBookmarked = false
        } else {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            // A verse that a stored row already marks gets no second row (`setUnitsBookmarked`).
            let rows = (try? engine.listFlatBookmarks()) ?? []
            let unmarked = verseSelections(of: selection)
                .filter { !Self.isBookmarked($0, in: rows) }
                .flatMap(\.anchors)
            var saved = true
            for anchor in unmarked {
                let vk = Self.verseKey(fromAnchor: anchor, fallback: verseKey)
                let lang = engine.currentLanguage()
                let surahName = surahs.first { $0.id == vk.surah }.map {
                    M5Formatting.surahDisplayName($0, language: lang)
                } ?? BayaanPlayerStudyL10n.surahNumberLabel(vk.surah, engine: engine, language: lang)
                let flat = FlatBookmarkModel(
                    id: "bm-\(anchor)",
                    verseKey: anchor,
                    surahNumber: vk.surah,
                    ayahNumber: vk.ayah,
                    pageNumber: pageNumber,
                    label: surahName,
                    rewayahId: rewayah,
                    createdAtMs: nowMs,
                    updatedAtMs: nowMs
                )
                let addedFlat = try? engine.addFlatBookmark(flat)
                guard addedFlat != true else { continue }
                // The older bookmark table has no word part, so it cannot hold a part of a verse.
                if VerseAnnotationAnchors.isSplitAnchor(anchor) {
                    saved = saved && addedFlat != nil
                    continue
                }
                let addedOld = engine.addBookmark(
                    Bookmark(
                        id: "bm-\(vk.keyString)",
                        verseKey: vk,
                        pageNumber: pageNumber,
                        label: surahName,
                        createdAtMs: nowMs
                    )
                )
                saved = saved && (addedOld || addedFlat != nil)
            }
            isBookmarked = saved
        }
    }

    private static func isBookmarked(_ verse: VerseAnnotationAnchors, in rows: [FlatBookmarkModel]) -> Bool {
        rows.contains { verse.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId) }
    }

    /// One entry per selected verse. A range counts as bookmarked only when each of them is, and shows
    /// the highlight of the first one (`selectionAnnotations.ts`).
    private func verseSelections(of selection: VerseAnnotationAnchors) -> [VerseAnnotationAnchors] {
        let units = selectedRewayahUnits(selection)
        guard !units.isEmpty else {
            return selection.anchors.map { anchor in
                let key = VerseAnnotationAnchors.Position(anchor)?.verseKey ?? verseKey
                return annotationAnchors(unitKeys: [anchor], hafsKeys: [key])
            }
        }
        return units.map { unit in
            annotationAnchors(
                unitKeys: [unit.key],
                hafsKeys: unit.hafsKeys.compactMap { VerseAnnotationAnchors.Position($0)?.verseKey }
            )
        }
    }

    private static func highlightColorKind(for hexOrKey: String) -> HighlightColorKind {
        let cleaned = hexOrKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let kind = HighlightColorKind(rawValue: cleaned) {
            return kind
        }
        if let swatch = BayaanHighlightPalette.swatches.first(where: {
            $0.hex.caseInsensitiveCompare(cleaned) == .orderedSame
                || $0.key.caseInsensitiveCompare(cleaned) == .orderedSame
        }), let kind = HighlightColorKind(rawValue: swatch.key) {
            return kind
        }
        return .yellow
    }

    private static func highlightHex(for kind: HighlightColorKind) -> String {
        BayaanHighlightPalette.swatches.first { $0.key == kind.rawValue }?.hex ?? "#FFF3B0"
    }

    private static func verseKey(fromAnchor anchor: String, fallback: VerseKey) -> VerseKey {
        let parts = anchor.split(separator: ":")
        if parts.count >= 2, let s = UInt16(parts[0]), let a = UInt16(parts[1]) {
            return VerseKey(surah: s, ayah: a)
        }
        return fallback
    }

    private func resolveActiveHighlight(
        for key: VerseKey,
        selection: VerseAnnotationAnchors,
        rewayah resolvedRewayah: RewayahId
    ) -> VerseHighlight? {
        let annotated = (try? engine.annotatedHighlightsForSurah(key.surah)) ?? []
        let marking = annotated.filter { selection.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId) }
        let ownRows = marking.filter { $0.rewayahId == resolvedRewayah }
        if let matched = ownRows.first(where: { selection.anchors.contains($0.verseKey) })
            ?? ownRows.first
            ?? marking.first(where: { $0.rewayahId == .hafs })
            ?? marking.first {
            return VerseHighlight(
                id: matched.id,
                verseKey: key,
                colorHex: Self.highlightHex(for: matched.color),
                updatedAtMs: matched.updatedAtMs
            )
        }
        // Annotated rows know which part of a verse they mark; this older list does not.
        guard annotated.isEmpty else { return nil }
        let first = selection.anchors.first.map { Self.verseKey(fromAnchor: $0, fallback: key) } ?? key
        return engine.highlights(forSurah: first.surah).first { $0.verseKey == first && !$0.colorHex.isEmpty }
    }

    public func startNewNoteDraft() {
        activeNoteId = nil
        noteDraft = ""
    }

    public func selectNoteForEditing(_ note: MultiVerseNoteModel) {
        activeNoteId = note.id
        noteDraft = note.content
    }

    public func setHighlightColor(_ hexOrKey: String, pageNumber: UInt16?) {
        let selection = annotationAnchors()
        let anchors = selection.anchors
        let kind = Self.highlightColorKind(for: hexOrKey)
        let resolvedHex = BayaanHighlightPalette.swatches.first {
            $0.key.caseInsensitiveCompare(hexOrKey) == .orderedSame
                || $0.hex.caseInsensitiveCompare(hexOrKey) == .orderedSame
        }?.hex ?? Self.highlightHex(for: kind)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        var lastSaved: AnnotatedHighlightModel?
        for anchor in anchors {
            let anchorKey = Self.verseKey(fromAnchor: anchor, fallback: verseKey)
            let model = AnnotatedHighlightModel(
                id: "hl-\(anchor)",
                verseKey: anchor,
                surahNumber: anchorKey.surah,
                ayahNumber: anchorKey.ayah,
                color: kind,
                pageNumber: pageNumber,
                rewayahId: rewayah,
                createdAtMs: nowMs,
                updatedAtMs: nowMs
            )
            if let saved = try? engine.upsertAnnotatedHighlight(model) {
                lastSaved = saved
            }
        }

        let firstVerse = verseSelections(of: selection).first ?? selection
        if let resolved = resolveActiveHighlight(for: verseKey, selection: firstVerse, rewayah: rewayah) {
            activeHighlight = resolved
        } else if let saved = lastSaved {
            // Headless mock engine fallback when `annotatedHighlightsForSurah` is not persisted
            activeHighlight = VerseHighlight(
                id: saved.id,
                verseKey: verseKey,
                colorHex: resolvedHex,
                updatedAtMs: saved.updatedAtMs
            )
        } else {
            activeHighlight = VerseHighlight(
                id: "hl-\(anchors.first ?? verseKey.keyString)",
                verseKey: verseKey,
                colorHex: resolvedHex,
                updatedAtMs: nowMs
            )
        }
    }

    public func clearHighlight() {
        let selection = annotationAnchors()
        let targetKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        let rows = Set(selection.anchors.compactMap { VerseAnnotationAnchors.Position($0)?.verseKey.surah })
            .flatMap { (try? engine.annotatedHighlightsForSurah($0)) ?? [] }
            .filter { selection.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId) }
        if rows.isEmpty {
            for vk in targetKeys {
                _ = try? engine.deleteHighlightsForVerse(verseKey: vk)
            }
        } else {
            // Exactly the rows that mark the verse, in one transaction.
            let keys = Set(rows.map(\.verseKey)).sorted()
            guard removeMarks(AnnotationBatchChangesModel(removeHighlights: keys)) else { return }
        }
        activeHighlight = nil
    }

    private func removeMarks(_ changes: AnnotationBatchChangesModel) -> Bool {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return (try? engine.applyAnnotationChanges(changes, nowMs: nowMs)) != nil
    }

    @discardableResult
    public func saveNote(tags: [String] = ["mushaf"], createNew: Bool = false) -> VerseNote? {
        let trimmed = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let selection = annotationAnchors()
        let anchors = selection.anchors
        let primaryAnchor = anchors.first ?? verseKey.keyString
        let primaryKey = Self.verseKey(fromAnchor: primaryAnchor, fallback: verseKey)

        let resolvedId: String
        if !createNew, let editId = activeNoteId,
           (try? engine.updateNoteContent(id: editId, content: trimmed, updatedAtMs: nowMs)) == true
        {
            resolvedId = editId
        } else {
            let newId = "note-\(nowMs)-\(UUID().uuidString.prefix(8))"
            let multi = MultiVerseNoteModel(
                id: newId,
                verseKey: primaryAnchor,
                surahNumber: primaryKey.surah,
                ayahNumber: primaryKey.ayah,
                content: trimmed,
                verseKeys: anchors,
                tags: tags,
                rewayahId: rewayah,
                createdAtMs: nowMs,
                updatedAtMs: nowMs
            )
            do {
                try engine.addMultiVerseNote(multi)
            } catch {
                // Neither write reached the database: keep the draft for another try.
                guard engine.upsertNote(
                    VerseNote(
                        id: newId,
                        verseKey: verseKey,
                        body: trimmed,
                        tags: tags,
                        updatedAtMs: nowMs
                    )
                ) else { return nil }
            }
            resolvedId = newId
        }

        verseNotes = notes(for: selection)
        activeNoteId = nil
        let note = VerseNote(
            id: resolvedId,
            verseKey: verseKey,
            body: trimmed,
            tags: tags,
            updatedAtMs: nowMs
        )
        existingNote = note
        noteDraft = ""
        return note
    }

    public func deleteNote(id overrideId: String? = nil) {
        let targetId = overrideId ?? activeNoteId ?? existingNote?.id
        guard let targetId else { return }
        // Real SQLite DELETE via Rust `BayaanEngine::delete_note` (zero zombie empty rows!).
        _ = try? engine.deleteNote(id: targetId)
        let remaining = notes(for: annotationAnchors())
        verseNotes = remaining
        activeNoteId = nil
        noteDraft = ""
        if let next = remaining.first {
            existingNote = VerseNote(
                id: next.id,
                verseKey: verseKey,
                body: next.content,
                tags: next.tags,
                updatedAtMs: next.updatedAtMs
            )
        } else {
            existingNote = nil
        }
    }

    public func formatForClipboard(
        preset: CopyFormatPreset,
        rewayah overrideRewayah: RewayahId? = nil,
        language overrideLanguage: LanguageCode? = nil
    ) -> String {
        let resolvedRewayah = overrideRewayah ?? self.rewayah
        let resolvedLanguage = overrideLanguage ?? engine.currentLanguage()
        return VerseClipboardFormatter.formatPreset(
            preset,
            verseKey: verseKey,
            arabicText: VerseCopyText.joined(copiedVerseTexts),
            translationText: selectionTranslationText(language: resolvedLanguage),
            rewayah: resolvedRewayah,
            rangeLabel: rangeLabel,
            language: resolvedLanguage,
            engine: engine
        )
    }

    /// Each selected verse exactly as the mushaf shows it, with its own marker.
    private var copiedVerseTexts: [String] {
        guard selectedRewayahVerses.isEmpty else { return selectedRewayahVerses.map(\.text) }
        return effectiveSelectionKeys.map { key in
            (try? engine.verseShareText(rewayah: rewayah, verseKey: key)) ?? verseArabicByKey[key] ?? ""
        }
    }

    /// The translation that Copy and Share send: the first selected edition of every Hafs verse the
    /// selection reads, one per line without footnote numbers, with a note under a Hafs verse whose other
    /// words belong to a verse that is not selected.
    private func selectionTranslationText(language: LanguageCode) -> String? {
        guard let dataSource, let editionId = selectedTranslationIds.first else { return nil }
        let units = selectedRewayahVerses.map(\.unit)
        let selected = Set(units.map(\.key))
        var keys = effectiveSelectionKeys
        var notes: [VerseKey: String] = [:]
        if !units.isEmpty {
            let pages = units.map { pager.page(of: $0) }
            keys = pages.flatMap(\.hafsKeys)
            for divided in pages.flatMap(\.dividedVerses) where !selected.isSuperset(of: divided.unitKeys) {
                notes[divided.hafsKey] = sharedHafsVerseNote(divided, isTafseer: false, language: language)
            }
        }
        let text = VerseCopyText.translation(of: keys) { key in
            let rows = dataSource.getParallelTranslations(verseKey: key, editionIds: [editionId])
            return VerseClipboardFormatter.plainTranslation(rows.first?.text ?? "")
        } note: { notes[$0] }
        return text.isEmpty ? nil : text
    }

    /// Builds a typed `ShareCardPresentationRequest` for M1's `ShareCardPresenter` protocol (`M-6`).
    public func makeShareCardRequest(readingThemeId: String) -> ShareCardPresentationRequest {
        let firstKey = hafsKeys.first ?? verseKey
        let lastSameSurah = hafsKeys.last { $0.surah == firstKey.surah } ?? firstKey
        return ShareCardPresentationRequest(
            surahNumber: firstKey.surah,
            surahName: surahTitle,
            ayahStart: firstKey.ayah,
            ayahEnd: lastSameSurah.ayah,
            arabicText: arabicText,
            translationText: selectionTranslationText(language: engine.currentLanguage()),
            rewayah: rewayah,
            readingThemeId: readingThemeId
        )
    }

    /// The share card of the selection: one entry per verse. In a rewayah other than Hafs the entries are
    /// its own verses, and the link names the first one by its Hafs anchor (`ShareContent.tsx`).
    func makeStudioShareCardInput(
        language: LanguageCode,
        digitalKhattFontFilename: String?
    ) -> StudioShareCardInput {
        let surahName = localizedSurahTitle(language: language)
        func reference(_ label: String) -> String {
            "\(surahName) \(ListeningFormatting.localizeDigits(label, language: language))"
        }
        let translation = selectionTranslationText(language: language)

        if let first = selectedRewayahVerses.first?.unit {
            let anchorVerse = Self.verseKey(fromAnchor: first.anchorKey, fallback: verseKey)
            return StudioShareCardInput(
                verses: selectedRewayahVerses.map { verse in
                    StudioVerseEntryModel(
                        surahNumber: verse.unit.surah,
                        verseKey: verse.unit.key,
                        text: verse.text,
                        basmallahText: nil
                    )
                },
                rewayah: rewayah,
                translation: translation,
                verseRefText: reference(rangeLabel),
                linkRefText: reference(first.key),
                anchorKey: first.anchorKey,
                linkSurah: anchorVerse.surah,
                linkAyah: anchorVerse.ayah,
                digitalKhattFontFilename: digitalKhattFontFilename
            )
        }

        let selectedKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        let firstKey = selectedKeys.first ?? verseKey
        let verses: [StudioVerseEntryModel] = selectedKeys.map { vk in
            // `verseShareText` keeps the verse-end markers of the rewayah.
            let shareText = (try? engine.verseShareText(rewayah: rewayah, verseKey: vk))
                ?? (try? engine.verseArabicText(rewayah: rewayah, verseKey: vk))
                ?? (vk == verseKey ? arabicText : "")
            let trimmed = shareText.trimmingCharacters(in: .whitespacesAndNewlines)
            let localizedKey = ListeningFormatting.localizeDigits(vk.keyString, language: language)
            return StudioVerseEntryModel(
                surahNumber: vk.surah,
                verseKey: vk.keyString,
                text: trimmed.isEmpty ? "\(surahName) (\(localizedKey))" : trimmed,
                // `nil` lets Rust add the basmala of the rewayah.
                basmallahText: nil
            )
        }
        return StudioShareCardInput(
            verses: verses,
            rewayah: rewayah,
            translation: translation,
            verseRefText: reference(rangeLabel),
            linkRefText: reference(firstKey.keyString),
            anchorKey: firstKey.keyString,
            linkSurah: firstKey.surah,
            linkAyah: firstKey.ayah,
            digitalKhattFontFilename: digitalKhattFontFilename
        )
    }

    /// Always constructs the Hafs 1-based word-only pronunciation URL via Rust
    /// (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`), NEVER trusting a DB total-token `audio_url`.
    public func wbwAudioUrl(for word: WbwWord) -> String {
        wbwAudioUrl(verseKey: word.verseKey, position: word.position)
    }

    public func wbwAudioUrl(verseKey target: VerseKey, position: UInt16) -> String {
        if let dataSource {
            return dataSource.buildWbwAudioUrl(verseKey: target, wordPosition: position, explicitUrl: nil)
        }
        return (try? engine.buildWbwWordAudioUrl(surah: target.surah, ayah: target.ayah, position: position)) ?? ""
    }
}
