import BayaanCoreModels
import SwiftUI

/// Exact 1:1 SwiftUI port of `origin/develop/app/(tabs)/(d.settings)/language.tsx` backed by
/// Rust `bayaan-i18n`:
/// - On iOS (`languageFollowsSystemSettings === true`): displays `common:language.iosNote` as top
///   subtitle, renders ONLY shipped languages (`English`, `العربية`), and presents a native iOS
///   Settings alert (`Cancel` / `Open Settings`) when tapping the non-selected language (`M8-03`).
/// - On non-iOS: includes `"System default"` and applies live Rust `bayaan-i18n` switch.
/// - Accessibility: radio selection traits, Dynamic Type, VoiceOver labels, Reduce Motion respected.
public struct LanguageSettingsView: View {
    @Environment(\.bayaanTheme) private var theme
    @State private var viewActions = BayaanViewActions()

    @Bindable public var settingsStore: AppSettingsStore
    @Binding public var language: LanguageCode
    public let hideBackButtonInSplit: Bool

    @State private var showIosSettingsAlert: Bool = false

    private struct LanguageOption: Identifiable {
        let value: String // "system" | "en" | "ar"
        let label: String
        let hint: String?
        let fontLanguage: LanguageCode

        var id: String { value }
    }

    public init(
        settingsStore: AppSettingsStore,
        language: Binding<LanguageCode>,
        hideBackButtonInSplit: Bool = false
    ) {
        self.settingsStore = settingsStore
        self._language = language
        self.hideBackButtonInSplit = hideBackButtonInSplit
    }

    private var followsSystemSettings: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    private var options: [LanguageOption] {
        let shipped = settingsStore.shippedLanguages
        let configsByCode = Dictionary(
            uniqueKeysWithValues: settingsStore.supportedLanguageConfigs.map { ($0.code, $0) }
        )

        let isArabic = settingsStore.language == .ar
        var list: [LanguageOption] = []
        if !followsSystemSettings {
            list.append(
                LanguageOption(
                    value: "system",
                    label: settingsStore.translateLocalized(
                        "common:language.system",
                        fallback: isArabic ? "لغة النظام" : "System default"
                    ),
                    hint: settingsStore.translateLocalized(
                        "common:language.systemDescription",
                        fallback: isArabic ? "اتباع لغة الجهاز" : "Follow the device language"
                    ),
                    fontLanguage: settingsStore.language
                )
            )
        }

        for code in shipped {
            let config = configsByCode[code] ?? settingsStore.engine.languageConfig(for: code)
            list.append(
                LanguageOption(
                    value: code.rawValue,
                    label: config.endonym,
                    hint: nil,
                    fontLanguage: code
                )
            )
        }
        return list
    }

    private var openURL: OpenURLAction { viewActions.openURL }

