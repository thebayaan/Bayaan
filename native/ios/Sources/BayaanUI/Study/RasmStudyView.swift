import BayaanCoreModels
import SwiftUI

// MARK: - 5. Rasm al-Uthmani (الرسم العثماني)

public struct RasmStudyView: View {
    @Environment(\.bayaanLanguage) private var language

    public let bundle: WordStudyBundleModel?
    /// The verse's words: the Mushaf row is left out without them.
    public let words: [WbwWord]
    public let themeSpec: MushafReadingThemeSpec
    public let fontScale: Float
    public let engine: (any BayaanEngineProtocol)?

    public init(
        bundle: WordStudyBundleModel?,
        words: [WbwWord] = [],
        themeSpec: MushafReadingThemeSpec,
        fontScale: Float,
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self.bundle = bundle
        self.words = words
        self.themeSpec = themeSpec
        self.fontScale = fontScale
        self.engine = engine
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    public var body: some View {
        let units = RasmWordUnit.units(from: bundle?.rasmNotes ?? [])
        let titleLabel = tr("sheets:wordStudy.rasm.title", en: "Rasm", ar: "الرسم")

        if units.isEmpty {
            EmptyStudyStateCard(
                title: titleLabel,
                message: tr("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد"),
                themeSpec: themeSpec
            )
        } else {
            let countDigits = ListeningFormatting.localizeDigits("\(units.count)", language: language)
            VStack(alignment: .leading, spacing: 10) {
                Text("\(titleLabel) (\(countDigits))")
                    .font(BayaanFont.ui(size: 13, weight: .bold, language: language))
                    .foregroundStyle(themeSpec.text)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ForEach(units, id: \.self) { unit in
                    let rangeDigits = unit.wordTo > unit.wordFrom
                        ? ListeningFormatting.localizeDigits("\(unit.wordFrom)–\(unit.wordTo)", language: language)
                        : ListeningFormatting.localizeDigits("\(unit.wordFrom)", language: language)
                    let wordBadge = BayaanPlayerStudyL10n.tWith(
                        "sheets:irab.wordN",
                        params: [TranslationParam(key: "n", value: rangeDigits)],
                        engine: engine,
                        language: language,
                        en: "word {{n}}",
                        ar: "الكلمة {{n}}"
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Text(wordBadge)
                            .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                            .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
                        RasmUnitView(
                            unit: unit,
                            mushafText: unit.mushafText(in: words),
                            arabicSize: CGFloat(22 * min(max(0.85, fontScale), 1.4)),
                            language: language,
                            themeSpec: themeSpec,
                            engine: engine
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(themeSpec.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(themeSpec.text.opacity(0.06), lineWidth: 1)
                    )
                }
            }
        }
    }
}
