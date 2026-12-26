import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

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

#if os(iOS)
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
            .legacyNavigationBar(back: .chevron)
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
