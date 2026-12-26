import BayaanCoreModels

/// The runs of a tafsir paragraph. A section model that carries only text gives one plain run.
enum TafseerParagraphRuns {
    static func of(_ text: String) -> [TafseerInlineSpanModel] {
        [TafseerInlineSpanModel(kind: .text, text: text)]
    }

    static func of(_ spans: [TafseerInlineSpanModel]) -> [TafseerInlineSpanModel] {
        spans
    }
}

/// How each kind of tafsir text is set (`TafseerHtmlRenderer.tsx`, `createStyles`). Arabic editions are set
/// in Scheherazade New; Quran quotes are in every edition.
struct TafseerSpanStyle: Equatable, Sendable {
    /// Points at 100%, before the screen factor.
    var size: Double
    var usesScheherazade: Bool
    var usesSecondaryColor = false
    var opacity: Double = 1
    var isMedium = false
    var isItalic = false

    static func heading(isRTL: Bool) -> TafseerSpanStyle {
        TafseerSpanStyle(size: isRTL ? 20 : 17, usesScheherazade: isRTL)
    }

    static func of(_ kind: TafseerSpanKindModel, isRTL: Bool) -> TafseerSpanStyle {
        let body: Double = isRTL ? 18 : 15
        switch kind {
        case .text:
            return TafseerSpanStyle(size: body, usesScheherazade: isRTL, usesSecondaryColor: true)
        case .narrator:
            return TafseerSpanStyle(size: body, usesScheherazade: isRTL, opacity: 0.7, isMedium: true)
        case .hadith:
            return TafseerSpanStyle(size: body, usesScheherazade: isRTL, opacity: 0.6, isItalic: true)
        case .quranQuote:
            return TafseerSpanStyle(size: 20, usesScheherazade: true)
        case .reference:
            return TafseerSpanStyle(size: 13, usesScheherazade: isRTL, usesSecondaryColor: true, opacity: 0.75)
        }
    }
}