    public var body: some View {
        viewBody.readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        let isArabic = settingsStore.language == .ar
        let title = settingsStore.translateLocalized(
            "common:language.title",
            fallback: isArabic ? "اللغة" : "Language"
        )
        let subtitleText = followsSystemSettings
            ? settingsStore.translateLocalized(
                "common:language.iosNote",
                fallback: isArabic
                    ? "يحفظ iOS لغة بيان في الإعدادات. عند تغييرها هناك، يُعاد فتح التطبيق باللغة الجديدة."
                    : "iOS keeps Bayaan's language in Settings. When you change it there, the app reopens in the new language."
            )
            : settingsStore.translateLocalized(
                "common:language.restartNote",
                fallback: isArabic
                    ? "تُطبَّق اللغة الجديدة بعد إعادة تشغيل التطبيق."
                    : "A new language applies after the app restarts."
            )

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text(subtitleText)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(11.5),
                        weight: .regular,
                        language: settingsStore.language
                    ))
                    .lineSpacing(BayaanLineHeight.spacing(
                        targetLineHeight: BayaanScale.ms(18),
                        fontSize: BayaanScale.ms(11.5),
                        weight: .regular,
                        language: settingsStore.language
                    ))
                    .padding(.vertical, BayaanLineHeight.verticalPad(
                        targetLineHeight: BayaanScale.ms(18),
                        fontSize: BayaanScale.ms(11.5),
                        weight: .regular,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, BayaanScale.ms(24))

                VStack(spacing: BayaanScale.ms(8)) {
                    ForEach(options) { option in
                        languageCard(option)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("language_options_list")
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(160))
            .settingsPageColumnCap()
        }
        .background(theme.background.ignoresSafeArea())
        .settingsSubpageChrome(
            title: title,
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
        .alert(
            settingsStore.translateLocalized(
                "common:language.iosSettingsTitle",
                fallback: isArabic ? "تغيير اللغة من الإعدادات" : "Change language in Settings"
            ),
            isPresented: $showIosSettingsAlert
        ) {
            Button(
                settingsStore.translateLocalized(
                    "common:actions.cancel",
                    fallback: isArabic ? "إلغاء" : "Cancel"
                ),
                role: .cancel
            ) {}
            Button(
                settingsStore.translateLocalized(
                    "common:language.openSettings",
                    fallback: isArabic ? "فتح الإعدادات" : "Open Settings"
                )
            ) {
                SettingsExternalLinkOpener.openSystemAppSettings(openURL: openURL)
            }
        } message: {
            Text(
                settingsStore.translateLocalized(
                    "common:language.iosSettingsMessage",
                    fallback: isArabic
                        ? "اضغط على «اللغة» في إعدادات بيان واختر لغة، وسيُعاد فتح التطبيق بها."
                        : "Tap Language in Bayaan's Settings and pick a language. The app reopens in it."
                )
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_subpage_language")
    }

    private func languageCard(_ option: LanguageOption) -> some View {
        let isSelected = followsSystemSettings
            ? (settingsStore.language.rawValue == option.value)
            : (settingsStore.languagePreference == option.value)
        let shape = RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)

        return Button {
            guard !isSelected else { return }
            SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
            if followsSystemSettings {
                showIosSettingsAlert = true
            } else {
                let resolved = settingsStore.applyLanguagePreference(option.value)
                language = resolved.resolvedLanguage
            }
        } label: {
            HStack(spacing: BayaanScale.ms(12)) {
                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                    let capEnglishHeight = option.hint == nil && !option.fontLanguage.isRTL && !settingsStore.language.isRTL
                    Text(option.label)
                        .font(BayaanFont.ui(
                            size: BayaanScale.ms(13.5),
                            weight: isSelected ? .semibold : .medium,
                            language: option.fontLanguage
                        ))
                        .foregroundStyle(theme.text.opacity(0.85))
                        .frame(
                            maxWidth: .infinity,
                            minHeight: option.hint == nil ? BayaanScale.ms(16.85) : nil,
                            maxHeight: capEnglishHeight ? BayaanScale.ms(16.85) : nil,
                            alignment: .leading
                        )
                        .padding(.bottom, option.hint == nil ? BayaanScale.ms(2) : 0)

                    if let hint = option.hint {
                        Text(hint)
                            .font(BayaanFont.ui(
                                size: BayaanScale.ms(11.5),
                                weight: .regular,
                                language: settingsStore.language
                            ))
                            .lineSpacing(BayaanLineHeight.spacing(
                                targetLineHeight: BayaanScale.ms(17),
                                fontSize: BayaanScale.ms(11.5),
                                weight: .regular,
                                language: settingsStore.language
                            ))
                            .foregroundStyle(theme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if isSelected {
                    SettingsVectorIconView(
                        .featherCheck,
                        size: BayaanScale.ms(20),
                        color: theme.text.opacity(0.70)
                    )
                    .frame(height: BayaanScale.ms(21))
                }
            }
            .padding(BayaanScale.ms(14) + 1)
            .background(theme.text.opacity(isSelected ? 0.08 : 0.04), in: shape)
            .overlay(shape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(SettingsRowPressStyle(pressedColor: isSelected ? Color.clear : theme.text.opacity(0.06)))
        .clipShape(shape)
        .accessibilityLabel(option.label)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("language_option_\(option.value)")
    }
}
