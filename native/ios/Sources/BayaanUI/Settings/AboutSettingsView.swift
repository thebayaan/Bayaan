import BayaanCoreModels
import SwiftUI

/// Exact 1:1 SwiftUI port of `origin/develop/app/(tabs)/(d.settings)/about.tsx` + `VersionDisplay.tsx`:
/// - `120x120@ms` app icon (`radius: ms(15)`), `VersionDisplay` (`ms(13)`), Tagline (`ms(17) Manrope-SemiBold`)
/// - Alhamdulillah & Our Mission sections
/// - 7 Feature cards (`offlineDownloads`, `customPlaylists`, `browseByJuz`, `audioControls`,
///   `highQualityAudio`, `curatedCollections`, `personalization`) hydrated from Rust `settingsAboutMetadata().featureKeys`
/// - 5 Coming Soon cards (`translations`, `wordByWord`, `bookmarking`, `learningTools`, `community`)
///   hydrated from Rust `settingsAboutMetadata().comingSoonKeys`
/// - Our Commitment section.
public struct AboutSettingsView: View {
    @Environment(\.bayaanTheme) private var theme

    @Bindable public var settingsStore: AppSettingsStore
    public let hideBackButtonInSplit: Bool
    public let onReplayWhatsNew: (() -> Void)?

    public init(
        settingsStore: AppSettingsStore,
        hideBackButtonInSplit: Bool = false,
        onReplayWhatsNew: (() -> Void)? = nil
    ) {
        self.settingsStore = settingsStore
        self.hideBackButtonInSplit = hideBackButtonInSplit
        self.onReplayWhatsNew = onReplayWhatsNew
    }

