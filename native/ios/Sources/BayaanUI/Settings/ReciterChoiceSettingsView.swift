import BayaanCoreModels
import SwiftUI

/// Exact 1:1 SwiftUI port of `origin/develop/app/(tabs)/(d.settings)/reciter-choice.tsx`:
/// - Subtitle (`settings:reciterChoice.subtitle`)
/// - `SELECTION PREFERENCE` card with `Ask Every Time` + scaled `Toggle` (`.scaleEffect(0.80)`)
/// - When `!askEveryTime`: `DEFAULT SELECTION METHOD` + 3 cards (`browseAll`, `useDefault`, `randomReciter`)
///   with `40x40@ms` circular icon badges, selected `text@8%` background, and trailing `check-circle` `ms(20)`.
public struct ReciterChoiceSettingsView: View {
    @Environment(\.bayaanTheme) private var theme

    @Bindable public var settingsStore: AppSettingsStore
    public let hideBackButtonInSplit: Bool

    private struct MethodOption: Identifiable {
        let action: ReciterChoiceAction
        let titleKey: String
        let titleFallback: String
        let titleArFallback: String
        let descKey: String
        let descFallback: String
        let descArFallback: String
        let icon: SettingsVectorIconKind

        var id: String { action.rawValue }
    }

    private static let options: [MethodOption] = [
        MethodOption(
            action: .browseAll,
            titleKey: "settings:reciterChoice.browseAll",
            titleFallback: "Browse All Reciters",
            titleArFallback: "تصفّح جميع القرّاء",
            descKey: "settings:reciterChoice.browseAllDescription",
            descFallback: "Search through our complete collection of reciters",
            descArFallback: "ابحث في مجموعتنا الكاملة من القرّاء",
            icon: .featherSearch
        ),
        MethodOption(
            action: .useDefault,
            titleKey: "settings:reciterChoice.useDefault",
            titleFallback: "Use Default Reciter",
            titleArFallback: "استخدام القارئ الافتراضي",
            descKey: "settings:reciterChoice.useDefaultDescription",
            descFallback: "Always use your selected default reciter",
            descArFallback: "استخدم دائمًا القارئ الافتراضي الذي اخترته",
            icon: .featherUser
        ),
        MethodOption(
            action: .randomReciter,
            titleKey: "settings:reciterChoice.random",
            titleFallback: "Random Reciter",
            titleArFallback: "قارئ عشوائي",
            descKey: "settings:reciterChoice.randomDescription",
            descFallback: "Play each surah with a reciter picked at random",
            descArFallback: "شغّل كل سورة بصوت قارئ يُختار عشوائيًا",
            icon: .featherShuffle
        ),
    ]

    public init(
        settingsStore: AppSettingsStore,
        hideBackButtonInSplit: Bool = false
    ) {
        self.settingsStore = settingsStore
        self.hideBackButtonInSplit = hideBackButtonInSplit
    }

