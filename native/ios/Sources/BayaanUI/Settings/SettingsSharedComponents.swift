import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Canonical 10 Settings Subpage Routes (`app/(tabs)/(d.settings)/`)

public enum SettingsRoute: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case mushafSettings = "mushaf-settings"
    case readingTheme = "reading-theme"
    case translations = "translations"
    case defaultReciter = "default-reciter"
    case reciterChoice = "reciter-choice"
    case language = "language"
    case storage = "storage"
    case whatsNew = "whats-new"
    case about = "about"
    case credits = "credits"

    public var id: String { rawValue }

    /// Nested subpages keep their back button even in iPad Split-View (`_layout.tsx:122-126`).
    public var isNestedRoute: Bool {
        self == .readingTheme
    }
}

// MARK: - Settings Hub Catalog Model (1:1 `components/settings/settingsItems.ts`)

public struct SettingsHubItemSpec: Identifiable, Hashable, Sendable {
    public let id: String
    public let route: SettingsRoute?
    public let externalKind: ExternalLinkKindModel?
    public let icon: SettingsVectorIconKind
    public let isFeatherIcon: Bool
    public let titleI18nKey: String
    public let titleFallback: String
    public let descriptionI18nKey: String
    public let descriptionFallback: String
    public let interpolatesAppNameInTitle: Bool
    public let interpolatesAppNameInDescription: Bool

    public var isExternal: Bool { externalKind != nil }
}

public struct SettingsHubSectionSpec: Identifiable, Hashable, Sendable {
    public let id: String
    public let headerI18nKey: String
    public let headerFallback: String
    public let interpolatesAppName: Bool
    public let items: [SettingsHubItemSpec]
}

