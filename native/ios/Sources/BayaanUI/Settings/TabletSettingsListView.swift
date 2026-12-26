import BayaanCoreModels
import SwiftUI

/// Exact 1:1 SwiftUI port of `origin/develop/components/settings/TabletSettingsList.tsx`:
/// - `28pt Manrope-Bold` screen title (`common:tabs.settings`, `.isHeader`)
/// - `ThemePickerView` under `Appearance` header
/// - Grouped `12pt`-radius cards (`text@4%`, `1pt` border `text@6%`, hairline divider `text@8%` with `52pt` start inset)
/// - `52pt` min-height rows with `28x28` monochrome translucent icon tile (`radius: 7`, `text@6%`), `18pt` custom / `16pt` Feather icons
/// - Split-view mode (`selectedRoute != nil`): omits row descriptions and internal chevrons, keeps external link glyphs,
///   marks selected row with `text@8%` + `.isSelected`, moves Privacy analytics description to `13pt` footnote below card!
/// - Narrow iPad standalone mode (`selectedRoute == nil`): shows row descriptions (`13pt`), internal chevrons (`14pt`, RTL-flipped),
///   and analytics description inside the Privacy switch row!
public struct TabletSettingsListView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.openURL) private var openURL

    @Bindable public var settingsStore: AppSettingsStore
    @Binding public var themeMode: BayaanThemeMode
    public let selectedRoute: String?
    public let onOpenRoute: (SettingsRoute) -> Void

    private static let iconTileSize: CGFloat = 28
    private static let rowHorizontalPadding: CGFloat = 12
    private static let dividerStartInset: CGFloat = 12 + 28 + 12 // 52pt

    public init(
        settingsStore: AppSettingsStore,
        themeMode: Binding<BayaanThemeMode>,
        selectedRoute: String? = nil,
        onOpenRoute: @escaping (SettingsRoute) -> Void
    ) {
        self.settingsStore = settingsStore
        self._themeMode = themeMode
        self.selectedRoute = selectedRoute
        self.onOpenRoute = onOpenRoute
    }

    private var inSplit: Bool {
        selectedRoute != nil
    }

    public var body: some View {
        let isArabic = settingsStore.language == .ar
        let engine = settingsStore.engine
        let meta = engine.settingsAboutMetadata()
        let sections = SettingsHubCatalog.sections(engine: engine)
        let analyticsNote = settingsStore.translateWithLocalized(
            "settings:index.analytics.description",
            params: [TranslationParam(key: "appName", value: meta.appName)],
            fallback: isArabic
                ? "ساعد في تحسين \(meta.appName) بإحصاءات استخدام مجهولة الهوية وغير شخصية. لا تتم مشاركة اسمك أو حسابك مطلقًا."
                : "Help improve \(meta.appName) with anonymous, non-personal analytics. Your name and account are never shared."
        )

        VStack(alignment: .leading, spacing: 0) {
            Text(settingsStore.translateLocalized(
                "common:tabs.settings",
                fallback: isArabic ? "الإعدادات" : "Settings"
            ))
                .font(BayaanFont.ui(size: 28, weight: .bold, language: settingsStore.language))
                .foregroundStyle(theme.text)
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("tablet_settings_title")

            tabletSectionHeader(
                settingsStore.translateLocalized(
                    "settings:index.appearance",
                    fallback: isArabic ? "المظهر" : "Appearance"
                )
            )
            ThemePickerView(settingsStore: settingsStore, themeMode: $themeMode)

            ForEach(sections) { section in
                let headerTitle = section.interpolatesAppName
                    ? settingsStore.translateWithLocalized(
                        section.headerI18nKey,
                        params: [TranslationParam(key: "appName", value: meta.appName)],
                        fallback: section.headerFallback
                    )
                    : settingsStore.translateLocalized(section.headerI18nKey, fallback: section.headerFallback)

                VStack(alignment: .leading, spacing: 0) {
                    tabletSectionHeader(headerTitle)
                    tabletGroupCard {
                        ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                            if index > 0 {
                                tabletDivider
                            }
                            tabletItemRow(item, appName: meta.appName)
                        }
                    }
                }
            }

            // Privacy Section (`TabletSettingsList.tsx:220-241`)
            tabletSectionHeader(
                settingsStore.translateLocalized(
                    "settings:index.analytics.section",
                    fallback: isArabic ? "الخصوصية" : "PRIVACY"
                )
            )
            tabletGroupCard {
                let analyticsTitle = settingsStore.translateLocalized(
                    "settings:index.analytics.title",
                    fallback: isArabic ? "مشاركة بيانات استخدام مجهولة الهوية" : "Share anonymous usage data"
                )
                HStack(spacing: 12) {
                    iconTile(icon: .featherBarChart2, isFeather: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(analyticsTitle)
                            .font(BayaanFont.ui(size: 16, weight: .medium, language: settingsStore.language))
                            .foregroundStyle(theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !inSplit {
                            Text(analyticsNote)
                                .font(BayaanFont.ui(size: 13, weight: .regular, language: settingsStore.language))
                                .foregroundStyle(theme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Toggle("", isOn: $settingsStore.analyticsConsent)
                        .labelsHidden()
                        .tint(theme.text.opacity(0.65))
                        .accessibilityLabel(analyticsTitle)
                        .accessibilityIdentifier("settings_analytics_toggle")
                }
                .padding(.horizontal, Self.rowHorizontalPadding)
                .padding(.vertical, 8)
                .frame(minHeight: 52)
            }

            if inSplit {
                Text(analyticsNote)
                    .font(BayaanFont.ui(size: 13, weight: .regular, language: settingsStore.language))
                    .lineSpacing(BayaanLineHeight.spacing(
                        targetLineHeight: 18,
                        fontSize: 13,
                        weight: .regular,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                    .padding(.horizontal, 4)
            }

            #if DEBUG
            // Developer Section — strictly `__DEV__` / `DEBUG` only (`TabletSettingsList.tsx:243-261`)
            tabletSectionHeader("DEVELOPER")
            tabletGroupCard {
                HStack(spacing: 12) {
                    iconTile(icon: .featherTool, isFeather: true)
                    Text("Floating Dev Menu")
                        .font(BayaanFont.ui(size: 16, weight: .medium, language: .en))
                        .foregroundStyle(theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Toggle("", isOn: $settingsStore.showFloatingDevMenu)
                        .labelsHidden()
                        .tint(theme.text.opacity(0.65))
                        .accessibilityLabel("Floating Dev Menu")
                        .accessibilityIdentifier("settings_dev_menu_toggle")
                }
                .padding(.horizontal, Self.rowHorizontalPadding)
                .padding(.vertical, 8)
                .frame(minHeight: 52)
            }
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(inSplit ? "tablet_settings_split_list" : "tablet_settings_home_list")
    }

    private func tabletSectionHeader(_ text: String) -> some View {
        Text(settingsStore.language.isRTL ? text : text.uppercased())
            .font(BayaanFont.ui(size: 12, weight: .bold, language: settingsStore.language))
            .tracking(settingsStore.latinTracking(0.8))
            .foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 24)
            .padding(.bottom, 8)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func tabletGroupCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(spacing: 0) {
            content()
        }
        .padding(1)
        .background(theme.text.opacity(0.04), in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1))
    }

    private var tabletDivider: some View {
        Rectangle()
            .fill(theme.text.opacity(0.08))
            .frame(height: 1.0 / max(displayScale, 1.0))
            .padding(.leading, Self.dividerStartInset)
    }

    private func iconTile(icon: SettingsVectorIconKind, isFeather: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(theme.text.opacity(0.06))
                .frame(width: Self.iconTileSize, height: Self.iconTileSize)
            SettingsVectorIconView(
                icon,
                size: isFeather ? 16 : 18,
                color: theme.text
            )
        }
    }

    private func tabletItemRow(_ item: SettingsHubItemSpec, appName: String) -> some View {
        let title = item.interpolatesAppNameInTitle
            ? settingsStore.translateWithLocalized(
                item.titleI18nKey,
                params: [TranslationParam(key: "appName", value: appName)],
                fallback: item.titleFallback
            )
            : settingsStore.translateLocalized(item.titleI18nKey, fallback: item.titleFallback)

        let description = item.interpolatesAppNameInDescription
            ? settingsStore.translateWithLocalized(
                item.descriptionI18nKey,
                params: [TranslationParam(key: "appName", value: appName)],
                fallback: item.descriptionFallback
            )
            : settingsStore.translateLocalized(item.descriptionI18nKey, fallback: item.descriptionFallback)

        let isSelected = item.route != nil && item.route?.rawValue == selectedRoute
        let showChevron = !item.isExternal && !inSplit

        return Button {
            if let route = item.route {
                onOpenRoute(route)
            } else if let extKind = item.externalKind {
                SettingsExternalLinkOpener.open(
                    kind: extKind,
                    settingsStore: settingsStore,
                    openURL: openURL
                )
            }
        } label: {
            HStack(spacing: 12) {
                iconTile(icon: item.icon, isFeather: item.isFeatherIcon)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(BayaanFont.ui(size: 16, weight: .medium, language: settingsStore.language))
                        .foregroundStyle(theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !inSplit {
                        Text(description)
                            .font(BayaanFont.ui(size: 13, weight: .regular, language: settingsStore.language))
                            .foregroundStyle(theme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if item.isExternal {
                    SettingsVectorIconView(
                        .featherExternalLink,
                        size: 14,
                        color: theme.textSecondary,
                        flipInRTL: false
                    )
                } else if showChevron {
                    SettingsVectorIconView(
                        .featherChevronRight,
                        size: 14,
                        color: theme.textSecondary,
                        flipInRTL: true
                    )
                }
            }
            .padding(.horizontal, Self.rowHorizontalPadding)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .background(isSelected ? theme.text.opacity(0.08) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowPressStyle(pressedColor: isSelected ? Color.clear : theme.text.opacity(0.05)))
        .accessibilityLabel(title)
        .accessibilityHint(inSplit ? "" : description)
        .accessibilityAddTraits(item.isExternal ? [.isLink] : (isSelected ? [.isSelected] : []))
        .accessibilityIdentifier("settings_row_\(item.id)")
    }
}

/// Scrollable leading pane used in iPad Split-View (`width: 340pt`, `paddingHorizontal: 16`).
public struct TabletSettingsListPaneView: View {
    @Environment(\.bayaanTheme) private var theme

    @Bindable public var settingsStore: AppSettingsStore
    @Binding public var themeMode: BayaanThemeMode
    public let selectedRoute: String
    public let onOpenRoute: (SettingsRoute) -> Void

    public init(
        settingsStore: AppSettingsStore,
        themeMode: Binding<BayaanThemeMode>,
        selectedRoute: String,
        onOpenRoute: @escaping (SettingsRoute) -> Void
    ) {
        self.settingsStore = settingsStore
        self._themeMode = themeMode
        self.selectedRoute = selectedRoute
        self.onOpenRoute = onOpenRoute
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            TabletSettingsListView(
                settingsStore: settingsStore,
                themeMode: $themeMode,
                selectedRoute: selectedRoute,
                onOpenRoute: onOpenRoute
            )
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 36)
        }
        .background(theme.background)
    }
}

/// Standalone narrow-iPad Settings Home (`maxWidth: 640pt`, `paddingHorizontal: 24`, pushes subpages).
public struct TabletSettingsHomeView: View {
    @Environment(\.bayaanTheme) private var theme

    @Bindable public var settingsStore: AppSettingsStore
    @Binding public var themeMode: BayaanThemeMode
    public let onOpenRoute: (SettingsRoute) -> Void

    public init(
        settingsStore: AppSettingsStore,
        themeMode: Binding<BayaanThemeMode>,
        onOpenRoute: @escaping (SettingsRoute) -> Void
    ) {
        self.settingsStore = settingsStore
        self._themeMode = themeMode
        self.onOpenRoute = onOpenRoute
    }

    public var body: some View {
        let maxColumnWidth = CGFloat(settingsStore.engine.settingsAboutMetadata().pageMaxWidth)
        ScrollView(.vertical, showsIndicators: false) {
            TabletSettingsListView(
                settingsStore: settingsStore,
                themeMode: $themeMode,
                selectedRoute: nil,
                onOpenRoute: onOpenRoute
            )
            .frame(maxWidth: maxColumnWidth > 0 ? maxColumnWidth : 640)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 48)
        }
        .background(theme.background.ignoresSafeArea())
    }
}
