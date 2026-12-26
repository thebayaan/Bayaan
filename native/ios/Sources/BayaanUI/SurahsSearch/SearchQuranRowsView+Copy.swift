import BayaanCoreModels
import SwiftUI

/// Wording and row choices of the Quran results (RN `quranResultRows.ts` and `QuranResultRowView.tsx`).
internal enum QuranResultCopy {
    enum Note: Equatable {
        case allWords
        case hafs
    }

    // MARK: Row choices

    /// The one note under a header; "all words" wins over the Hafs text.
    static func note(matchKind: QuranTextMatchKindModel?, showHafsNote: Bool) -> Note? {
        if matchKind == .allWords { return .allWords }
        return showHafsNote ? .hafs : nil
    }

    /// The candidate roots that are not the one on screen.
    static func otherRoots(_ candidates: [QuranRootModel], shown: QuranRootModel) -> [QuranRootModel] {
        candidates.filter { $0.id != shown.id }
    }

    /// The ayahs to list for a root; a form of another root is ignored.
    static func rootHits(
        _ result: QuranRootSearchHitsModel,
        selectedLemmaId: UInt32?,
        lemmaHits: [SearchHit]?
    ) -> [SearchHit] {
        guard let selectedLemmaId,
              let lemmaHits,
              result.lemmas.contains(where: { $0.id == selectedLemmaId })
        else { return result.hits }
        return lemmaHits
    }

    // MARK: Wording

    static func noteText(_ note: Note, engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        switch note {
        case .allWords:
            return BayaanPlayerStudyL10n.t(
                "reader:quranSearch.allWordsNote",
                engine: engine,
                language: language,
                en: "No ayah has these words in this order. These ayahs have all of them:",
                ar: "لا توجد آية فيها هذه الكلمات بهذا الترتيب، وهذه آيات فيها كلها:"
            )
        case .hafs:
            return BayaanPlayerStudyL10n.t(
                "reader:quranSearch.hafsNote",
                engine: engine,
                language: language,
                en: "Searched in the Hafs text",
                ar: "البحث في نص رواية حفص"
            )
        }
    }

    static func searchFailed(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.t(
            "reader:quranSearch.loadFailed",
            engine: engine,
            language: language,
            en: "Couldn't search the Quran text.",
            ar: "تعذّر البحث في نص القرآن."
        )
    }

    /// What VoiceOver reads on the spinner while the first ayahs are looked up.
    static func searching(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.t(
            "reader:quranSearch.searching",
            engine: engine,
            language: language,
            en: "Searching the Quran…",
            ar: "جارٍ البحث في القرآن…"
        )
    }

    /// The advice under "No results found".
    static func noResultsHint(
        isQuranQuery: Bool,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        if isQuranQuery {
            return BayaanPlayerStudyL10n.t(
                "reader:quranSearch.noAyahsHint",
                engine: engine,
                language: language,
                en: "Try fewer words or another spelling",
                ar: "جرّب كلمات أقل أو إملاءً آخر"
            )
        }
        return BayaanPlayerStudyL10n.t(
            "home:search.noResultsHint",
            engine: engine,
            language: language,
            en: "Try different keywords or check the spelling",
            ar: "جرّب كلمات أخرى أو تحقّق من الإملاء"
        )
    }

    static func hitHint(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.t(
            "reader:quranSearch.hitHint",
            engine: engine,
            language: language,
            en: "Opens the ayah in the Mushaf",
            ar: "يفتح الآية في المصحف"
        )
    }

    static func ayahsTitle(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.t(
            "common:terms.ayahs",
            engine: engine,
            language: language,
            en: "Ayahs",
            ar: "آيات"
        )
    }

    static func matchCount(_ count: Int, engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.tPlural(
            "reader:quranSearch.matchCount",
            count: count,
            engine: engine,
            language: language,
            enOne: "{{count}} match",
            enOther: "{{count}} matches",
            arZero: "لا مواضع",
            arOne: "موضع واحد",
            arTwo: "موضعان",
            arFew: "{{count}} مواضع",
            arMany: "{{count}} موضعًا",
            arOther: "{{count}} موضع"
        )
    }

    static func textSummary(
        ayahs: Int,
        matches: Int,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let ayahsText = BayaanPlayerStudyL10n.tPlural(
            "reader:quranSearch.ayahCount",
            count: ayahs,
            engine: engine,
            language: language,
            enOne: "{{count}} ayah",
            enOther: "{{count}} ayahs",
            arZero: "لا آيات",
            arOne: "آية واحدة",
            arTwo: "آيتان",
            arFew: "{{count}} آيات",
            arMany: "{{count}} آية",
            arOther: "{{count}} آية"
        )
        return BayaanPlayerStudyL10n.tWith(
            "reader:quranSearch.summary",
            params: [
                TranslationParam(key: "ayahs", value: ayahsText),
                TranslationParam(key: "matches", value: matchCount(matches, engine: engine, language: language)),
            ],
            engine: engine,
            language: language,
            en: "{{ayahs}} · {{matches}}",
            ar: "{{ayahs}} · {{matches}}"
        )
    }