    public var body: some View {
        let isArabic = settingsStore.language == .ar
        let meta = settingsStore.engine.settingsAboutMetadata()
        let appName = meta.appName
        let featureKeys = meta.featureKeys
        let comingSoonKeys = meta.comingSoonKeys
        let navTitle = settingsStore.translateWithLocalized(
            "settings:layout.about",
            params: [TranslationParam(key: "appName", value: appName)],
            fallback: isArabic ? "عن \(appName)" : "About \(appName)"
        )

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Logo (`120x120@ms`, `borderRadius: ms(15)`, `marginVertical: ms(32)`)
                SettingsAppIconView(
                    size: BayaanScale.ms(120),
                    cornerRadius: BayaanScale.ms(15)
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, BayaanScale.ms(32))

                // VersionDisplay (`ms(13)`)
                Text(settingsStore.translateWithLocalized(
                    "settings:version.label",
                    params: [TranslationParam(key: "version", value: SettingsAppVersion.semanticVersion)],
                    fallback: isArabic
                        ? settingsStore.localizeDigits("الإصدار \(SettingsAppVersion.semanticVersion)")
                        : "Version \(SettingsAppVersion.semanticVersion)"
                ))
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(13),
                    weight: .regular,
                    language: settingsStore.language
                ))
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.bottom, BayaanScale.ms(8))
                .accessibilityIdentifier("about_version_label")

                // Tagline (`ms(17) Manrope-SemiBold`)
                Text(settingsStore.translateLocalized(
                    "settings:about.tagline",
                    fallback: isArabic
                        ? "رفيقك في الاستماع إلى تلاوة القرآن"
                        : "Your Companion for Quranic Recitation"
                ))
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(17),
                    weight: .semibold,
                    language: settingsStore.language
                ))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.bottom, BayaanScale.ms(32))

                // Alhamdulillah section
                narrativeSection(
                    heading: settingsStore.translateLocalized(
                        "settings:about.alhamdulillahHeading",
                        fallback: isArabic ? "الحمد لله" : "Alhamdulillah"
                    ),
                    body: settingsStore.translateLocalized(
                        "settings:about.alhamdulillahBody",
                        fallback: isArabic
                            ? "الحمد لله الذي أنعم علينا بشرف خدمة كتابه وخدمة الأمة. ونحن ممتنون غاية الامتنان لاختيارنا لتطوير هذه المنصة التي تصل الناس بتلاوة القرآن الكريم العذبة."
                            : "All praise is due to Allah for blessing us with the opportunity to serve His Book and the Ummah."
                    )
                )

                // Mission section
                narrativeSection(
                    heading: settingsStore.translateLocalized(
                        "settings:about.missionHeading",
                        fallback: isArabic ? "رسالتنا" : "Our Mission"
                    ),
                    body: settingsStore.translateWithLocalized(
                        "settings:about.missionBody",
                        params: [TranslationParam(key: "appName", value: appName)],
                        fallback: isArabic
                            ? "يسعى \(appName) إلى إتاحة تلاوة القرآن الكريم العذبة للجميع. ونحرص على تقديم تجربة استماع هادئة وسهلة، تضم أشهر القرّاء في العالم وبعض التلاوات الحصرية على \(appName)."
                            : "\(appName) is dedicated to making the beautiful recitation of the Holy Quran accessible to everyone."
                    )
                )

                // 7 Feature cards
                VStack(alignment: .leading, spacing: 0) {
                    SettingsPhoneSectionHeader(
                        settingsStore.translateLocalized(
                            "settings:about.featuresHeader",
                            fallback: isArabic ? "الميزات" : "Features"
                        ),
                        language: settingsStore.language,
                        tracking: settingsStore.latinTracking(1.2),
                        useTertiaryColor: true,
                        bottomPadding: BayaanScale.ms(10)
                    )

                    VStack(spacing: BayaanScale.ms(10)) {
                        ForEach(featureKeys, id: \.self) { key in
                            featureCard(
                                title: settingsStore.translateLocalized("settings:about.features.\(key).title", fallback: key),
                                description: settingsStore.translateLocalized("settings:about.features.\(key).description", fallback: "")
                            )
                        }
                    }
                }
                .padding(.bottom, BayaanScale.ms(28))

                // 5 Coming Soon cards
                VStack(alignment: .leading, spacing: 0) {
                    SettingsPhoneSectionHeader(
                        settingsStore.translateLocalized(
                            "settings:about.comingSoonHeader",
                            fallback: isArabic ? "قريبًا" : "Coming Soon"
                        ),
                        language: settingsStore.language,
                        tracking: settingsStore.latinTracking(1.2),
                        useTertiaryColor: true,
                        bottomPadding: BayaanScale.ms(10)
                    )

                    Text(settingsStore.translateLocalized(
                        "settings:about.comingSoonIntro",
                        fallback: isArabic
                            ? "نعمل بجد لنقدّم لك مزيدًا من الميزات التي تُثري رحلتك مع القرآن، ومنها:"
                            : "We're working hard to bring you even more features to enhance your Quranic journey, including:"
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
                    .padding(.vertical, BayaanLineHeight.verticalPad(
                        targetLineHeight: BayaanScale.ms(20),
                        fontSize: BayaanScale.ms(13),
                        weight: .regular,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, BayaanScale.ms(12))

                    VStack(spacing: BayaanScale.ms(10)) {
                        ForEach(comingSoonKeys, id: \.self) { key in
                            featureCard(
                                title: settingsStore.translateLocalized("settings:about.comingSoon.\(key).title", fallback: key),
                                description: settingsStore.translateLocalized("settings:about.comingSoon.\(key).description", fallback: "")
                            )
                        }
                    }
                }
                .padding(.bottom, BayaanScale.ms(28))

                // Commitment section
                narrativeSection(
                    heading: settingsStore.translateLocalized(
                        "settings:about.commitmentHeading",
                        fallback: isArabic ? "التزامنا" : "Our Commitment"
                    ),
                    body: settingsStore.translateWithLocalized(
                        "settings:about.commitmentBody",
                        params: [TranslationParam(key: "appName", value: appName)],
                        fallback: isArabic
                            ? "نلتزم بالتحسين المستمر والحفاظ على أعلى معايير الجودة. ويعمل فريقنا بجد ليبقى \(appName) منصة موثوقة تليق بتلاوة القرآن الكريم."
                            : "We are committed to continuous improvement and maintaining the highest standards of quality."
                    )
                )
            }
            .padding(.horizontal, BayaanScale.ms(24))
            .padding(.vertical, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(160))
            .settingsPageColumnCap()
        }
        .background(theme.background.ignoresSafeArea())
        .settingsSubpageChrome(
            title: navTitle,
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_subpage_about")
    }

    private func narrativeSection(heading: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
            Text(heading)
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(14),
                    weight: .semibold,
                    language: settingsStore.language
                ))
                .foregroundStyle(theme.text.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)

            Text(body)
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
                .padding(.vertical, BayaanLineHeight.verticalPad(
                    targetLineHeight: BayaanScale.ms(20),
                    fontSize: BayaanScale.ms(13),
                    weight: .regular,
                    language: settingsStore.language
                ))
                .foregroundStyle(theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, BayaanScale.ms(28))
    }

    private func featureCard(title: String, description: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: BayaanScale.ms(14), style: .continuous)
        return VStack(alignment: .leading, spacing: BayaanScale.ms(3)) {
            Text(title)
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(13.5),
                    weight: .semibold,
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
        .padding(BayaanScale.ms(14))
        .background(theme.text.opacity(0.04), in: shape)
        .overlay(shape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
    }
}
