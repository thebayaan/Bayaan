import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

// MARK: - Adhkar Layout Settings Sheet (`components/sheets/AdhkarLayoutSheet.tsx` 1:1)

public struct AdhkarLayoutSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let engine: any BayaanEngineProtocol
    @Bindable public var settings: AdhkarLayoutSettingsStore

    public init(
        engine: any BayaanEngineProtocol,
        settings: AdhkarLayoutSettingsStore = .shared
    ) {
        self.engine = engine
        self.settings = settings
    }

    public var body: some View {
        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            fixedHeightFraction: 0.60,
            dismissAccessibilityIdentifier: "adhkar_layout_sheet_dismiss"
        ) {
            VStack(spacing: 0) {
                Text(AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.title", fallback: language == .ar ? "تخطيط الأذكار" : "Adhkar Layout"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .padding(.vertical, BayaanScale.ms(10))

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
                        // 1. Arabic Font Size Card
                        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                            sectionHeader(
                                AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.arabicText", fallback: language == .ar ? "النص العربي" : "Arabic Text")
                            )
                            BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                                fontSizeControlBlock(
                                    label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.fontSize", fallback: language == .ar ? "حجم الخط" : "Font Size"),
                                    currentSize: settings.arabicFontSize,
                                    sampleText: "بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ",
                                    isArabic: true,
                                    identifierPrefix: "adhkar_layout_arabic"
                                ) { nextSize in
                                    settings.setArabicFontSize(nextSize, engine: engine)
                                }
                            }
                        }

                        // 2. Translation Toggle + Font Size Card
                        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                            sectionHeader(
                                AdhkarMetadataLookup.t(engine, "common:terms.translation", fallback: language == .ar ? "الترجمة" : "Translation")
                            )
                            BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                                toggleRow(
                                    label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.showTranslation", fallback: language == .ar ? "إظهار الترجمة" : "Show Translation"),
                                    isOn: Binding(
                                        get: { settings.showTranslation },
                                        set: { newVal in
                                            if newVal != settings.showTranslation {
                                                settings.toggleTranslation(engine: engine)
                                            }
                                        }
                                    ),
                                    identifier: "adhkar_layout_toggle_translation"
                                )
                                if settings.showTranslation {
                                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                                    fontSizeControlBlock(
                                        label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.fontSize", fallback: language == .ar ? "حجم الخط" : "Font Size"),
                                        currentSize: settings.translationFontSize,
                                        sampleText: "In the name of Allah, the Most Gracious, the Most Merciful",
                                        isArabic: false,
                                        identifierPrefix: "adhkar_layout_translation"
                                    ) { nextSize in
                                        settings.setTranslationFontSize(nextSize, engine: engine)
                                    }
                                }
                            }
                        }

                        // 3. Transliteration Toggle + Font Size Card
                        VStack(alignment: .leading, spacing: BayaanScale.ms(6)) {
                            sectionHeader(
                                AdhkarMetadataLookup.t(engine, "sheets:copy.transliteration", fallback: language == .ar ? "النطق اللاتيني" : "Transliteration")
                            )
                            BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                                toggleRow(
                                    label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.showTransliteration", fallback: language == .ar ? "إظهار النطق اللاتيني" : "Show Transliteration"),
                                    isOn: Binding(
                                        get: { settings.showTransliteration },
                                        set: { newVal in
                                            if newVal != settings.showTransliteration {
                                                settings.toggleTransliteration(engine: engine)
                                            }
                                        }
                                    ),
                                    identifier: "adhkar_layout_toggle_transliteration"
                                )
                                if settings.showTransliteration {
                                    BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                                    fontSizeControlBlock(
                                        label: AdhkarMetadataLookup.t(engine, "sheets:adhkarLayout.fontSize", fallback: language == .ar ? "حجم الخط" : "Font Size"),
                                        currentSize: settings.transliterationFontSize,
                                        sampleText: "Bismillahir Rahmanir Raheem",
                                        isArabic: false,
                                        identifierPrefix: "adhkar_layout_transliteration"
                                    ) { nextSize in
                                        settings.setTransliterationFontSize(nextSize, engine: engine)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, BayaanScale.ms(16))
                    .padding(.bottom, BayaanScale.ms(24))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("adhkar_layout_sheet")
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text.uppercased())
            .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: language))
            .tracking(BayaanTypographyRegistry.safeTracking(1.2, for: language))
            .foregroundStyle(theme.textSecondary.opacity(0.75))
            .padding(.leading, BayaanScale.ms(4))
    }

    private func toggleRow(label: String, isOn: Binding<Bool>, identifier: String) -> some View {
        HStack {
            Text(label)
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
                .accessibilityHidden(true)
            Spacer()
            Toggle(label, isOn: isOn)
                .labelsHidden()
                .tint(theme.primary)
                .scaleEffect(0.80)
                .accessibilityIdentifier(identifier)
        }
        .padding(.horizontal, BayaanScale.ms(14))
        .padding(.vertical, BayaanScale.ms(10))
    }

    private func fontSizeControlBlock(
        label: String,
        currentSize: CGFloat,
        sampleText: String,
        isArabic: Bool,
        identifierPrefix: String,
        onChange: @escaping (CGFloat) -> Void
    ) -> some View {
        let step = AdhkarLayoutSettingsStore.displayValue(forActualFontSize: currentSize)
        let canDec = step > AdhkarLayoutSettingsStore.displayMin
        let canInc = step < AdhkarLayoutSettingsStore.displayMax

        return VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
            HStack {
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                    .foregroundStyle(theme.text)

                Spacer()

                HStack(spacing: BayaanScale.ms(14)) {
                    Button {
                        guard canDec else { return }
                        onChange(AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: step - 1))
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: BayaanScale.ms(15), weight: .semibold))
                            .foregroundStyle(canDec ? theme.text : theme.textSecondary.opacity(0.45))
                            .frame(width: BayaanScale.ms(30), height: BayaanScale.ms(30))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canDec)
                    .accessibilityIdentifier("\(identifierPrefix)_minus")

                    Text(engine.formatNumber(Int64(step)))
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                        .monospacedDigit()
                        .foregroundStyle(theme.text)
                        .frame(minWidth: BayaanScale.ms(24))

                    Button {
                        guard canInc else { return }
                        onChange(AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: step + 1))
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: BayaanScale.ms(15), weight: .semibold))
                            .foregroundStyle(canInc ? theme.text : theme.textSecondary.opacity(0.45))
                            .frame(width: BayaanScale.ms(30), height: BayaanScale.ms(30))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canInc)
                    .accessibilityIdentifier("\(identifierPrefix)_plus")
                }
            }

            Group {
                if isArabic {
                    Text(sampleText)
                        .font(MushafFontLoader.shared.scheherazadeRegularFont(size: BayaanScale.ms(currentSize)))
                        .foregroundStyle(theme.text)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .rightToLeft)
                } else {
                    Text(sampleText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(currentSize), weight: .regular, language: language))
                        .foregroundStyle(theme.text)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            .padding(BayaanScale.ms(12))
            .background(
                theme.text.opacity(0.03),
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(10), style: .continuous)
            )
        }
        .padding(.horizontal, BayaanScale.ms(14))
        .padding(.vertical, BayaanScale.ms(12))
    }
}