public enum SettingsHubCatalog {
    /// Builds the exact 5 grouped Settings sections (`Quran`, `Audio & Playback`, `App & Data`,
    /// `Feedback`, `About Bayaan`) honoring Rust branding gates for `rateApp` and `github`.
    public static func sections(engine: any BayaanEngineProtocol) -> [SettingsHubSectionSpec] {
        let meta = engine.settingsAboutMetadata()
        let canReview = engine.settingsCanOpenAppStoreForReview(
            platform: .ios,
            appStoreId: meta.appStoreId.isEmpty ? nil : meta.appStoreId
        )
        let hasGithub = !meta.githubUrl.isEmpty

        var feedbackItems: [SettingsHubItemSpec] = []
        if canReview {
            feedbackItems.append(
                SettingsHubItemSpec(
                    id: "rateApp",
                    route: nil,
                    externalKind: .rateApp,
                    icon: .threeStarsReview,
                    isFeatherIcon: false,
                    titleI18nKey: "settings:index.items.rateApp.title",
                    titleFallback: "Write a Review",
                    descriptionI18nKey: "settings:index.items.rateApp.description",
                    descriptionFallback: "Share your experience with others",
                    interpolatesAppNameInTitle: false,
                    interpolatesAppNameInDescription: false
                )
            )
        }
        feedbackItems.append(contentsOf: [
            SettingsHubItemSpec(
                id: "featureRequest",
                route: nil,
                externalKind: .featureRequest,
                icon: .lightbulb,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.featureRequest.title",
                titleFallback: "Feature Requests",
                descriptionI18nKey: "settings:index.items.featureRequest.description",
                descriptionFallback: "Suggest improvements and new features",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
            SettingsHubItemSpec(
                id: "support",
                route: nil,
                externalKind: .support,
                icon: .chatBubble,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.support.title",
                titleFallback: "Help & Support",
                descriptionI18nKey: "settings:index.items.support.description",
                descriptionFallback: "Get assistance with using \(meta.appName)",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: true
            ),
        ])

        var aboutItems: [SettingsHubItemSpec] = [
            SettingsHubItemSpec(
                id: "whatsNew",
                route: .whatsNew,
                externalKind: nil,
                icon: .giftBox,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.whatsNew.title",
                titleFallback: "What's New",
                descriptionI18nKey: "settings:index.items.whatsNew.description",
                descriptionFallback: "See what's new in this version",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
            SettingsHubItemSpec(
                id: "about",
                route: .about,
                externalKind: nil,
                icon: .infoRounded,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.about.title",
                titleFallback: "About \(meta.appName)",
                descriptionI18nKey: "settings:index.items.about.description",
                descriptionFallback: "Learn more about our mission",
                interpolatesAppNameInTitle: true,
                interpolatesAppNameInDescription: false
            ),
            SettingsHubItemSpec(
                id: "credits",
                route: .credits,
                externalKind: nil,
                icon: .medal,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.credits.title",
                titleFallback: "Credits",
                descriptionI18nKey: "settings:index.items.credits.description",
                descriptionFallback: "View contributors and acknowledgments",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
        ]
        if hasGithub {
            aboutItems.append(
                SettingsHubItemSpec(
                    id: "github",
                    route: nil,
                    externalKind: .github,
                    icon: .featherGithub,
                    isFeatherIcon: true,
                    titleI18nKey: "settings:index.items.github.title",
                    titleFallback: "Contribute on GitHub",
                    descriptionI18nKey: "settings:index.items.github.description",
                    descriptionFallback: "\(meta.appName) is now open source. Star, report issues, or submit a PR",
                    interpolatesAppNameInTitle: false,
                    interpolatesAppNameInDescription: true
                )
            )
        }
        aboutItems.append(contentsOf: [
            SettingsHubItemSpec(
                id: "terms",
                route: nil,
                externalKind: .terms,
                icon: .docCheck,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.terms.title",
                titleFallback: "Terms of Service",
                descriptionI18nKey: "settings:index.items.terms.description",
                descriptionFallback: "Read our terms of service",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
            SettingsHubItemSpec(
                id: "privacy",
                route: nil,
                externalKind: .privacy,
                icon: .shieldLock,
                isFeatherIcon: false,
                titleI18nKey: "settings:index.items.privacy.title",
                titleFallback: "Privacy Policy",
                descriptionI18nKey: "settings:index.items.privacy.description",
                descriptionFallback: "View our privacy policy",
                interpolatesAppNameInTitle: false,
                interpolatesAppNameInDescription: false
            ),
        ])

        return [
            SettingsHubSectionSpec(
                id: "quran",
                headerI18nKey: "settings:index.sections.quran",
                headerFallback: "Quran",
                interpolatesAppName: false,
                items: [
                    SettingsHubItemSpec(
                        id: "mushafSettings",
                        route: .mushafSettings,
                        externalKind: nil,
                        icon: .quran,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.mushafSettings.title",
                        titleFallback: "Mushaf Settings",
                        descriptionI18nKey: "settings:index.items.mushafSettings.description",
                        descriptionFallback: "Customize Quran display options",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                    SettingsHubItemSpec(
                        id: "translations",
                        route: .translations,
                        externalKind: nil,
                        icon: .dualPages,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.translations.title",
                        titleFallback: "Translations & Tafaseer",
                        descriptionI18nKey: "settings:index.items.translations.description",
                        descriptionFallback: "Manage Quran translations and commentary",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                ]
            ),
            SettingsHubSectionSpec(
                id: "audio",
                headerI18nKey: "settings:index.sections.audio",
                headerFallback: "Audio & Playback",
                interpolatesAppName: false,
                items: [
                    SettingsHubItemSpec(
                        id: "defaultReciter",
                        route: .defaultReciter,
                        externalKind: nil,
                        icon: .personAudio,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.defaultReciter.title",
                        titleFallback: "Default Reciter",
                        descriptionI18nKey: "settings:index.items.defaultReciter.description",
                        descriptionFallback: "Choose your preferred reciter",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                    SettingsHubItemSpec(
                        id: "reciterChoice",
                        route: .reciterChoice,
                        externalKind: nil,
                        icon: .selectionList,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.reciterChoice.title",
                        titleFallback: "Reciter Choice",
                        descriptionI18nKey: "settings:index.items.reciterChoice.description",
                        descriptionFallback: "Customize reciter selection",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                ]
            ),
            SettingsHubSectionSpec(
                id: "appData",
                headerI18nKey: "settings:index.sections.appData",
                headerFallback: "App & Data",
                interpolatesAppName: false,
                items: [
                    SettingsHubItemSpec(
                        id: "language",
                        route: .language,
                        externalKind: nil,
                        icon: .featherGlobe,
                        isFeatherIcon: true,
                        titleI18nKey: "common:language.title",
                        titleFallback: "Language",
                        descriptionI18nKey: "common:language.description",
                        descriptionFallback: "Choose the app language",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                    SettingsHubItemSpec(
                        id: "storage",
                        route: .storage,
                        externalKind: nil,
                        icon: .database,
                        isFeatherIcon: false,
                        titleI18nKey: "settings:index.items.storage.title",
                        titleFallback: "Storage",
                        descriptionI18nKey: "settings:index.items.storage.description",
                        descriptionFallback: "View and manage storage usage",
                        interpolatesAppNameInTitle: false,
                        interpolatesAppNameInDescription: false
                    ),
                ]
            ),
            SettingsHubSectionSpec(
                id: "feedback",
                headerI18nKey: "settings:index.sections.feedback",
                headerFallback: "Feedback",
                interpolatesAppName: false,
                items: feedbackItems
            ),
            SettingsHubSectionSpec(
                id: "about",
                headerI18nKey: "settings:index.sections.about",
                headerFallback: "About \(meta.appName)",
                interpolatesAppName: true,
                items: aboutItems
            ),
        ]
    }
}

// MARK: - Haptics & External Link Helpers

@MainActor
public enum SettingsHaptics {
    public static func light(enabled: Bool = true) {
        guard enabled else { return }
        #if os(iOS)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }
}

@MainActor
public enum SettingsExternalLinkOpener {
    /// Opens one of the 6 external Settings links resolved via Rust `settingsResolveExternalLinkUrls`.
    /// Persists `@Bayaan:hasRated = "true"` BEFORE opening when `marksAsRatedBeforeOpen` is true.
    public static func open(
        kind: ExternalLinkKindModel,
        settingsStore: AppSettingsStore,
        openURL: OpenURLAction
    ) {
        let resolved = settingsStore.engine.settingsResolveExternalLinkUrls(
            kind: kind,
            platform: .ios
        )
        if resolved.marksAsRatedBeforeOpen {
            settingsStore.markAsRated()
        }
        openRawURL(resolved.primaryUrl, fallback: resolved.fallbackUrl, openURL: openURL)
    }

    public static func openRawURL(
        _ primary: String,
        fallback: String? = nil,
        openURL: OpenURLAction
    ) {
        #if os(iOS)
        if let url = URL(string: primary), UIApplication.shared.canOpenURL(url) {
            openURL(url)
            return
        }
        if let fallback, let fallbackURL = URL(string: fallback) {
            openURL(fallbackURL)
            return
        }
        #endif
        if let url = URL(string: primary) {
            openURL(url)
        }
    }

    public static func openSystemAppSettings(openURL: OpenURLAction) {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
        #endif
    }
}

// MARK: - App Icon & Version Helpers

public enum SettingsAppVersion {
    public static var semanticVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty ?? "2.3.0"
    }

    public static var buildNumber: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty ?? "1"
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

/// Renders the bundled Bayaan app icon (`bayaan-icon` asset) with fallback to Bayaan's starburst mark.
public struct SettingsAppIconView: View {
    public let size: CGFloat
    public let cornerRadius: CGFloat

    public init(size: CGFloat, cornerRadius: CGFloat) {
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        Group {
            #if os(iOS)
            if let image = UIImage(named: "bayaan-icon") {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                fallbackMark
            }
            #else
            fallbackMark
            #endif
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    private var fallbackMark: some View {
        ZStack {
            Color(bayaanHex: "#06151C")
            BayaanStarburstLogoShape()
                .fill(Color(bayaanHex: "#8dc9d6"))
                .frame(width: size * 0.56, height: size * 0.48)
        }
    }
}

// MARK: - Shared Settings Chrome & Cards (`app/(tabs)/(d.settings)/index.tsx`)

/// Phone-style uppercase section header (`Manrope-SemiBold @ms(10.5)`, `latinLetterSpacing(1.2)`).
public struct SettingsPhoneSectionHeader: View {
    @Environment(\.bayaanTheme) private var theme

    public let title: String
    public let language: LanguageCode
    public let tracking: CGFloat
    public let useTertiaryColor: Bool
    public let bottomPadding: CGFloat

    public init(
        _ title: String,
        language: LanguageCode,
        tracking: CGFloat,
        useTertiaryColor: Bool = false,
        bottomPadding: CGFloat? = nil
    ) {
        self.title = title
        self.language = language
        self.tracking = tracking
        self.useTertiaryColor = useTertiaryColor
        self.bottomPadding = bottomPadding ?? BayaanScale.ms(6)
    }

    public var body: some View {
        Text(language.isRTL ? title : title.uppercased())
            .font(BayaanFont.ui(size: BayaanScale.ms(10.5), weight: .semibold, language: language))
            .tracking(tracking)
            .foregroundStyle(useTertiaryColor ? theme.textTertiary : theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, BayaanScale.ms(2))
            .padding(.bottom, bottomPadding)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Settings grouped card matching `index.tsx:121-131` (iOS 26 Liquid Glass when `useGlass` is enabled,
/// otherwise exact `text@4%` fill + `1pt` `text@6%` border + `padding(1)` outer expansion parity).
public struct SettingsCardSurface<Content: View>: View {
    @Environment(\.bayaanTheme) private var theme

    public let cornerRadius: CGFloat
    public let useLiquidGlass: Bool
    public let content: Content

    public init(
        cornerRadius: CGFloat? = nil,
        useLiquidGlass: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius ?? BayaanScale.ms(14)
        self.useLiquidGlass = useLiquidGlass
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if os(iOS) && compiler(>=6.2)
        if useLiquidGlass, #available(iOS 26.0, *) {
            VStack(spacing: 0) {
                content
            }
            .glassEffect(.regular, in: shape)
            .clipShape(shape)
        } else {
            borderedCard(shape: shape)
        }
        #else
        borderedCard(shape: shape)
        #endif
    }

    private func borderedCard(shape: RoundedRectangle) -> some View {
        VStack(spacing: 0) {
            content
        }
        .padding(1)
        .background(theme.text.opacity(0.04), in: shape)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
        )
    }
}

/// Exact `1pt` divider inside Settings cards (`text@10%` on Liquid Glass, `text@6%` otherwise).
public struct SettingsCardDivider: View {
    @Environment(\.bayaanTheme) private var theme

    public let horizontalInset: CGFloat
    public let useLiquidGlass: Bool

    public init(horizontalInset: CGFloat? = nil, useLiquidGlass: Bool = false) {
        self.horizontalInset = horizontalInset ?? BayaanScale.ms(16)
        self.useLiquidGlass = useLiquidGlass
    }

    public var body: some View {
        let alpha: Double = {
            #if os(iOS) && compiler(>=6.2)
            if useLiquidGlass, #available(iOS 26.0, *) { return 0.10 }
            #endif
            return 0.06
        }()
        Rectangle()
            .fill(theme.text.opacity(alpha))
            .frame(height: 1)
            .padding(.horizontal, horizontalInset)
    }
}

/// Pressable row highlight button style (`text@6%` pressed bg matching `Pressable` `styles.pressed`).
public struct SettingsRowPressStyle: ButtonStyle {
    public let pressedColor: Color

    public init(pressedColor: Color) {
        self.pressedColor = pressedColor
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? pressedColor : Color.clear)
    }
}

/// Caps any Settings subpage to `640pt` centered column on iPad (`capScreensExcept([], 640)`).
public struct SettingsPageColumnCapModifier: ViewModifier {
    public let maxWidth: CGFloat

    public init(maxWidth: CGFloat = 640) {
        self.maxWidth = maxWidth
    }

    public func body(content: Content) -> some View {
        if BayaanScale.isTablet {
            content
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}

public extension View {
    func settingsPageColumnCap(maxWidth: CGFloat = 640) -> some View {
        modifier(SettingsPageColumnCapModifier(maxWidth: maxWidth))
    }

    /// Presents an anchored confirmationDialog on iPad and an alert on phone (`utils/confirmDestructive.ts`).
    @ViewBuilder
    func settingsConfirmDestructive(
        isPresented: Binding<Bool>,
        title: String,
        message: String,
        confirmLabel: String,
        cancelLabel: String,
        onConfirm: @escaping () -> Void
    ) -> some View {
        if BayaanScale.isTablet {
            confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
                Button(confirmLabel, role: .destructive, action: onConfirm)
                Button(cancelLabel, role: .cancel) {}
            } message: {
                Text(message)
            }
        } else {
            alert(title, isPresented: isPresented) {
                Button(cancelLabel, role: .cancel) {}
                Button(confirmLabel, role: .destructive, action: onConfirm)
            } message: {
                Text(message)
            }
        }
    }
}

// MARK: - Exact RN `lineHeight` -> SwiftUI `.lineSpacing(...)` Helper (`M8-10`, `M8-06`)

public enum BayaanLineHeight {
    /// Computes the exact extra `.lineSpacing(...)` required so SwiftUI renders the same
    /// baseline-to-baseline pitch as React Native's `lineHeight: targetLineHeight`, without
    /// double-counting `Manrope` / `IBMPlexSansArabic`'s natural line height (`~1.366x`).
    public static func spacing(
        targetLineHeight: CGFloat,
        fontSize: CGFloat,
        weight: Font.Weight = .regular,
        language: LanguageCode = .en
    ) -> CGFloat {
        #if os(iOS)
        let naturalHeight: CGFloat
        if let fontName = BayaanFont.fontName(for: language, weight: weight),
           let uiFont = UIFont(name: fontName, size: fontSize)
        {
            naturalHeight = uiFont.lineHeight
        } else {
            naturalHeight = UIFont.systemFont(ofSize: fontSize).lineHeight
        }
        return max(0, targetLineHeight - naturalHeight)
        #else
        let approxNatural = fontSize * (language == .ar ? 1.50 : 1.366)
        return max(0, targetLineHeight - approxNatural)
        #endif
    }

    /// Exact RN `RCTText` half-leading vertical padding above line 1 and below the final line.
    public static func verticalPad(
        targetLineHeight: CGFloat,
        fontSize: CGFloat,
        weight: Font.Weight = .regular,
        language: LanguageCode = .en
    ) -> CGFloat {
        spacing(
            targetLineHeight: targetLineHeight,
            fontSize: fontSize,
            weight: weight,
            language: language
        ) * 0.5
    }
}

// MARK: - Native UIKit `UISegmentedControl` Bridge (`M8-04`, `M8-07`)

/// Native iOS `UISegmentedControl` wrapper matching `origin/develop/components/native/NativeSegmentedControl.tsx`:
/// - Automatically renders iOS 26 Liquid Glass capsule inside `ToolbarItem(placement: .principal)` (`M8-04`)
/// - Renders exact `32pt` native `UISegmentedControl` with SF Pro labels inside body scroll views (`M8-07`)
/// - Follows explicit app light/dark mode (`overrideUserInterfaceStyle`) & RTL `semanticContentAttribute`
/// - Preserves container & per-segment XCTest `accessibilityIdentifier`s.
public struct BayaanNativeSegmentedControl: View {
    public let titles: [String]
    public let segmentIdentifiers: [String]
    public let containerIdentifier: String
    @Binding public var selectedIndex: Int
    public let isDarkMode: Bool
    public let isRTL: Bool
    public let preferredWidth: CGFloat?
    public let preferredHeight: CGFloat?
    public let onSelectIndex: ((Int) -> Void)?

    public init(
        titles: [String],
        segmentIdentifiers: [String] = [],
        containerIdentifier: String,
        selectedIndex: Binding<Int>,
        isDarkMode: Bool,
        isRTL: Bool,
        preferredWidth: CGFloat? = nil,
        preferredHeight: CGFloat? = nil,
        onSelectIndex: ((Int) -> Void)? = nil
    ) {
        self.titles = titles
        self.segmentIdentifiers = segmentIdentifiers
        self.containerIdentifier = containerIdentifier
        self._selectedIndex = selectedIndex
        self.isDarkMode = isDarkMode
        self.isRTL = isRTL
        self.preferredWidth = preferredWidth
        self.preferredHeight = preferredHeight
        self.onSelectIndex = onSelectIndex
    }

    public var body: some View {
        #if os(iOS)
        NativeSegmentedControlRepresentable(
            titles: titles,
            segmentIdentifiers: segmentIdentifiers,
            containerIdentifier: containerIdentifier,
            selectedIndex: $selectedIndex,
            isDarkMode: isDarkMode,
            isRTL: isRTL,
            preferredWidth: preferredWidth,
            preferredHeight: preferredHeight,
            onSelectIndex: onSelectIndex
        )
        .frame(width: preferredWidth, height: preferredHeight)
        #else
        Picker("", selection: Binding(
            get: { selectedIndex },
            set: { next in
                selectedIndex = next
                onSelectIndex?(next)
            }
        )) {
            ForEach(Array(titles.enumerated()), id: \.offset) { idx, title in
                Text(title).tag(idx)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: preferredWidth, height: preferredHeight)
        .accessibilityIdentifier(containerIdentifier)
        #endif
    }
}

#if os(iOS)
private final class IdentifiableSegmentedControl: UISegmentedControl, UIGestureRecognizerDelegate {
    var preferredWidth: CGFloat?
    var preferredHeight: CGFloat?
    var segmentTitles: [String] = []
    var segmentIdentifiers: [String] = []
    private var touchDownPoint: CGPoint?
    private var tapFallbackInstalled = false

    override var intrinsicContentSize: CGSize {
        let base = super.intrinsicContentSize
        return CGSize(
            width: preferredWidth ?? base.width,
            height: preferredHeight ?? base.height
        )
    }

    func installTapFallbackIfNeeded() {
        guard !tapFallbackInstalled else { return }
        tapFallbackInstalled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTapFallback(_:)))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    private func segmentIndex(at point: CGPoint) -> Int? {
        guard numberOfSegments > 0, bounds.width > 0, bounds.contains(point) else { return nil }
        let raw = Int(floor((point.x / bounds.width) * CGFloat(numberOfSegments)))
        let clamped = max(0, min(numberOfSegments - 1, raw))
        return effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? (numberOfSegments - 1 - clamped)
            : clamped
    }

    private func commitSegmentIfNeeded(_ targetIndex: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  targetIndex >= 0,
                  targetIndex < self.numberOfSegments,
                  self.selectedSegmentIndex != targetIndex
            else {
                return
            }
            self.selectedSegmentIndex = targetIndex
            self.sendActions(for: .valueChanged)
        }
    }

    @objc private func handleTapFallback(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let point = recognizer.location(in: self)
        guard let targetIndex = segmentIndex(at: point) else { return }
        commitSegmentIfNeeded(targetIndex)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchDownPoint = touches.first?.location(in: self)
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let endPoint = touches.first?.location(in: self)
        let startPoint = touchDownPoint
        touchDownPoint = nil
        super.touchesEnded(touches, with: event)
        guard let endPoint,
              let targetIndex = segmentIndex(at: endPoint)
        else {
            return
        }
        if let startPoint {
            let dx = abs(endPoint.x - startPoint.x)
            let dy = abs(endPoint.y - startPoint.y)
            guard dx < 18, dy < 18 else { return }
        }
        commitSegmentIfNeeded(targetIndex)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchDownPoint = nil
        super.touchesCancelled(touches, with: event)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applySegmentAccessibilityIdentifiers()
    }

    func applySegmentAccessibilityIdentifiers() {
        guard !segmentIdentifiers.isEmpty else { return }

        // 1. Recursively locate iOS 17..26 segment subviews (iOS 26 Liquid Glass nests UISegment views
        //    inside an internal content container rather than direct `self.subviews`).
        var matchedByIndex: [Int: UIView] = [:]
        var segmentCandidates: [UIView] = []
        collectSegmentViews(in: self, matchedByIndex: &matchedByIndex, candidates: &segmentCandidates)

        if matchedByIndex.count == segmentTitles.count {
            for (idx, view) in matchedByIndex where idx < segmentIdentifiers.count {
                view.accessibilityIdentifier = segmentIdentifiers[idx]
            }
        } else {
            let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
            let ordered = segmentCandidates.sorted { lhs, rhs in
                let lf = lhs.convert(lhs.bounds, to: self)
                let rf = rhs.convert(rhs.bounds, to: self)
                return isRTL ? lf.minX > rf.minX : lf.minX < rf.minX
            }
            for (idx, view) in ordered.prefix(segmentIdentifiers.count).enumerated() {
                view.accessibilityIdentifier = segmentIdentifiers[idx]
            }
        }

        // 2. Also patch any accessibilityElements directly exposed by UIKit on iOS 26.
        if let elements = super.accessibilityElements as? [NSObject], !elements.isEmpty {
            let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
            var matchedElements: [Int: NSObject] = [:]
            for element in elements {
                if let label = element.accessibilityLabel,
                   let idx = segmentTitles.firstIndex(of: label),
                   matchedElements[idx] == nil
                {
                    matchedElements[idx] = element
                }
            }
            if matchedElements.count == segmentTitles.count {
                for (idx, el) in matchedElements where idx < segmentIdentifiers.count {
                    (el as? UIAccessibilityIdentification)?.accessibilityIdentifier = segmentIdentifiers[idx]
                }
            } else {
                let ordered = elements.sorted { lhs, rhs in
                    isRTL
                        ? lhs.accessibilityFrame.minX > rhs.accessibilityFrame.minX
                        : lhs.accessibilityFrame.minX < rhs.accessibilityFrame.minX
                }
                for (idx, el) in ordered.prefix(segmentIdentifiers.count).enumerated() {
                    (el as? UIAccessibilityIdentification)?.accessibilityIdentifier = segmentIdentifiers[idx]
                }
            }
        }
    }

    private func collectSegmentViews(
        in container: UIView,
        matchedByIndex: inout [Int: UIView],
        candidates: inout [UIView]
    ) {
        for subview in container.subviews {
            let typeName = String(describing: type(of: subview))
            let isSegmentView = typeName.contains("UISegment")
            if isSegmentView {
                if let labelText = findFirstLabelText(in: subview),
                   let idx = segmentTitles.firstIndex(of: labelText),
                   matchedByIndex[idx] == nil
                {
                    matchedByIndex[idx] = subview
                } else {
                    candidates.append(subview)
                }
            } else {
                collectSegmentViews(in: subview, matchedByIndex: &matchedByIndex, candidates: &candidates)
            }
        }
    }

    private func findFirstLabelText(in view: UIView) -> String? {
        if let label = view as? UILabel, let text = label.text, !text.isEmpty {
            return text
        }
        for child in view.subviews {
            if let found = findFirstLabelText(in: child) {
                return found
            }
        }
        return nil
    }
}

private struct NativeSegmentedControlRepresentable: UIViewRepresentable {
    let titles: [String]
    let segmentIdentifiers: [String]
    let containerIdentifier: String
    @Binding var selectedIndex: Int
    let isDarkMode: Bool
    let isRTL: Bool
    let preferredWidth: CGFloat?
    let preferredHeight: CGFloat?
    let onSelectIndex: ((Int) -> Void)?

    @MainActor
    final class Coordinator: NSObject {
        var parent: NativeSegmentedControlRepresentable
        var isUpdating = false

        init(_ parent: NativeSegmentedControlRepresentable) {
            self.parent = parent
        }

        @objc func valueChanged(_ sender: UISegmentedControl) {
            guard !isUpdating else { return }
            let idx = sender.selectedSegmentIndex
            guard idx >= 0, idx < parent.titles.count else { return }
            parent.selectedIndex = idx
            parent.onSelectIndex?(idx)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> IdentifiableSegmentedControl {
        let control = IdentifiableSegmentedControl(items: titles)
        control.preferredWidth = preferredWidth
        control.preferredHeight = preferredHeight
        control.segmentTitles = titles
        control.segmentIdentifiers = segmentIdentifiers
        control.accessibilityIdentifier = containerIdentifier
        control.overrideUserInterfaceStyle = isDarkMode ? .dark : .light
        control.semanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
        control.selectedSegmentIndex = max(0, min(max(0, titles.count - 1), selectedIndex))
        control.addTarget(context.coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        control.installTapFallbackIfNeeded()
        return control
    }

    func updateUIView(_ uiView: IdentifiableSegmentedControl, context: Context) {
        context.coordinator.parent = self
        context.coordinator.isUpdating = true
        defer { context.coordinator.isUpdating = false }

        uiView.installTapFallbackIfNeeded()

        if uiView.preferredWidth != preferredWidth || uiView.preferredHeight != preferredHeight {
            uiView.preferredWidth = preferredWidth
            uiView.preferredHeight = preferredHeight
            uiView.invalidateIntrinsicContentSize()
        }

        let targetStyle: UIUserInterfaceStyle = isDarkMode ? .dark : .light
        if uiView.overrideUserInterfaceStyle != targetStyle {
            uiView.overrideUserInterfaceStyle = targetStyle
        }
        let targetSemantics: UISemanticContentAttribute = isRTL ? .forceRightToLeft : .forceLeftToRight
        if uiView.semanticContentAttribute != targetSemantics {
            uiView.semanticContentAttribute = targetSemantics
        }
        uiView.accessibilityIdentifier = containerIdentifier
        uiView.segmentTitles = titles
        uiView.segmentIdentifiers = segmentIdentifiers

        if uiView.numberOfSegments != titles.count {
            uiView.removeAllSegments()
            for (idx, title) in titles.enumerated() {
                uiView.insertSegment(withTitle: title, at: idx, animated: false)
            }
        } else {
            for (idx, title) in titles.enumerated() where uiView.titleForSegment(at: idx) != title {
                uiView.setTitle(title, forSegmentAt: idx)
            }
        }

        let clamped = max(0, min(max(0, titles.count - 1), selectedIndex))
        if !uiView.isTracking, uiView.selectedSegmentIndex != clamped {
            uiView.selectedSegmentIndex = clamped
        }
        uiView.applySegmentAccessibilityIdentifiers()
    }
}

/// Ensures pushing a Settings subpage at scroll offset `y = 0` cleanly re-expands an iOS 26
/// scroll-minimized bottom tab bar back to its full 4+1 Liquid Glass state (`M8-09`).
private struct SettingsTabBarExpanderView: UIViewControllerRepresentable {
    final class ExpanderController: UIViewController {
        private var didExpandForCurrentAppearance = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            expandTabBarIfMinimized()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            didExpandForCurrentAppearance = false
        }

        private func expandTabBarIfMinimized() {
            guard !didExpandForCurrentAppearance else { return }
            didExpandForCurrentAppearance = true
            #if compiler(>=6.2)
            if #available(iOS 26.0, *), let tbc = resolvedTabBarController() {
                let previousBehavior = tbc.tabBarMinimizeBehavior
                if previousBehavior != .never {
                    tbc.tabBarMinimizeBehavior = .never
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak tbc] in
                        tbc?.tabBarMinimizeBehavior = previousBehavior
                    }
                }
            }
            #endif
        }

        private func resolvedTabBarController() -> UITabBarController? {
            if let direct = tabBarController { return direct }
            var cursor: UIViewController? = parent
            while let current = cursor {
                if let tbc = current as? UITabBarController { return tbc }
                if let tbc = current.tabBarController { return tbc }
                cursor = current.parent
            }
            return nil
        }
    }

    func makeUIViewController(context: Context) -> ExpanderController {
        let vc = ExpanderController()
        vc.view.backgroundColor = .clear
        vc.view.isUserInteractionEnabled = false
        return vc
    }

    func updateUIViewController(_ uiViewController: ExpanderController, context: Context) {}
}
#endif

/// Shared inline title toolbar for Settings subpages matching `_layout.tsx:84-90`.
public struct SettingsSubpageNavigationChrome: ViewModifier {
    @Environment(\.bayaanTheme) private var theme

    public let title: String
    public let language: LanguageCode
    public let hideBackButton: Bool

    public init(title: String, language: LanguageCode, hideBackButton: Bool = false) {
        self.title = title
        self.language = language
        self.hideBackButton = hideBackButton
    }

    public func body(content: Content) -> some View {
        content
            .settingsExpandTabBarOnAppear()
            .navigationTitle(title)
            .navigationBarBackButtonHidden(hideBackButton)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(BayaanFont.ui(size: 17, weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)
                }
            }
            #endif
    }
}

public extension View {
    @ViewBuilder
    func settingsExpandTabBarOnAppear(enabled: Bool = true) -> some View {
        #if os(iOS)
        if enabled {
            background(
                SettingsTabBarExpanderView()
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            )
        } else {
            self
        }
        #else
        self
        #endif
    }

    func settingsSubpageChrome(
        title: String,
        language: LanguageCode,
        hideBackButton: Bool = false
    ) -> some View {
        modifier(SettingsSubpageNavigationChrome(title: title, language: language, hideBackButton: hideBackButton))
    }
}
