import BayaanCoreModels
import SwiftUI

// MARK: - Font Scale Toolbar Stepper

struct StudyFontScaleStepper: View {
    @Environment(\.bayaanLanguage) private var language
    let fontScale: Float
    let themeSpec: MushafReadingThemeSpec
    let engine: (any BayaanEngineProtocol)?
    let onFontScaleChange: (Float) -> Void

    init(
        fontScale: Float,
        themeSpec: MushafReadingThemeSpec,
        engine: (any BayaanEngineProtocol)? = nil,
        onFontScaleChange: @escaping (Float) -> Void
    ) {
        self.fontScale = fontScale
        self.themeSpec = themeSpec
        self.engine = engine
        self.onFontScaleChange = onFontScaleChange
    }

    private var sizeLabel: String {
        BayaanPlayerStudyL10n.t(
            "settings:mushafSettings.fontSize", engine: engine, language: language, en: "Font Size", ar: "حجم الخط"
        )
    }

    var body: some View {
        let pct = Int((fontScale * 100).rounded())
        HStack(spacing: 0) {
            Button {
                onFontScaleChange(max(0.8, fontScale - 0.1))
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(themeSpec.text)
                    .frame(width: 28, height: 28)
                    .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(fontScale <= 0.82)
            .accessibilityLabel("\(sizeLabel) −")

            Text(BayaanPlayerStudyL10n.percent(pct, engine: engine, language: language))
                .font(BayaanFont.ui(size: 12, weight: .semibold, language: language))
                .foregroundStyle(themeSpec.text)
                .frame(minWidth: 42)

            Button {
                onFontScaleChange(min(1.6, fontScale + 0.1))
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(themeSpec.text)
                    .frame(width: 28, height: 28)
                    .background(themeSpec.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(fontScale >= 1.58)
            .accessibilityLabel("\(sizeLabel) +")
        }
    }
}
