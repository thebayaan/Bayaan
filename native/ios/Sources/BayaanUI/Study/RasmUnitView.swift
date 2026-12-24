import BayaanCoreModels
import SwiftUI

/// The rasm of one word (`RasmSection.tsx`): its mushaf spelling, its standard spelling with the
/// differing letters coloured, and one line per difference.
struct RasmUnitView: View {
    let unit: RasmWordUnit
    /// Left out when the app does not know every word of the unit.
    let mushafText: String?
    let arabicSize: CGFloat
    let language: LanguageCode
    let themeSpec: MushafReadingThemeSpec
    let engine: (any BayaanEngineProtocol)?

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private var standardText: AttributedString {
        var result = AttributedString()
        for run in unit.standardRuns {
            var piece = AttributedString(run.text)
            piece.foregroundColor = run.marked ? themeSpec.accent : themeSpec.text
            result.append(piece)
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let mushafText {
                row(
                    label: tr("sheets:wordStudy.rasm.uthmani", en: "Mushaf", ar: "العثماني"),
                    value: Text(mushafText).foregroundStyle(themeSpec.text)
                )
            }
            row(
                label: tr("sheets:wordStudy.rasm.imlaei", en: "Standard", ar: "الإملائي"),
                value: Text(standardText)
            )
            // Two differences of a word can be the same in every field, so the index is the identity.
            ForEach(Array(unit.notes.enumerated()), id: \.offset) { _, note in
                noteLine(note)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
    }

    private func row(label: String, value: Text) -> some View {
        HStack {
            Text(label)
                .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                .foregroundStyle(themeSpec.textSecondary.opacity(0.75))
            Spacer()
            value
                // The Uthmani font draws the standard sukun (U+0652) as the mushaf's silent-letter ring.
                .font(MushafFontLoader.shared.scheherazadeRegularFont(size: arabicSize))
                .environment(\.layoutDirection, .rightToLeft)
        }
    }

    private func noteLine(_ note: RasmNoteModel) -> some View {
        let kind = note.kind.localizedLabel(engine: engine, language: language)
        let explanation = WordStudyTextFormatter.formatRasmExplanation(
            note.localizedExplanation(engine: engine, language: language),
            isRTL: language.isRTL
        )
        let kindText = Text("\(kind): ")
            .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: language))
        let explanationText = Text(explanation)
            .font(BayaanFont.ui(size: 12.5, weight: .regular, language: language))
        return (kindText + explanationText)
            .foregroundStyle(themeSpec.textSecondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
