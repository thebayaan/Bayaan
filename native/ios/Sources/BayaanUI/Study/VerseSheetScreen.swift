import BayaanCoreModels
import Foundation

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
