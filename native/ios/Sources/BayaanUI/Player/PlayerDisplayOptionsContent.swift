import BayaanCoreModels
import SwiftUI

// MARK: - Display Options Content (`Aa` Popover / Sheet)

public struct PlayerDisplayOptionsContent: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    @Binding public var showTranslation: Bool
    @Binding public var showWordByWord: Bool
    @Binding public var arabicFontSize: CGFloat
    public let engine: (any BayaanEngineProtocol)?

    public init(
        showTranslation: Binding<Bool>,
        showWordByWord: Binding<Bool>,
        arabicFontSize: Binding<CGFloat>,
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self._showTranslation = showTranslation
        self._showWordByWord = showWordByWord
        self._arabicFontSize = arabicFontSize
        self.engine = engine
    }

    public var body: some View {
        let sizeValue = ListeningFormatting.localizeDigits("\(Int(arabicFontSize.rounded()))", language: language)
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: $showTranslation) {
                Text(
                    BayaanPlayerStudyL10n.t(
                        "sheets:adhkarLayout.showTranslation",
                        engine: engine,
                        language: language,
                        en: "Show Translation",
                        ar: "إظهار الترجمة"
                    )
                )
                .font(BayaanFont.ui(size: 14.5, weight: .semibold, language: language))
                .foregroundStyle(theme.text)
            }
            .tint(theme.readableAccent())
            .accessibilityIdentifier("display_option_translation_toggle")

            Toggle(isOn: $showWordByWord) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        BayaanPlayerStudyL10n.t(
                            "settings:mushafSettings.wordByWord",
                            engine: engine,
                            language: language,
                            en: "Word by Word",
                            ar: "كلمة بكلمة"
                        )
                    )
                    .font(BayaanFont.ui(size: 14.5, weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    Text(
                        BayaanPlayerStudyL10n.t(
                            "sheets:wordView.tapWord",
                            engine: engine,
                            language: language,
                            en: "Tap a word to study it",
                            ar: "اضغط على كلمة لدراستها"
                        )
                    )
                    .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
                }
            }
            .tint(theme.readableAccent())
            .accessibilityIdentifier("display_option_wbw_toggle")

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(
                        BayaanPlayerStudyL10n.t(
                            "settings:mushafSettings.arabicFontSize",
                            engine: engine,
                            language: language,
                            en: "Arabic Font Size",
                            ar: "حجم الخط العربي"
                        )
                    )
                    .font(BayaanFont.ui(size: 14.5, weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    Spacer()
                    Text(sizeValue)
                        .font(BayaanFont.ui(size: 13, weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .monospacedDigit()
                }
                Slider(
                    value: $arabicFontSize,
                    in: FullPlayerView.DisplayOptionsSnapshot.arabicFontSizeRange,
                    step: 1.3
                )
                    .tint(theme.readableAccent())
                    .accessibilityIdentifier("display_option_font_size_slider")
            }
        }
        .onChange(of: showTranslation) { _, _ in persistOptionsIfEngineAvailable() }
        .onChange(of: showWordByWord) { _, _ in persistOptionsIfEngineAvailable() }
        .onChange(of: arabicFontSize) { _, _ in persistOptionsIfEngineAvailable() }
    }

    private func persistOptionsIfEngineAvailable() {
        guard let engine else { return }
        FullPlayerView.savePersistedDisplayOptions(
            FullPlayerView.DisplayOptionsSnapshot(
                showTranslation: showTranslation,
                showWordByWord: showWordByWord,
                arabicFontSize: arabicFontSize
            ),
            to: engine
        )
    }
}
