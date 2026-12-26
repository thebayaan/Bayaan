import BayaanCoreModels
import SwiftUI

/// Exact 1:1 SwiftUI port of `origin/develop/app/(tabs)/(d.settings)/credits.tsx`:
/// - Hydrated 100% from Rust `engine.settingsCreditsSections()` (**exact 6 sections / 26 items**)
/// - Respects `item.preserveLatinDigits` (`localizeDigits: !item.preserveLatinDigits`) so license strings
///   like `CC BY 4.0`, `CC BY-SA 4.0`, and Tanzil `1.1`/`3.0` retain Latin digits in Arabic mode!
/// - Tappable rows open external links with trailing `external-link` icon (`ms(14)`, `text@35%`, never flipped);
///   link-less Special Thanks rows render non-interactively without dimming.
public struct CreditsSettingsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.openURL) private var openURL

    @Bindable public var settingsStore: AppSettingsStore
    public let hideBackButtonInSplit: Bool

    public init(
        settingsStore: AppSettingsStore,
        hideBackButtonInSplit: Bool = false
    ) {
        self.settingsStore = settingsStore
        self.hideBackButtonInSplit = hideBackButtonInSplit
    }

    public var body: some View {
        let isArabic = settingsStore.language == .ar
        let engine = settingsStore.engine
        let meta = engine.settingsAboutMetadata()
        let sections = engine.settingsCreditsSections()
        let title = settingsStore.translateLocalized(
            "settings:layout.credits",
            fallback: isArabic ? "شكر وتقدير" : "Credits"
        )

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text(settingsStore.translateWithLocalized(
                    "settings:credits.intro",
                    params: [TranslationParam(key: "appName", value: meta.appName)],
                    fallback: isArabic
                        ? "ما كان لـ \(meta.appName) أن يرى النور لولا الجهود الرائعة لهذه المشاريع والجهات والأفراد. ونحن ممتنون لهم كثيرًا على إسهاماتهم في خدمة المجتمع المسلم وعالم التقنية."
                        : "\(meta.appName) wouldn't be possible without the incredible work of these projects, organizations, and individuals."
                ))
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(13),
                    weight: .regular,
                    language: settingsStore.language
                ))
                .lineSpacing(BayaanLineHeight.spacing(
                    targetLineHeight: BayaanScale.ms(20),
                    fontSize: BayaanScale.ms(13),
                    weight: .regular,
                    language: settingsStore.language
                ))
                .foregroundStyle(theme.textTertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.bottom, BayaanScale.ms(28))

                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 0) {
                        SettingsPhoneSectionHeader(
                            settingsStore.translateLocalized(section.sectionI18nKey, fallback: section.id),
                            language: settingsStore.language,
                            tracking: settingsStore.latinTracking(1.2),
                            useTertiaryColor: true,
                            bottomPadding: BayaanScale.ms(6)
                        )

                        SettingsCardSurface(cornerRadius: BayaanScale.ms(14), useLiquidGlass: false) {
                            ForEach(Array(section.items.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 {
                                    SettingsCardDivider(horizontalInset: BayaanScale.ms(16), useLiquidGlass: false)
                                }
                                creditRow(item, meta: meta)
                            }
                        }
                    }
                    .padding(.bottom, BayaanScale.ms(20))
                }

                Text(settingsStore.translateWithLocalized(
                    "settings:credits.footer",
                    params: [TranslationParam(key: "appName", value: meta.appName)],
                    fallback: isArabic
                        ? "صُنع بـ ❤️ من فريق \(meta.appName)"
                        : "Made with ❤️ by the \(meta.appName) team"
                ))
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(13),
                    weight: .medium,
                    language: settingsStore.language
                ))
                .foregroundStyle(theme.textTertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, BayaanScale.ms(24))
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.vertical, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(160))
            .settingsPageColumnCap()
        }
        .background(theme.background.ignoresSafeArea())
        .settingsSubpageChrome(
            title: title,
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_subpage_credits")
    }

    @ViewBuilder
    private func creditRow(_ item: CreditItemSpecModel, meta: AboutSettingsMetadataModel) -> some View {
        let titleText: String = {
            if let literal = item.titleLiteral, !literal.isEmpty {
                return literal
            }
            if let key = item.titleI18nKey {
                return settingsStore.translateLocalized(key, fallback: key)
            }
            return ""
        }()

        let descriptionText: String = {
            let localizeDigits = !item.preserveLatinDigits
            var params: [TranslationParam] = []
            if item.interpolatesAppName {
                params.append(TranslationParam(key: "appName", value: meta.appName))
            }
            if item.interpolatesSupportUrl {
                params.append(TranslationParam(key: "supportUrl", value: meta.supportUrl))
            }
            if params.isEmpty {
                return settingsStore.translateLocalized(
                    item.descriptionI18nKey,
                    localizeDigits: localizeDigits,
                    fallback: item.descriptionI18nKey
                )
            }
            return settingsStore.translateWithLocalized(
                item.descriptionI18nKey,
                params: params,
                localizeDigits: localizeDigits,
                fallback: item.descriptionI18nKey
            )
        }()

        let content = HStack(spacing: BayaanScale.ms(12)) {
            VStack(alignment: .leading, spacing: BayaanScale.ms(2)) {
                Text(titleText)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(13.5),
                        weight: .semibold,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.text.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(descriptionText)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(11.5),
                        weight: .regular,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if item.link != nil {
                SettingsVectorIconView(
                    .featherExternalLink,
                    size: BayaanScale.ms(14),
                    color: theme.text.opacity(0.35),
                    flipInRTL: false
                )
            }
        }
        .padding(.vertical, BayaanScale.ms(12))
        .padding(.horizontal, BayaanScale.ms(16))
        .contentShape(Rectangle())

        if let link = item.link, !link.isEmpty {
            Button {
                SettingsExternalLinkOpener.openRawURL(link, openURL: openURL)
            } label: {
                content
            }
            .buttonStyle(SettingsRowPressStyle(pressedColor: theme.text.opacity(0.06)))
            .accessibilityAddTraits(.isLink)
            .accessibilityIdentifier("credits_item_\(item.id)")
        } else {
            content
                .accessibilityIdentifier("credits_item_\(item.id)")
        }
    }
}
