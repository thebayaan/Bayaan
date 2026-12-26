import BayaanCoreModels

/// How the Mushaf is saved to look, apart from its text and theme. The reader and its settings page each
/// have a store, so the page takes these up when the reader has changed them.
struct SavedReadingAppearance: Equatable {
    private let tajweed: Bool
    private let rewayahDiffs: Bool
    private let pageDesign: MushafPageDesign
    private let fontScale: Float
    private let textWeight: MushafTextWeight
    private let themes: Bool
    private let wordByWord: Bool
    private let readingAids: ReadingAidsSettingsModel
    private let allahHighlight: AllahHighlightStyle
    private let readingMode: MushafReadingMode
    private let scrollDirection: String
    private let translationSize: Int
    private let transliterationSize: Int
    private let checksRecitation: Bool
    private let vibratesOnMistakes: Bool

    @MainActor
    init(_ settings: AppSettingsStore) {
        tajweed = settings.tajweedEnabled
        rewayahDiffs = settings.rewayahDiffsEnabled
        pageDesign = settings.pageDesign
        fontScale = settings.arabicFontScale
        textWeight = settings.arabicTextWeight
        themes = settings.showThemes
        wordByWord = settings.wbwEnabled
        readingAids = settings.readingAids
        allahHighlight = settings.allahHighlight
        readingMode = settings.readingMode
        scrollDirection = settings.scrollDirection
        translationSize = settings.translationFontSizeLevel
        transliterationSize = settings.transliterationFontSizeLevel
        checksRecitation = settings.recitationCheckMistakes
        vibratesOnMistakes = settings.recitationMistakeHaptics
    }

    @MainActor
    func apply(to store: MushafReaderStore) {
        store.applyInitialSettingsSnapshot { store in
            func put<Value: Equatable>(_ value: Value, _ property: ReferenceWritableKeyPath<MushafReaderStore, Value>) {
                if store[keyPath: property] != value { store[keyPath: property] = value }
            }
            put(tajweed, \.tajweedEnabled)
            put(rewayahDiffs, \.showRewayahDiffs)
            put(pageDesign, \.pageDesign)
            put(fontScale, \.fontScale)
            put(textWeight, \.arabicTextWeight)
            put(themes, \.showThemes)
            put(wordByWord, \.wbwInlineEnabled)
            put(readingAids.showTranslation, \.showTranslationsInVerseMode)
            put(readingAids.showTransliteration, \.showTransliterationInVerseMode)
            put(readingAids.wbwShowTranslation, \.wbwShowTranslation)
            put(readingAids.wbwShowTransliteration, \.wbwShowTransliteration)
            put(allahHighlight != .none, \.allahNameHighlightEnabled)
            put(scrollDirection, \.scrollDirection)
            put(translationSize, \.translationFontSizeLevel)
            put(transliterationSize, \.transliterationFontSizeLevel)
            put(checksRecitation, \.recitationCheckMistakes)
            put(vibratesOnMistakes, \.recitationMistakeHaptics)
            // Without a highlight the setting holds no colour, and the store keeps the one it has.
            if let palette = AllahNameHighlightPalette(rawValue: allahHighlight.rawValue) {
                put(palette, \.allahNamePalette)
            }
            // Last: in list mode a changed reading aid above would load verses for a page nobody sees.
            put(readingMode, \.readingMode)
        }
    }
}