    public var body: some View {
        let isArabic = settingsStore.language == .ar
        let title = settingsStore.translateLocalized(
            "settings:layout.reciterChoice",
            fallback: isArabic ? "اختيار القارئ" : "Reciter Choice"
        )

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text(settingsStore.translateLocalized(
                    "settings:reciterChoice.subtitle",
                    fallback: isArabic
                        ? "اختر طريقة اختيار القارئ عند تشغيل السور"
                        : "Choose how you want to select reciters when playing Surahs"
                ))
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
                .foregroundStyle(theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, BayaanScale.ms(24))

                // Selection Preference
                VStack(alignment: .leading, spacing: 0) {
                    SettingsPhoneSectionHeader(
                        settingsStore.translateLocalized(
                            "settings:reciterChoice.preferenceHeader",
                            fallback: isArabic ? "تفضيل الاختيار" : "Selection Preference"
                        ),
                        language: settingsStore.language,
                        tracking: settingsStore.latinTracking(1.2),
                        useTertiaryColor: true
                    )

                    let cardShape = RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
                    let askEveryTimeTitle = settingsStore.translateLocalized(
                        "settings:reciterChoice.askEveryTime",
                        fallback: isArabic ? "السؤال في كل مرة" : "Ask Every Time"
                    )
                    HStack(spacing: BayaanScale.ms(12)) {
                        VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                            Text(askEveryTimeTitle)
                                .font(BayaanFont.ui(
                                    size: BayaanScale.ms(13.5),
                                    weight: .medium,
                                    language: settingsStore.language
                                ))
                                .foregroundStyle(theme.text.opacity(0.85))
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Text(settingsStore.translateLocalized(
                                "settings:reciterChoice.askEveryTimeDescription",
                                fallback: isArabic
                                    ? "اختر قارئًا في كل مرة تشغّل فيها"
                                    : "Choose a reciter each time you play"
                            ))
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

                        Toggle("", isOn: $settingsStore.askEveryTime)
                            .labelsHidden()
                            .tint(theme.text.opacity(0.65))
                            .scaleEffect(0.80, anchor: .center)
                            .accessibilityLabel(askEveryTimeTitle)
                            .accessibilityIdentifier("reciter_choice_ask_every_time_toggle")
                    }
                    .padding(BayaanScale.ms(14))
                    .background(theme.text.opacity(0.04), in: cardShape)
                    .overlay(cardShape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
                }
                .padding(.bottom, BayaanScale.ms(24))

                if !settingsStore.askEveryTime {
                    VStack(alignment: .leading, spacing: 0) {
                        SettingsPhoneSectionHeader(
                            settingsStore.translateLocalized(
                                "settings:reciterChoice.methodHeader",
                                fallback: isArabic ? "طريقة الاختيار الافتراضية" : "Default Selection Method"
                            ),
                            language: settingsStore.language,
                            tracking: settingsStore.latinTracking(1.2),
                            useTertiaryColor: true
                        )

                        VStack(spacing: BayaanScale.ms(8)) {
                            ForEach(Self.options) { option in
                                methodCard(option)
                            }
                        }
                    }
                    .padding(.bottom, BayaanScale.ms(24))
                }
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.top, BayaanScale.ms(12))
            .padding(.bottom, BayaanScale.ms(160))
            .settingsPageColumnCap()
        }
        .background(theme.background.ignoresSafeArea())
        .settingsSubpageChrome(
            title: title,
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
        .onAppear { settingsStore.refreshReciterChoiceFromEngine() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_subpage_reciter_choice")
    }

    private func methodCard(_ option: MethodOption) -> some View {
        let isSelected = settingsStore.defaultReciterSelection == option.action
        let cardShape = RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
        let isArabic = settingsStore.language == .ar
        let title = settingsStore.translateLocalized(
            option.titleKey,
            fallback: isArabic ? option.titleArFallback : option.titleFallback
        )
        let description = settingsStore.translateLocalized(
            option.descKey,
            fallback: isArabic ? option.descArFallback : option.descFallback
        )

        return Button {
            SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
            settingsStore.defaultReciterSelection = option.action
        } label: {
            HStack(spacing: BayaanScale.ms(12)) {
                ZStack {
                    Circle()
                        .fill(theme.text.opacity(isSelected ? 0.08 : 0.04))
                        .frame(width: BayaanScale.ms(40), height: BayaanScale.ms(40))
                    SettingsVectorIconView(
                        option.icon,
                        size: BayaanScale.ms(20),
                        color: theme.text.opacity(0.70)
                    )
                }

                VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                    Text(title)
                        .font(BayaanFont.ui(
                            size: BayaanScale.ms(13.5),
                            weight: isSelected ? .semibold : .medium,
                            language: settingsStore.language
                        ))
                        .foregroundStyle(theme.text.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text(description)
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

                if isSelected {
                    SettingsVectorIconView(
                        .featherCheckCircle,
                        size: BayaanScale.ms(20),
                        color: theme.text.opacity(0.70)
                    )
                }
            }
            .padding(BayaanScale.ms(14))
            .background(theme.text.opacity(isSelected ? 0.08 : 0.04), in: cardShape)
            .overlay(cardShape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
            .contentShape(cardShape)
        }
        .buttonStyle(SettingsRowPressStyle(pressedColor: isSelected ? Color.clear : theme.text.opacity(0.06)))
        .clipShape(cardShape)
        .accessibilityLabel("\(title), \(description)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("reciter_choice_option_\(option.action.rawValue)")
    }
}
