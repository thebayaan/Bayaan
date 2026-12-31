import BayaanCoreModels
import Foundation
import Observation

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
    /// The selected verses with their verse-end numbers, in order.
    var markedVerses: [(key: VerseKey, text: String)] = []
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
    var pagerArabicText: String = ""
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
    var selectionStudyWords: [StudyWordPosition] = []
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

    var cachedTajweedSpansByKey: [String: [LineTajweedSpanModel]] = [:]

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

    /// The words of the screen's preview, each verse with its number as RN `SkiaVersePreview` draws it.
    var shownArabicText: String {
        pagerPage == nil ? markedVerses.map(\.text).joined(separator: " ") : pagerArabicText
    }

    var shownTranslations: [VerseTranslationModel] {
        pagerPage == nil ? translations : pagerTranslations
    }

    /// The first translation of the whole selection, one line per Hafs verse.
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
        initialSelectedTranslationIds: [String] = [BayaanTranslationDefaults.editionId],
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
        self.selectedTranslationIds = initialSelectedTranslationIds.isEmpty ? [BayaanTranslationDefaults.editionId] : initialSelectedTranslationIds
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

    static func savedTafseerId(in engine: any BayaanEngineProtocol) -> String {
        if let savedId = (try? engine.getAppSettings())?.activeTafseerId, !savedId.isEmpty {
            return savedId
        }
        // Empty when every tafseer was removed, so none is selected.
        return (try? engine.getPreference(key: activeTafseerClearedKey)) == "1" ? "" : "169"
    }

    /// Set by `AppSettingsStore` when the reader removes every tafseer.
    static let activeTafseerClearedKey = "settings.activeTafseerCleared"

    public convenience init(
        payload: VerseSelectionPayload,
        initialSelectedTranslationIds: [String] = [BayaanTranslationDefaults.editionId],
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
            markedVerses = [(key: key, text: arabicText)]
        } else {
            arabicText = keysToRead.compactMap { arabicMap[$0] }.filter { !$0.isEmpty }.joined(separator: " ")
            markedVerses = keysToRead.map { (key: $0, text: previewText($0, script: script)) }.filter { !$0.text.isEmpty }
        }
        cachedTajweedSpansByKey.removeAll()

        // 2. Translations & Tafaseer catalogs + active entries aggregated across all selected Hafs keys
        availableTranslations = dataSource?.getAvailableTranslations() ?? []
        availableTafaseer = dataSource?.getAvailableTafaseer() ?? []
        translations = loadSelectedTranslations(for: keysToRead)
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
    /// A load that failed is not kept, so the next call (Try again, or opening the tab) loads again.
    public func loadBooksTabIfNeeded() {
        guard !booksTabLoaded else { return }
        let targetKeys = hafsKeys.isEmpty ? [verseKey] : hafsKeys
        let tab = dataSource?.getWordStudyBooksTab(verseKeys: targetKeys)
            ?? WordStudyBooksTabModel(verseKeys: targetKeys, books: [])
        wordStudyBooksTab = tab
        booksTabLoaded = !tab.loadFailed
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

    /// Try again after the shown verse's words or their i'rab failed to load.
    public func retryWordStudyLoad() {
        loadForVerse(rewayah: rewayah)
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
        let text = previewText(target, script: script)
        if !text.isEmpty {
            similarArabicPreviews[target] = text
        }
        return text
    }

    private func populateArabicPreviews(for keys: [VerseKey], script: MushafScript) {
        for vk in keys where similarArabicPreviews[vk] == nil {
            let text = previewText(vk, script: script)
            if !text.isEmpty {
                similarArabicPreviews[vk] = text
            }
        }
    }

    /// A verse as the previews draw it: the mushaf's own words with the
    /// rewayah's verse marker (`getVerseText`).
    private func previewText(_ key: VerseKey, script: MushafScript) -> String {
        if let text = try? engine.verseShareText(rewayah: rewayah, verseKey: key), !text.isEmpty {
            return text
        }
        return hafsVerseArabicText(key, script: script)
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

    // MARK: - Multi-Translation & Tafseer

    /// A verse that spans several Hafs verses shows each translation on its own line (`joinPartTexts`).
    private func loadAggregatedTranslations(
        for keys: [VerseKey],
        editionIds: [String]
    ) -> [VerseTranslationModel] {
        guard let ds = dataSource else { return [] }
        return VerseTranslationAggregator.aggregate(
            verseKeys: keys,
            editionIds: editionIds,
            separator: "\n"
        ) { vk, ids in
            ds.getParallelTranslations(verseKey: vk, editionIds: ids)
        }
    }

    /// The chosen editions. When none of them is on the phone, the default one stands in
    /// (`getEffectiveTranslationId`).
    private func loadSelectedTranslations(for keys: [VerseKey]) -> [VerseTranslationModel] {
        let chosen = loadAggregatedTranslations(for: keys, editionIds: selectedTranslationIds)
        guard !chosen.contains(where: { !$0.text.isEmpty }) else { return chosen }
        return loadAggregatedTranslations(for: keys, editionIds: [BayaanTranslationDefaults.editionId])
    }

    func reloadTranslations() {
        translations = loadSelectedTranslations(for: effectiveSelectionKeys)
        if let page = pagerPage {
            loadTranslations(of: page)
        }
    }

    private func loadTranslations(of page: VersePagerPage) {
        pagerTranslations = loadSelectedTranslations(for: page.hafsKeys)
        // Only the Translation screen lists the other editions (`otherTranslationIds`).
        let shown = Set(selectedTranslationIds).union(pagerTranslations.map(\.editionId))
        let others = activeScreen == .translation
            ? availableTranslations.map(\.identifier).filter { !shown.contains($0) }
            : []
        shownOtherTranslations = others.isEmpty
            ? []
            : loadAggregatedTranslations(for: page.hafsKeys, editionIds: others)
    }

    func reloadTafseer() {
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

    // MARK: - Adjacent Verse Stepping

    /// Turns the page of the Translation and Tafseer screens and returns its first Hafs verse, or `nil`
    /// when there is no such page. The selection stays.
    @discardableResult
    public func stepToAdjacentVerse(delta: Int) -> VerseKey? {
        guard let current = pagerPage, let next = pager.page(from: current, delta: delta) else { return nil }
        show(next)
        return next.hafsKeys.first
    }

    var pager: VersePager {
        VersePager { [engine, rewayah] surah in
            (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
        }
    }

    /// Opens the pager on the first selected verse, keeps its page while one of its screens stays open, and
    /// drops the page on every other screen.
    func updatePager(script: MushafScript = .madani1421) {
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
                .map { previewText($0, script: script) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }
        loadTranslations(of: page)
        reloadTafseer()
    }

    // MARK: - Annotations (Flat 1-Tap Bookmarks, Highlights, Multi-Verse Notes, Clipboard, ShareCardPresenter)

    public var verseNotes: [MultiVerseNoteModel] = []
    public var activeNoteId: String?
}
