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
    case copy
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
        case .copy: return "Copy"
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
        case .copy:
            return BayaanPlayerStudyL10n.t("common:actions.copy", engine: engine, language: language, en: "Copy", ar: "نسخ")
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
        case .menu, .highlight, .note, .copy, .share, .similarVerses, .sharedPhrases:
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
    public var verseTransliteration: String = ""
    public var translations: [VerseTranslationModel] = []
    public var availableTranslations: [TranslationEditionModel] = []
    public var selectedTranslationIds: [String]
    public var tafseer: VerseTafseerModel?
    public var availableTafaseer: [TafseerEditionModel] = []
    public var selectedTafseerId: String = "169"

    // MARK: - Word Study ('words' & lazy 'books'), WBW, Readings & Sources

    public var wbwWords: [WbwWord] = []
    public var wordStudy: WordStudyBundleModel?
    public var wordStudyWordsTab: WordStudyWordsTabModel?
    public var wordStudyBooksTab: WordStudyBooksTabModel?
    public private(set) var booksTabLoaded: Bool = false
    public var rewayahReadings: [WordReadingSlotModel] = []
    public var gharibSources: [WordStudySourceModel] = []
    public var rasmSources: [WordStudySourceModel] = []
    public var selectedWordPosition: UInt16?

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

    public var isRange: Bool {
        hafsKeys.count > 1 || unitKeys.count > 1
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

        if let settings = try? engine.getAppSettings() {
            if let savedId = settings.activeTafseerId, !savedId.isEmpty {
                self.selectedTafseerId = savedId
            } else if (try? engine.getPreference(key: Self.activeTafseerClearedKey)) == "1" {
                // Every tafseer was removed, so none is selected.
                self.selectedTafseerId = ""
            }
        }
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
            if let ds = dataSource {
                arabicMap[vk] = ds.getVerseArabicText(verseKey: vk, script: script, rewayah: resolvedRewayah)
            } else {
                arabicMap[vk] = (try? engine.verseArabicText(rewayah: resolvedRewayah, verseKey: vk)) ?? ""
            }
        }
        verseArabicByKey = arabicMap
        let selection = annotationAnchors()
        let units = selectedRewayahUnits(selection)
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
        tafseer = dataSource?.getVerseTafseer(verseKey: key, editionId: selectedTafseerId)

        // 3. Word Study `'words'` tab payload directly from Rust (`getWordStudyWordsTab`)
        let wordsTab = dataSource?.getWordStudyWordsTab(verseKey: key, language: resolvedLang)
        wordStudyWordsTab = wordsTab
        if let wordsTab, !wordsTab.wbwWords.isEmpty {
            wbwWords = wordsTab.wbwWords
        } else {
            wbwWords = dataSource?.getWbwWords(verseKey: key, language: resolvedLang)
                ?? engine.wbwForVerse(verseKey: key, language: resolvedLang)
        }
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

        // 4. Separate `'similar'` (matching-ayah) & `'phrases'` (mutashabihat) availability gates
        //    QUL similarity is single whole Hafs verse only (`origin/develop` contract).
        if !wordStudyOnly && !isRange, let ds = dataSource {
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

        let flatBookmarks = (try? engine.listFlatBookmarks()) ?? []
        if !flatBookmarks.isEmpty {
            isBookmarked = flatBookmarks.contains {
                selection.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId)
            }
        } else {
            let allBookmarks = engine.listBookmarks()
            isBookmarked = keysToRead.contains { vk in allBookmarks.contains { $0.verseKey == vk } }
        }
        activeHighlight = resolveActiveHighlight(
            for: key,
            selection: selection,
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

        isLoading = false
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
        populateArabicPreviews(for: matches.prefix(25).map(\.matchedVerseKey), script: script)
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
            RootLookup.find(root: cleanedRoot, initialLemma: initialLemma, in: ds)
        } publish: { store, found in
            store.matchedRoot = found.root
            store.rootLemmas = found.lemmas
            store.selectedRootLemma = found.selectedLemma
            store.selectedRootLemmaId = found.selectedLemmaId
            store.rootSearchHits = found.hits
        }
    }

    /// Runs one root lookup off the main actor; a newer lookup drops the answer of an older one.
    private func runRootLookup(
        _ lookup: @escaping @Sendable () -> RootLookup,
        publish: @escaping @MainActor (VerseStudyStore, RootLookup) -> Void
    ) {
        rootSearchTask?.cancel()
        rootSearchTask = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated, operation: lookup).value
            guard !Task.isCancelled, let self else { return }
            publish(self, found)
            self.rootSearchState = .done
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
                RootLookup.filter(rootId: rootId, lemmaId: nil, rootText: nil, in: ds)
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
            RootLookup.filter(rootId: rootId, lemmaId: lemmaId, rootText: rootText, in: ds)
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

    /// Returns Rust-computed Tajweed spans aligned across the entire active selection (`arabicText`),
    /// computing each constituent Hafs verse against its own `VerseKey` and offsetting Unicode scalar
    /// ranges across joined multi-verse previews (`2:1–3`). Strictly returns empty for non-Hafs rewayat.
    public func rustSelectionArabicTajweedSpans(darkMode: Bool) -> [LineTajweedSpanModel] {
        guard rewayah == .hafs, !arabicText.isEmpty, let ds = dataSource else { return [] }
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

    /// Returns per-word Rust Tajweed spans keyed by exact 1-based word position for `HafsWordGridView`.
    public func rustWordTajweedSpansByPosition(darkMode: Bool) -> [UInt16: [LineTajweedSpanModel]] {
        guard rewayah == .hafs, dataSource != nil, !wbwWords.isEmpty else { return [:] }
        var map: [UInt16: [LineTajweedSpanModel]] = [:]
        for word in wbwWords {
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

        switch screen {
        case .note:
            startNewNoteDraft()
        case .wordStudy:
            if wordStudyTab == .books {
                loadBooksTabIfNeeded()
            }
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
            return true
        }
        return false
    }

    public func navigateBackToMenu() {
        _ = navigateBack()
    }

    public func setFontScale(_ scale: Float) {
        fontScale = min(max(0.8, scale), 1.6)
    }

    public func selectWord(position: UInt16) {
        selectedWordPosition = position
        wordStudyShowAll = false
    }

    /// Steps current word in reading order (`+1` = next word / physical Left arrow in RTL;
    /// `-1` = previous word / physical Right arrow in RTL). Returns newly selected `WbwWord` if moved.
    @discardableResult
    public func stepWord(delta: Int) -> WbwWord? {
        let positions = orderedWordPositions
        guard !positions.isEmpty else { return nil }
        let currentPos = selectedWordPosition ?? positions[0]
        let currentIdx = positions.firstIndex(of: currentPos) ?? 0
        let nextIdx = currentIdx + delta
        guard positions.indices.contains(nextIdx) else { return nil }
        let nextPos = positions[nextIdx]
        selectedWordPosition = nextPos
        return wbwWords.first { $0.position == nextPos }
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
        editionIds: [String]
    ) -> [VerseTranslationModel] {
        guard let ds = dataSource else { return [] }
        return VerseTranslationAggregator.aggregate(
            verseKeys: keys,
            editionIds: editionIds
        ) { vk, ids in
            ds.getParallelTranslations(verseKey: vk, editionIds: ids)
        }
    }

    public func toggleTranslationEdition(_ editionId: String) {
        if let idx = selectedTranslationIds.firstIndex(of: editionId) {
            if selectedTranslationIds.count > 1 {
                selectedTranslationIds.remove(at: idx)
            }
        } else {
            selectedTranslationIds.append(editionId)
        }
        translations = loadAggregatedTranslations(for: effectiveSelectionKeys, editionIds: selectedTranslationIds)
    }

    public func reorderTranslationEdition(fromIndex: Int, toIndex: Int) {
        guard selectedTranslationIds.indices.contains(fromIndex),
              selectedTranslationIds.indices.contains(toIndex),
              fromIndex != toIndex else { return }
        let moved = selectedTranslationIds.remove(at: fromIndex)
        selectedTranslationIds.insert(moved, at: toIndex)
        translations = loadAggregatedTranslations(for: effectiveSelectionKeys, editionIds: selectedTranslationIds)
    }

    public func selectTafseerEdition(_ editionId: String) {
        selectedTafseerId = editionId
        _ = try? engine.updateAppSettings(
            AppSettingsPatchModel(setActiveTafseer: true, activeTafseerId: editionId)
        )
        _ = try? engine.deletePreference(key: Self.activeTafseerClearedKey)
        tafseer = dataSource?.getVerseTafseer(verseKey: verseKey, editionId: editionId)
    }

    // MARK: - Adjacent Verse Stepping

    @discardableResult
    public func stepToAdjacentVerse(delta: Int, script: MushafScript = .madani1421, rewayah: RewayahId? = nil) -> VerseKey? {
        guard let next = Self.adjacentVerseKey(current: verseKey, delta: delta) else {
            return nil
        }
        selectedWordPosition = nil
        self.rewayah = rewayah ?? self.rewayah
        selectHafsVerse(next)
        loadForVerse(next, script: script)
        return next
    }

    public static func adjacentVerseKey(current: VerseKey, delta: Int) -> VerseKey? {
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
        VerseAnnotationAnchors(
            unitKeys: unitKeys,
            hafsKeys: hafsKeys.isEmpty ? [verseKey] : hafsKeys,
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
            // Every row that marks the verse goes, or the verse would still look bookmarked.
            let rows = ((try? engine.listFlatBookmarks()) ?? [])
                .filter { selection.isMarked(byRow: $0.verseKey, savedIn: $0.rewayahId) }
            for key in Set(rows.map(\.verseKey) + selection.anchors) {
                _ = try? engine.removeFlatBookmark(anchor: key)
            }
            for vk in targetKeys {
                _ = engine.removeBookmark(verseKey: vk)
            }
            isBookmarked = false
        } else {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            for anchor in selection.anchors {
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
                let addedFlat = (try? engine.addFlatBookmark(flat)) ?? false
                // The older bookmark table has no word part, so it cannot hold a part of a verse.
                if !addedFlat, !VerseAnnotationAnchors.isSplitAnchor(anchor) {
                    engine.addBookmark(
                        Bookmark(
                            id: "bm-\(vk.keyString)",
                            verseKey: vk,
                            pageNumber: pageNumber,
                            label: surahName,
                            createdAtMs: nowMs
                        )
                    )
                }
            }
            isBookmarked = true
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
        return engine.highlights(forSurah: key.surah).first { $0.verseKey == key && !$0.colorHex.isEmpty }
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

        if let resolved = resolveActiveHighlight(for: verseKey, selection: selection, rewayah: rewayah) {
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
        var removedAnnotated = false
        for key in Set(rows.map(\.verseKey) + selection.anchors) {
            if (try? engine.removeHighlightByAnchor(key)) == true {
                removedAnnotated = true
            }
        }
        if !removedAnnotated {
            for vk in targetKeys {
                _ = try? engine.deleteHighlightsForVerse(verseKey: vk)
            }
        }
        activeHighlight = nil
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
                engine.upsertNote(
                    VerseNote(
                        id: newId,
                        verseKey: verseKey,
                        body: trimmed,
                        tags: tags,
                        updatedAtMs: nowMs
                    )
                )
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
        // Each verse ends with its number, so the next one starts a new line (`joinVerseTexts`).
        let copiedArabic = selectedRewayahVerses.isEmpty
            ? arabicText
            : selectedRewayahVerses.map(\.text).joined(separator: "\n")
        return VerseClipboardFormatter.formatPreset(
            preset,
            verseKey: verseKey,
            arabicText: copiedArabic,
            translationText: primaryTranslationText,
            rewayah: resolvedRewayah,
            surahName: localizedSurahTitle(language: resolvedLanguage),
            rangeLabel: rangeLabel,
            language: resolvedLanguage,
            engine: engine
        )
    }

    /// Builds a typed `ShareCardPresentationRequest` for M1's `ShareCardPresenter` protocol (`M-6`).
    public func makeShareCardRequest(readingThemeId: String) -> ShareCardPresentationRequest {
        let firstKey = hafsKeys.first ?? verseKey
        let lastSameSurah = hafsKeys.last { $0.surah == firstKey.surah } ?? firstKey
        let cleanTranslation = primaryTranslationText.map { VerseClipboardFormatter.stripHtmlTags($0) }
        return ShareCardPresentationRequest(
            surahNumber: firstKey.surah,
            surahName: surahTitle,
            ayahStart: firstKey.ayah,
            ayahEnd: lastSameSurah.ayah,
            arabicText: arabicText,
            translationText: cleanTranslation,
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
        let translation = primaryTranslationText.map { VerseClipboardFormatter.stripHtmlTags($0) }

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
