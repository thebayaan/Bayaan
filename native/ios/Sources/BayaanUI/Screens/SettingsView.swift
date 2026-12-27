import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Complete M8 Settings Hub + All 11 Subpages + iPad 2-Column Split-View (`>= 900pt`),
/// Narrow iPad Standalone (`< 900pt`), and Phone Stack (`origin/develop/app/(tabs)/(d.settings)/` 1:1).
///
/// Architectural invariants:
/// - 100% backed by Rust `UserDb`, `bayaan-i18n`, and `BayaanSettingsBridge` (zero `UserDefaults`)
/// - iPad Split-View predicate (`width >= 900pt`), selected route resolution, and sibling navigation
///   state machine driven directly by Rust (`settingsIsSplitViewActive`, `settingsSelectedRoute`, `settingsPlanSplitNav`)
/// - ZERO Khatmah, ZERO DeclaredAgeRange, ZERO Release developer sections.
public struct SettingsView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.displayScale) private var displayScale
    @State private var viewActions = BayaanViewActions()

    public let engine: any BayaanEngineProtocol
    @Binding public var themeMode: BayaanThemeMode
    @Binding public var script: MushafScript
    @Binding public var rewayah: RewayahId
    @Binding public var language: LanguageCode

    @Bindable public var settingsStore: AppSettingsStore
    @Bindable public var downloadExecutor: BayaanDownloadExecutor
    @Bindable public var collectionStore: UserCollectionStore
    public let player: BayaanAudioPlayer?
    public let onReplayWhatsNew: (() -> Void)?
    /// Optional override telling `SettingsView` whether an ancestor already supplies a `NavigationStack`.
    /// When `nil`, inferred as `!BayaanTabletSidebarMetrics.isTabletShell(windowSize:)` so `tabletShell`
    /// (including narrow iPad multitasking `< 768pt` where no outer `NavigationStack` exists) always wraps
    /// itself in a `NavigationStack`, while `phoneShell` never double-nests (`M8-R2-B2`).
    public let isEmbeddedInNavigationStack: Bool?
    /// Goes up when Settings is pressed while it is on show, which returns it to its first screen.
    public let popToRootToken: Int
    /// Gives the Mushaf Settings page its rewayah list, preview colours and cache figures.
    public let studyService: (any MushafStudyDataSource)?

    /// The open pages, shared by the split and the stacked layouts.
    @State private var navigation = SettingsNavigationState()

    // Built-in replay controller when caller doesn't inject a root-level replay handler
    @State private var localWhatsNewController: WhatsNewOnboardingController

    public init(
        engine: any BayaanEngineProtocol,
        themeMode: Binding<BayaanThemeMode>,
        script: Binding<MushafScript>,
        rewayah: Binding<RewayahId>,
        language: Binding<LanguageCode>,
        settingsStore: AppSettingsStore,
        downloadExecutor: BayaanDownloadExecutor,
        collectionStore: UserCollectionStore,
        player: BayaanAudioPlayer? = nil,
        onReplayWhatsNew: (() -> Void)? = nil,
        isEmbeddedInNavigationStack: Bool? = nil,
        popToRootToken: Int = 0,
        studyService: (any MushafStudyDataSource)? = nil
    ) {
        self.engine = engine
        self._themeMode = themeMode
        self._script = script
        self._rewayah = rewayah
        self._language = language
        self.settingsStore = settingsStore
        self.downloadExecutor = downloadExecutor
        self.collectionStore = collectionStore
        self.player = player
        self.onReplayWhatsNew = onReplayWhatsNew
        self.isEmbeddedInNavigationStack = isEmbeddedInNavigationStack
        self.popToRootToken = popToRootToken
        self.studyService = studyService
        self._localWhatsNewController = State(initialValue: WhatsNewOnboardingController(engine: engine))
    }

    /// Canonical resolution of whether an ancestor already provides a `NavigationStack` (`M8-R2-B2`).
    /// Aligns the `nil` fallback directly with `BayaanTabletSidebarMetrics.isTabletShell(windowSize:)`
    /// so narrow iPad multitasking (`width < 768pt`) inside `tabletShell` never omits its `NavigationStack`.
    @MainActor
    public static func resolvesEmbeddedNavigationStack(
        override: Bool?,
        windowSize: CGSize
    ) -> Bool {
        if let override {
            return override
        }
        return !BayaanTabletSidebarMetrics.isTabletShell(windowSize: windowSize)
    }

    private var openURL: OpenURLAction { viewActions.openURL }

    public var body: some View {
        viewBody.readsViewActions(into: viewActions)
    }

    @ViewBuilder private var viewBody: some View {
        GeometryReader { proxy in
            let windowSize = resolvedWindowSize(paneSize: proxy.size)
            let windowWidth = windowSize.width
            let isTablet = BayaanScale.isTablet
            let isSplitActive = engine.settingsIsSplitViewActive(
                isTablet: isTablet,
                widthPt: UInt32(max(0, windowWidth.rounded()))
            ) && proxy.size.width >= 600
            let alreadyHasNavStack = Self.resolvesEmbeddedNavigationStack(
                override: isEmbeddedInNavigationStack,
                windowSize: windowSize
            )

            Group {
                if isSplitActive {
                    iPadSplitViewLayout
                } else if isTablet {
                    let narrowTabletRoot = TabletSettingsHomeView(
                        settingsStore: settingsStore,
                        themeMode: $themeMode,
                        onOpenRoute: { route in
                            navigation.pushedRoute = route
                        }
                    )
                    #if os(iOS)
                    .toolbar(.hidden, for: .navigationBar)
                    #endif
                    .navigationDestination(item: $navigation.pushedRoute) { route in
                        stackedTabletPage(for: route)
                    }

                    if alreadyHasNavStack {
                        narrowTabletRoot
                    } else {
                        NavigationStack {
                            narrowTabletRoot
                        }
                    }
                } else {
                    let phoneRoot = phoneSettingsHub
                        #if os(iOS)
                        .toolbar(.hidden, for: .navigationBar)
                        #endif
                        .navigationDestination(item: $navigation.pushedRoute) { route in
                            subpageView(for: route, inSplit: false)
                        }

                    if alreadyHasNavStack {
                        phoneRoot
                    } else {
                        NavigationStack {
                            phoneRoot
                        }
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .overlay {
                if onReplayWhatsNew == nil {
                    WhatsNewOnboardingView(
                        controller: localWhatsNewController,
                        settingsStore: settingsStore
                    )
                }
            }
        }
        .background(theme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_root_view")
        .onChange(of: popToRootToken) { _, _ in
            navigation.popToRoot()
        }
    }

    // MARK: - iPad 2-Column Split-View (`width >= 900pt`, `340pt` rail + `640pt` capped detail)

    private var iPadSplitViewLayout: some View {
        let meta = engine.settingsAboutMetadata()
        let listWidth = CGFloat(meta.listWidth > 0 ? meta.listWidth : 340)
        let selectedRoute = engine.settingsSelectedRoute(current: navigation.currentRouteName)

        return HStack(spacing: 0) {
            TabletSettingsListPaneView(
                settingsStore: settingsStore,
                themeMode: $themeMode,
                selectedRoute: selectedRoute,
                onOpenRoute: { target in
                    applySplitNavigation(to: target)
                }
            )
            .frame(width: listWidth)
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(theme.text.opacity(0.08))
                    .frame(width: 1.0 / max(displayScale, 1.0))
                    .ignoresSafeArea()
            }

            NavigationStack(path: $navigation.splitDetailPath) {
                subpageView(for: navigation.splitRootRoute, inSplit: true)
                    .id(navigation.splitRootRoute)
                    .navigationDestination(for: SettingsRoute.self) { nested in
                        subpageView(for: nested, inSplit: true)
                    }
            }
            .id(navigation.splitStackResetID)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.background.ignoresSafeArea())
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_ipad_split_view")
    }

    /// Executes Rust's canonical `settingsPlanSplitNav(target:current:)` state machine.
    private func applySplitNavigation(to target: SettingsRoute) {
        let action = engine.settingsPlanSplitNav(
            target: target.rawValue,
            current: navigation.currentRouteName
        )
        var noAnim = Transaction()
        noAnim.disablesAnimations = true

        withTransaction(noAnim) {
            navigation.apply(action)
        }
    }

    // MARK: - Phone Settings Hub (`app/(tabs)/(d.settings)/index.tsx` 1:1)

    private var phoneSettingsHub: some View {
        let isArabic = settingsStore.language == .ar
        let meta = engine.settingsAboutMetadata()
        let sections = SettingsHubCatalog.sections(engine: engine)
        let analyticsTitle = settingsStore.translateLocalized(
            "native:analytics.title",
            fallback: isArabic ? "مشاركة بيانات استخدام مجهولة الهوية" : "Share anonymous usage data"
        )
        let analyticsDescription = settingsStore.translateWithLocalized(
            "native:analytics.description",
            params: [TranslationParam(key: "appName", value: meta.appName)],
            fallback: isArabic
                ? "ساعد في تحسين \(meta.appName) بإحصاءات استخدام مجهولة الهوية وغير شخصية. لا تتم مشاركة اسمك أو حسابك مطلقًا."
                : "Help improve \(meta.appName) with anonymous, non-personal analytics. Your name and account are never shared."
        )

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Appearance (`ThemePicker`)
                VStack(alignment: .leading, spacing: 0) {
                    SettingsPhoneSectionHeader(
                        settingsStore.translateLocalized(
                            "settings:index.appearance",
                            fallback: isArabic ? "المظهر" : "Appearance"
                        ),
                        language: settingsStore.language,
                        tracking: settingsStore.latinTracking(1.2)
                    )
                    ThemePickerView(settingsStore: settingsStore, themeMode: $themeMode)
                }
                .padding(.bottom, BayaanScale.ms(14))

                // 5 Settings Sections (`Quran`, `Audio & Playback`, `App & Data`, `Feedback`, `About Bayaan`)
                ForEach(sections) { section in
                    let headerTitle = section.interpolatesAppName
                        ? settingsStore.translateWithLocalized(
                            section.headerI18nKey,
                            params: [TranslationParam(key: "appName", value: meta.appName)],
                            fallback: section.headerFallback
                        )
                        : settingsStore.translateLocalized(section.headerI18nKey, fallback: section.headerFallback)

                    VStack(alignment: .leading, spacing: 0) {
                        SettingsPhoneSectionHeader(
                            headerTitle,
                            language: settingsStore.language,
                            tracking: settingsStore.latinTracking(1.2)
                        )

                        SettingsCardSurface(cornerRadius: BayaanScale.ms(14), useLiquidGlass: true) {
                            ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 {
                                    SettingsCardDivider(horizontalInset: BayaanScale.ms(16), useLiquidGlass: true)
                                }
                                phoneItemRow(item, appName: meta.appName)
                            }
                        }
                    }
                    .padding(.bottom, BayaanScale.ms(14))
                }

                // Privacy Section (`index.tsx:190-220`)
                VStack(alignment: .leading, spacing: 0) {
                    SettingsPhoneSectionHeader(
                        settingsStore.translateLocalized(
                            "settings:index.analytics.section",
                            fallback: isArabic ? "الخصوصية" : "PRIVACY"
                        ),
                        language: settingsStore.language,
                        tracking: settingsStore.latinTracking(1.2)
                    )

                    SettingsCardSurface(cornerRadius: BayaanScale.ms(14), useLiquidGlass: true) {
                        HStack(spacing: 0) {
                            SettingsVectorIconView(
                                .featherBarChart2,
                                size: BayaanScale.ms(20),
                                color: theme.text
                            )
                            .frame(width: BayaanScale.ms(24))
                            .padding(.trailing, BayaanScale.ms(12))

                            VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                                Text(analyticsTitle)
                                    .font(BayaanFont.ui(
                                        size: BayaanScale.ms(13.5),
                                        weight: .medium,
                                        language: settingsStore.language
                                    ))
                                    .foregroundStyle(theme.text)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text(analyticsDescription)
                                    .font(BayaanFont.ui(
                                        size: BayaanScale.ms(11),
                                        weight: .regular,
                                        language: settingsStore.language
                                    ))
                                    .foregroundStyle(theme.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.trailing, BayaanScale.ms(10))

                            Toggle("", isOn: $settingsStore.analyticsConsent)
                                .labelsHidden()
                                .tint(theme.text.opacity(0.65))
                                .scaleEffect(0.80, anchor: .center)
                                .accessibilityLabel(analyticsTitle)
                                .accessibilityIdentifier("settings_analytics_toggle")
                        }
                        .padding(.vertical, BayaanScale.ms(12))
                        .padding(.horizontal, BayaanScale.ms(14))
                    }
                }
                .padding(.bottom, BayaanScale.ms(14))

                #if DEBUG
                // Developer Section — strictly `__DEV__` / `DEBUG` only (`index.tsx:223-251`)
                VStack(alignment: .leading, spacing: 0) {
                    SettingsPhoneSectionHeader(
                        "DEVELOPER",
                        language: .en,
                        tracking: 1.2
                    )

                    SettingsCardSurface(cornerRadius: BayaanScale.ms(14), useLiquidGlass: true) {
                        HStack(spacing: 0) {
                            SettingsVectorIconView(
                                .featherTool,
                                size: BayaanScale.ms(20),
                                color: theme.text
                            )
                            .frame(width: BayaanScale.ms(24))
                            .padding(.trailing, BayaanScale.ms(12))

                            VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                                Text("Floating Dev Menu")
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13.5), weight: .medium, language: .en))
                                    .foregroundStyle(theme.text)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text("Show the floating developer tools button")
                                    .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: .en))
                                    .foregroundStyle(theme.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.trailing, BayaanScale.ms(10))

                            Toggle("", isOn: $settingsStore.showFloatingDevMenu)
                                .labelsHidden()
                                .tint(theme.text.opacity(0.65))
                                .scaleEffect(0.80, anchor: .center)
                                .accessibilityLabel("Floating Dev Menu")
                                .accessibilityIdentifier("settings_dev_menu_toggle")
                        }
                        .padding(.vertical, BayaanScale.ms(12))
                        .padding(.horizontal, BayaanScale.ms(14))
                    }
                }
                .padding(.bottom, BayaanScale.ms(14))
                #endif
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.top, phoneHubTopPadding)
            .padding(.bottom, BayaanScale.ms(110))
        }
        .background(theme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings_phone_scroll")
    }

    /// Exact `index.tsx:111-120` top inset parity: `0` when iOS 26 Liquid Glass is active
    /// (preventing +10.7pt double top padding below the navigation bar; `M8-01`).
    private var phoneHubTopPadding: CGFloat {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return 0
        }
        #endif
        return BayaanScale.ms(10)
    }

    private func phoneItemRow(_ item: SettingsHubItemSpec, appName: String) -> some View {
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

        return Button {
            if let route = item.route {
                navigation.pushedRoute = route
            } else if let extKind = item.externalKind {
                SettingsExternalLinkOpener.open(
                    kind: extKind,
                    settingsStore: settingsStore,
                    openURL: openURL
                )
            }
        } label: {
            HStack(spacing: 0) {
                SettingsVectorIconView(
                    item.icon,
                    size: item.isFeatherIcon ? BayaanScale.ms(20) : BayaanScale.ms(22),
                    color: theme.text
                )
                .frame(width: BayaanScale.ms(24))
                .padding(.trailing, BayaanScale.ms(12))

                VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                    Text(title)
                        .font(BayaanFont.ui(
                            size: BayaanScale.ms(13.5),
                            weight: .medium,
                            language: settingsStore.language
                        ))
                        .foregroundStyle(theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text(description)
                        .font(BayaanFont.ui(
                            size: BayaanScale.ms(11),
                            weight: .regular,
                            language: settingsStore.language
                        ))
                        .foregroundStyle(theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.trailing, BayaanScale.ms(10))

                SettingsVectorIconView(
                    item.isExternal ? .featherExternalLink : .featherChevronRight,
                    size: BayaanScale.ms(16),
                    color: theme.textSecondary,
                    flipInRTL: !item.isExternal
                )
            }
            .padding(.vertical, BayaanScale.ms(12))
            .padding(.horizontal, BayaanScale.ms(14))
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowPressStyle(pressedColor: theme.text.opacity(0.06)))
        .accessibilityLabel(title)
        .accessibilityHint(description)
        .accessibilityAddTraits(item.isExternal ? [.isLink] : [])
        .accessibilityIdentifier("settings_row_\(item.id)")
    }

    // MARK: - All 11 Subpage Destinations

    private var replayWhatsNewHandler: () -> Void {
        if let external = onReplayWhatsNew {
            return external
        }
        return {
            localWhatsNewController.showAllPages()
        }
    }

    /// Auto shows the theme saved for the device's mode, so `ReadingThemeContentView` finds nothing
    /// to pair; an explicit Light/Dark leaves the positional pairing to it (`ReadingThemeContent.tsx`).
    private var readingThemeAppearanceBinding: Binding<BayaanAppearanceSegment> {
        Binding(
            get: { settingsStore.appearanceMode },
            set: { next in
                guard next == .system else {
                    settingsStore.appearanceMode = next
                    return
                }
                let resolved = settingsStore.setAppearanceMode(
                    .system,
                    systemIsDark: BayaanAppearanceController.shared.currentSystemIsDark()
                )
                themeMode = resolved.themeMode
            }
        )
    }

    /// Reading Theme opens over Mushaf Settings through `navigation`, so it too stays when the split appears.
    private func stackedTabletPage(for route: SettingsRoute) -> some View {
        subpageView(for: route, inSplit: false)
            .navigationDestination(item: $navigation.nestedRoute) { nested in
                subpageView(for: nested, inSplit: false)
            }
    }

    @ViewBuilder
    private func subpageView(for route: SettingsRoute, inSplit: Bool) -> some View {
        let hideBack = inSplit && !route.isNestedRoute
        switch route {
        case .mushafSettings:
            MushafSettingsSubpageView(
                engine: engine,
                settingsStore: settingsStore,
                downloadExecutor: downloadExecutor,
                themeMode: $themeMode,
                script: $script,
                rewayah: $rewayah,
                studyService: studyService,
                hideBackButtonInSplit: hideBack,
                onOpenReadingTheme: inSplit || BayaanScale.isTablet ? {
                    if navigation.splitDetailPath.last != .readingTheme {
                        navigation.splitDetailPath.append(.readingTheme)
                    }
                } : nil,
                onOpenRecitationModels: IosRecitationController.activeShared != nil ? {
                    guard let controller = IosRecitationController.activeShared else { return }
                    sheetCoordinator?.present(
                        .recitationIntro(
                            controller: controller,
                            onConfirmDownloadAndStart: {
                                controller.startModelDownload(includeJudge: true, autoStartAfter: false) {
                                    // Another sheet may be open by the time the download ends.
                                    if sheetCoordinator?.activeSheetId == .recitationIntro {
                                        sheetCoordinator?.dismissActive()
                                    }
                                }
                            },
                            onNotNow: {
                                sheetCoordinator?.dismissActive()
                            }
                        )
                    )
                } : nil
            )

        case .readingTheme:
            ReadingThemeContentView(
                selectedTheme: Binding(
                    get: { BayaanReadingThemeID(rawValue: settingsStore.readingTheme.rawValue) ?? .default },
                    set: { next in
                        if let mapped = BayaanReadingTheme(rawValue: next.rawValue),
                           settingsStore.readingTheme != mapped
                        {
                            settingsStore.readingTheme = mapped
                            themeMode = mapped.themeMode
                        }
                    }
                ),
                appearanceMode: readingThemeAppearanceBinding,
                renderer: MushafRenderer.from(script: settingsStore.mushafScript),
                rewayah: settingsStore.rewayah,
                engine: engine,
                language: settingsStore.language
            )
            .settingsSubpageChrome(
                title: settingsStore.translateLocalized(
                    "settings:layout.readingTheme",
                    fallback: settingsStore.language == .ar ? "سمة القراءة" : "Reading Theme"
                ),
                language: settingsStore.language,
                hideBackButton: false // Always keeps back button even in iPad Split-View
            )

        case .translations:
            TranslationsSettingsView(
                settingsStore: settingsStore,
                downloadExecutor: downloadExecutor,
                hideBackButtonInSplit: hideBack
            )

        case .reminders:
            RemindersSettingsView(
                settingsStore: settingsStore,
                hideBackButtonInSplit: hideBack
            )

        case .defaultReciter:
            DefaultReciterSettingsView(
                settingsStore: settingsStore,
                hideBackButtonInSplit: hideBack
            )

        case .reciterChoice:
            ReciterChoiceSettingsView(
                settingsStore: settingsStore,
                hideBackButtonInSplit: hideBack
            )

        case .language:
            LanguageSettingsView(
                settingsStore: settingsStore,
                language: $language,
                hideBackButtonInSplit: hideBack
            )

        case .storage:
            StorageSettingsView(
                settingsStore: settingsStore,
                downloadExecutor: downloadExecutor,
                collectionStore: collectionStore,
                player: player,
                hideBackButtonInSplit: hideBack
            )

        case .whatsNew:
            WhatsNewSubpageView(
                settingsStore: settingsStore,
                hideBackButtonInSplit: hideBack,
                onReplayWhatsNew: replayWhatsNewHandler
            )

        case .about:
            AboutSettingsView(
                settingsStore: settingsStore,
                hideBackButtonInSplit: hideBack
            )

        case .credits:
            CreditsSettingsView(
                settingsStore: settingsStore,
                hideBackButtonInSplit: hideBack
            )

        case .dataMigration:
            DataMigrationSettingsView(
                settingsStore: settingsStore,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                hideBackButtonInSplit: hideBack
            )
        }
    }

    // MARK: - Responsive Window Size Helper (`useWindowDimensions()`)

    private func resolvedWindowSize(paneSize: CGSize) -> CGSize {
        #if os(iOS)
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        {
            let size = scene.coordinateSpace.bounds.size
            if size.width > 0 && size.height > 0 { return size }
        }
        #endif
        return paneSize
    }
}

/// Public alias exported for Wave 4A `BayaanRootView` integration.
public typealias SettingsTabRootView = SettingsView
