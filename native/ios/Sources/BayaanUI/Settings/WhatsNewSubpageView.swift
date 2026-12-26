import BayaanCoreModels
import SwiftUI

/// Exact 1:1 SwiftUI port of `origin/develop/app/(tabs)/(d.settings)/whats-new.tsx` +
/// `components/changelog/ChangelogContent.tsx`:
/// - Hydrated from Rust `settingsLatestChangelogRelease()` and `settingsChangelogDisplaySections()`
///   (`features` ✨, `improvements` ⚡, `fixes` 🔧 — never `technical`)
/// - `64x64@ms` app icon (`radius: ms(16)`) + UTC-formatted release date with localized digits
/// - Highlights list (exact Ionicons outline vectors `ms(26)`, title `ms(17) Manrope-Bold`,
///   description `ms(13) opacity 0.7`, `lineHeight: ms(18)`)
/// - Full changelog bullets (`5x5@ms`, `text@30%`, `lineHeight: ms(20)`).
public struct WhatsNewSubpageView: View {
    @Environment(\.bayaanTheme) private var theme

    @Bindable public var settingsStore: AppSettingsStore
    public let hideBackButtonInSplit: Bool
    public let onReplayWhatsNew: (() -> Void)?

    @State private var latestRelease: ChangelogReleaseModel?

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
        let title = settingsStore.translateLocalized(
            "settings:layout.whatsNew",
            fallback: isArabic ? "ما الجديد" : "What's New"
        )

        ZStack {
            theme.background.ignoresSafeArea()

            if let latest = latestRelease {
                ScrollView(.vertical, showsIndicators: false) {
                    ChangelogContentView(
                        release: latest,
                        settingsStore: settingsStore,
                        showVersion: true,
                        showFullDetails: true
                    )
                    .padding(.horizontal, BayaanScale.ms(24))
                    .padding(.bottom, BayaanScale.ms(160))
                    .settingsPageColumnCap()
                }
            } else {
                Text(settingsStore.translateLocalized(
                    "settings:whatsNew.empty",
                    fallback: isArabic ? "لا يتوفر سجل للتغييرات" : "No changelog available"
                ))
                    .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .regular, language: settingsStore.language))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .settingsSubpageChrome(
            title: title,
            language: settingsStore.language,
            hideBackButton: hideBackButtonInSplit
        )
        .onAppear {
            if let latest = try? settingsStore.engine.settingsLatestChangelogRelease() {
                latestRelease = latest
            } else if let first = (try? settingsStore.engine.settingsChangelogReleases())?.first {
                latestRelease = first
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_subpage_whats_new")
    }
}

/// Reusable Changelog renderer (`components/changelog/ChangelogContent.tsx` 1:1).
public struct ChangelogContentView: View {
    @Environment(\.bayaanTheme) private var theme

    public let release: ChangelogReleaseModel
    public let settingsStore: AppSettingsStore
    public let showVersion: Bool
    public let showFullDetails: Bool
    public let showAppIcon: Bool

    public init(
        release: ChangelogReleaseModel,
        settingsStore: AppSettingsStore,
        showVersion: Bool = true,
        showFullDetails: Bool = false,
        showAppIcon: Bool = true
    ) {
        self.release = release
        self.settingsStore = settingsStore
        self.showVersion = showVersion
        self.showFullDetails = showFullDetails
        self.showAppIcon = showAppIcon
    }

