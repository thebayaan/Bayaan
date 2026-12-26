import BayaanCoreModels

/// What the word card decides about its i'rab and morphology lines (`IrabContent.tsx`, `WordCard.tsx`).
enum IrabCardRules {
    /// An implied entry's stored label is Arabic in every language; the app names it in its own.
    static func label(of entry: IrabEntryModel, engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        guard entry.kind == .implied else { return entry.label }
        return BayaanPlayerStudyL10n.t("sheets:irab.implied", engine: engine, language: language, en: "Implied", ar: "مقدَّر")
    }

    /// The facts beside the root and lemma that show. A word with neither (a particle) shows them all
    /// at once; `headed` says that it has one of them.
    static func shownFacts<Fact>(_ others: [Fact], headed: Bool, showMore: Bool) -> [Fact] {
        !headed || showMore ? others : []
    }
}