    static func wordCount(_ count: Int, engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.tPlural(
            "reader:quranSearch.wordCount",
            count: count,
            engine: engine,
            language: language,
            enOne: "{{count}} word",
            enOther: "{{count}} words",
            arZero: "لا كلمات",
            arOne: "كلمة واحدة",
            arTwo: "كلمتان",
            arFew: "{{count}} كلمات",
            arMany: "{{count}} كلمة",
            arOther: "{{count}} كلمة"
        )
    }

    static func rootSummary(
        words: Int,
        ayahs: Int,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        // After "in": Arabic takes the genitive here (آيتين).
        let ayahsText = BayaanPlayerStudyL10n.tPlural(
            "reader:quranSearch.inAyahCount",
            count: ayahs,
            engine: engine,
            language: language,
            enOne: "{{count}} ayah",
            enOther: "{{count}} ayahs",
            arZero: "أي آية",
            arOne: "آية واحدة",
            arTwo: "آيتين",
            arFew: "{{count}} آيات",
            arMany: "{{count}} آية",
            arOther: "{{count}} آية"
        )
        return BayaanPlayerStudyL10n.tWith(
            "reader:quranSearch.rootSummary",
            params: [
                TranslationParam(key: "words", value: wordCount(words, engine: engine, language: language)),
                TranslationParam(key: "ayahs", value: ayahsText),
            ],
            engine: engine,
            language: language,
            en: "{{words}} in {{ayahs}}",
            ar: "{{words}} في {{ayahs}}"
        )
    }

    static func rootLetters(_ root: QuranRootModel) -> String {
        root.root.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func rootTitle(
        _ root: QuranRootModel,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        rootText("reader:quranSearch.rootTitle", root, engine: engine, language: language)
    }

    static func rootSuggestion(
        _ root: QuranRootModel,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        rootText("reader:quranSearch.rootSuggestion", root, engine: engine, language: language)
    }

    private static func rootText(
        _ key: String,
        _ root: QuranRootModel,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        BayaanPlayerStudyL10n.tWith(
            key,
            params: [TranslationParam(key: "root", value: "\u{2068}\(rootLetters(root))\u{2069}")],
            engine: engine,
            language: language,
            en: "Root {{root}}",
            ar: "الجذر {{root}}"
        )
    }

    static func rootSuggestionHint(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.t(
            "reader:quranSearch.rootSuggestionHint",
            engine: engine,
            language: language,
            en: "Every word from this root",
            ar: "كل الكلمات من هذا الجذر"
        )
    }

    /// Says how many ayahs the tap adds, not how many are left.
    static func showMore(remaining: Int, engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.tPlural(
            "reader:quranSearch.showMore",
            count: min(remaining, M5SearchLayoutConstants.quranPageSize),
            engine: engine,
            language: language,
            enOne: "Show {{count}} more",
            enOther: "Show {{count}} more",
            arZero: "لا مزيد",
            arOne: "عرض آية أخرى",
            arTwo: "عرض آيتين أخريين",
            arFew: "عرض {{count}} آيات أخرى",
            arMany: "عرض {{count}} آية أخرى",
            arOther: "عرض {{count}} آية أخرى"
        )
    }

    static func allForms(engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.t(
            "reader:quranSearch.allForms",
            engine: engine,
            language: language,
            en: "All forms",
            ar: "كل الصيغ"
        )
    }

    /// A form's name; the corpus's homonym number (مَٰلِك2) takes the app's digits.
    static func lemmaName(
        _ lemma: QuranRootLemmaModel,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        if let name = lemmaText(lemma) {
            return ListeningFormatting.localizeDigits(name, language: language)
        }
        return BayaanPlayerStudyL10n.t(
            "reader:quranSearch.otherForms",
            engine: engine,
            language: language,
            en: "Other forms",
            ar: "صيغ أخرى"
        )
    }

    /// The Quranic text of a form; `nil` for the words without a lemma.
    static func lemmaText(_ lemma: QuranRootLemmaModel) -> String? {
        guard let text = lemma.lemma?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        return text
    }

    static func lemmaChipLabel(
        name: String,
        words: Int,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        BayaanPlayerStudyL10n.tWith(
            "reader:quranSearch.lemmaChip",
            params: [
                TranslationParam(key: "lemma", value: name),
                TranslationParam(key: "words", value: wordCount(words, engine: engine, language: language)),
            ],
            engine: engine,
            language: language,
            en: "{{lemma}}, {{words}}",
            ar: "{{lemma}}، {{words}}"
        )
    }
}