    public var body: some View {
        let displaySections = settingsStore.engine.settingsChangelogDisplaySections()

        VStack(alignment: .leading, spacing: 0) {
            if showVersion {
                VStack(spacing: BayaanScale.ms(12)) {
                    if showAppIcon {
                        SettingsAppIconView(
                            size: BayaanScale.ms(64),
                            cornerRadius: BayaanScale.ms(16)
                        )
                    }
                    Text(versionDateLabel)
                        .font(BayaanFont.ui(
                            size: BayaanScale.ms(14),
                            weight: .regular,
                            language: settingsStore.language
                        ))
                        .foregroundStyle(theme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, BayaanScale.ms(32))
            }

            if !release.highlights.isEmpty {
                VStack(alignment: .leading, spacing: BayaanScale.ms(16)) {
                    ForEach(release.highlights) { highlight in
                        HStack(alignment: .top, spacing: BayaanScale.ms(14)) {
                            SettingsIoniconView(
                                name: highlight.icon,
                                size: BayaanScale.ms(26),
                                color: theme.text
                            )

                            VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                                Text(highlight.title)
                                    .font(BayaanFont.ui(
                                        size: BayaanScale.ms(17),
                                        weight: .bold,
                                        language: settingsStore.language
                                    ))
                                    .foregroundStyle(theme.text)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text(highlight.description)
                                    .font(BayaanFont.ui(
                                        size: BayaanScale.ms(13),
                                        weight: .regular,
                                        language: settingsStore.language
                                    ))
                                    .lineSpacing(BayaanLineHeight.spacing(
                                        targetLineHeight: BayaanScale.ms(18),
                                        fontSize: BayaanScale.ms(13),
                                        weight: .regular,
                                        language: settingsStore.language
                                    ))
                                    .foregroundStyle(theme.textSecondary.opacity(0.70))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.vertical, BayaanScale.ms(12))
                    }
                }
                .padding(.bottom, BayaanScale.ms(24))
            }

            if showFullDetails, let full = release.fullChangelog {
                VStack(alignment: .leading, spacing: BayaanScale.ms(24)) {
                    ForEach(displaySections) { spec in
                        let items = itemsForSection(spec.key, in: full)
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                                HStack(spacing: BayaanScale.ms(8)) {
                                    Text(spec.icon)
                                        .font(.system(size: BayaanScale.ms(18)))
                                    Text(settingsStore.translateLocalized(spec.i18nKey, fallback: sectionFallback(spec.key)))
                                        .font(BayaanFont.ui(
                                            size: BayaanScale.ms(16),
                                            weight: .semibold,
                                            language: settingsStore.language
                                        ))
                                        .foregroundStyle(theme.text)
                                }
                                .padding(.bottom, BayaanScale.ms(4))
                                .accessibilityAddTraits(.isHeader)

                                ForEach(Array(items.enumerated()), id: \.offset) { _, entry in
                                    HStack(alignment: .top, spacing: BayaanScale.ms(12)) {
                                        Circle()
                                            .fill(theme.text.opacity(0.30))
                                            .frame(width: BayaanScale.ms(5), height: BayaanScale.ms(5))
                                            .padding(.top, BayaanScale.ms(8))

                                        Text(entry)
                                            .font(BayaanFont.ui(
                                                size: BayaanScale.ms(14),
                                                weight: .regular,
                                                language: settingsStore.language
                                            ))
                                            .lineSpacing(BayaanLineHeight.spacing(
                                                targetLineHeight: BayaanScale.ms(20),
                                                fontSize: BayaanScale.ms(14),
                                                weight: .regular,
                                                language: settingsStore.language
                                            ))
                                            .foregroundStyle(theme.text)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .padding(.leading, BayaanScale.ms(8))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var versionDateLabel: String {
        let formattedDate = Self.formatUTCDate(release.releaseDate, language: settingsStore.language)
        let localizedDate = settingsStore.localizeDigits(formattedDate)
        return settingsStore.translateWithLocalized(
            "settings:changelog.versionDate",
            params: [
                TranslationParam(key: "version", value: release.version),
                TranslationParam(key: "date", value: localizedDate),
            ],
            fallback: settingsStore.language == .ar
                ? settingsStore.localizeDigits("الإصدار \(release.version) · \(localizedDate)")
                : "Version \(release.version) · \(localizedDate)"
        )
    }

    private func itemsForSection(_ key: String, in full: FullChangelogDetailsModel) -> [String] {
        switch key {
        case "features": return full.features
        case "improvements": return full.improvements
        case "fixes": return full.fixes
        default: return [] // `technical` is intentionally never rendered (`ChangelogContent.tsx:30-34`)
        }
    }

    private func sectionFallback(_ key: String) -> String {
        let isArabic = settingsStore.language == .ar
        switch key {
        case "features": return isArabic ? "ميزات جديدة" : "New Features"
        case "improvements": return isArabic ? "تحسينات" : "Improvements"
        case "fixes": return isArabic ? "إصلاح الأخطاء" : "Bug Fixes"
        default: return key.capitalized
        }
    }

    /// Formats ISO calendar dates (`YYYY-MM-DD`) strictly in UTC so Western timezones never shift back a day.
    private static func formatUTCDate(_ isoDate: String, language: LanguageCode) -> String {
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)

        guard let date = parser.date(from: isoDate) else { return isoDate }

        let display = DateFormatter()
        display.dateStyle = .long
        display.timeStyle = .none
        display.locale = Locale(identifier: language == .ar ? "ar" : "en_US")
        display.timeZone = TimeZone(secondsFromGMT: 0)
        return display.string(from: date)
    }
}