// MARK: - Adhkar Copy Options Sheet (`components/sheets/AdhkarCopyOptionsSheet.tsx` 1:1)

public struct AdhkarCopyOptionsSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let dhikr: DhikrItem
    public let engine: any BayaanEngineProtocol
    /// iPad shows the options as a menu beside the copy button (`tabletPresentation="menu"`).
    public let asMenu: Bool
    public let onCopied: () -> Void

    @State private var includeArabic: Bool = true
    @State private var includeTranslation: Bool = false
    @State private var includeTransliteration: Bool = false

    public init(
        dhikr: DhikrItem,
        engine: any BayaanEngineProtocol,
        asMenu: Bool = false,
        onCopied: @escaping () -> Void = {}
    ) {
        self.dhikr = dhikr
        self.engine = engine
        self.asMenu = asMenu
        self.onCopied = onCopied
    }

    private var hasTransliteration: Bool {
        !dhikr.transliteration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasTranslation: Bool {
        !dhikr.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canCopy: Bool {
        includeArabic
            || (includeTransliteration && hasTransliteration)
            || (includeTranslation && hasTranslation)
    }

    public var body: some View {
        if asMenu {
            options
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 340)
                .padding(.top, BayaanScale.ms(12))
                .presentationBackground(theme.background)
                .presentationCompactAdaptation(.popover)
        } else {
            BayaanActionSheetContainer(
                backgroundColor: theme.background,
                textColor: theme.text,
                dismissAccessibilityIdentifier: "adhkar_copy_sheet_dismiss"
            ) {
                options
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(14)) {
            VStack(spacing: BayaanScale.ms(4)) {
                Text(AdhkarMetadataLookup.t(engine, "sheets:copy.optionsTitle", fallback: language == .ar ? "خيارات النسخ" : "Copy Options"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                Text(AdhkarMetadataLookup.t(engine, "sheets:copy.optionsSubtitle", fallback: language == .ar ? "اختر ما تريد نسخه" : "Select what to copy"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, BayaanScale.ms(4))

            BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                checkboxRow(
                    label: AdhkarMetadataLookup.t(engine, "sheets:copy.arabic", fallback: language == .ar ? "النص العربي" : "Arabic"),
                    checked: includeArabic,
                    identifier: "adhkar_copy_option_arabic"
                ) {
                    includeArabic.toggle()
                }

                BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                checkboxRow(
                    label: AdhkarMetadataLookup.t(engine, "common:terms.translation", fallback: language == .ar ? "الترجمة" : "Translation"),
                    checked: includeTranslation,
                    enabled: hasTranslation,
                    identifier: "adhkar_copy_option_translation"
                ) {
                    includeTranslation.toggle()
                }

                BayaanSheetCardDivider(textColor: theme.text, hairline: true)
                checkboxRow(
                    label: AdhkarMetadataLookup.t(engine, "sheets:copy.transliteration", fallback: language == .ar ? "النطق اللاتيني" : "Transliteration"),
                    checked: includeTransliteration,
                    enabled: hasTransliteration,
                    identifier: "adhkar_copy_option_transliteration"
                ) {
                    includeTransliteration.toggle()
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))

            Button(action: performCopy) {
                Text(AdhkarMetadataLookup.t(engine, "sheets:copy.copyToClipboard", fallback: language == .ar ? "نسخ إلى الحافظة" : "Copy to Clipboard"))
                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                    .foregroundStyle(theme.background)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, BayaanScale.ms(13))
                    .background(
                        canCopy ? theme.text : theme.text.opacity(0.25),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canCopy)
            .padding(.horizontal, BayaanScale.ms(16))
            .accessibilityIdentifier("adhkar_copy_confirm_button")
        }
        .padding(.bottom, BayaanScale.ms(20))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("adhkar_copy_options_sheet")
    }

    private func checkboxRow(
        label: String,
        checked: Bool,
        enabled: Bool = true,
        identifier: String,
        onToggle: @escaping () -> Void
    ) -> some View {
        Button(action: onToggle) {
            HStack(spacing: BayaanScale.ms(12)) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: BayaanScale.ms(20), weight: .medium))
                    .foregroundStyle(checked ? theme.primary : theme.textSecondary)
                Text(label)
                    .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .medium, language: language))
                    .foregroundStyle(theme.text)
                Spacer()
            }
            .padding(.horizontal, BayaanScale.ms(14))
            .padding(.vertical, BayaanScale.ms(13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityIdentifier(identifier)
    }

    private func performCopy() {
        var parts: [String] = []
        if includeArabic {
            let cleaned = engine.adhkarCopyText(dhikr.arabic)
            parts.append(cleaned.isEmpty ? dhikr.arabic : cleaned)
        }
        if includeTranslation && hasTranslation {
            let cleaned = engine.adhkarTranslationCopyText(dhikr.translation)
            parts.append(cleaned.isEmpty ? dhikr.translation : cleaned)
        }
        if includeTransliteration && hasTransliteration {
            let cleaned = engine.adhkarCopyText(dhikr.transliteration)
            parts.append(cleaned.isEmpty ? dhikr.transliteration : cleaned)
        }
        let finalText = parts.joined(separator: "\n\n")
        #if os(iOS)
        UIPasteboard.general.string = finalText
        BayaanHaptics.impact(.light)
        #endif
        onCopied()
        dismiss()
    }
}
