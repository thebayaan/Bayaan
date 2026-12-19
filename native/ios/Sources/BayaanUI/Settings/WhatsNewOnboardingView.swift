import BayaanCoreModels
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - WhatsNewOnboarding Controller (`components/modals/WhatsNewOnboarding/index.tsx`)

/// Observable coordinator for the 21-page `WhatsNewOnboarding` modal (14 first-launch pages +
/// 7 update-only pages) backed 100% by Rust `settingsEvaluateWhatsNewForCurrentUser`,
/// `settingsWhatsNewAllPages`, and `whatsNewMarkSeen`.
@MainActor
@Observable
public final class WhatsNewOnboardingController {
    public let engine: any BayaanEngineProtocol
    public var isPresented: Bool = false
    public var pages: [WhatsNewPageSpecModel] = []
    public var currentPageIndex: Int = 0

    private var launchCheckTask: Task<Void, Never>?

    public init(engine: any BayaanEngineProtocol) {
        self.engine = engine
    }

    /// Evaluates semver gating in Rust after the canonical `800ms` post-launch delay
    /// (`components/modals/WhatsNewOnboarding/index.tsx:101-122`).
    public func evaluateOnLaunch(
        currentVersion: String = SettingsAppVersion.semanticVersion,
        delayNanoseconds: UInt64 = 800_000_000
    ) {
        launchCheckTask?.cancel()
        launchCheckTask = Task { [weak self] in
            guard let self else { return }
            let decision = (try? self.engine.settingsEvaluateWhatsNewForCurrentUser(
                currentVersion: currentVersion
            )) ?? .doNotShow

            switch decision {
            case let .showModal(filteredPages):
                guard !filteredPages.isEmpty else { return }
                if delayNanoseconds > 0 {
                    try? await Task.sleep(nanoseconds: delayNanoseconds)
                }
                guard !Task.isCancelled else { return }
                self.pages = filteredPages
                self.currentPageIndex = 0
                self.isPresented = true

            case .silentMarkSeen:
                try? self.engine.whatsNewMarkSeen(version: currentVersion)

            case .doNotShow:
                break
            }
        }
    }

    /// Opens the modal immediately with all 21 pages from Rust (replay / manual trigger).
    public func showAllPages() {
        launchCheckTask?.cancel()
        let all = engine.settingsWhatsNewAllPages()
        guard !all.isEmpty else { return }
        pages = all
        currentPageIndex = 0
        isPresented = true
    }

    /// Opens the modal with a specific set of Rust pages.
    public func show(pages customPages: [WhatsNewPageSpecModel]) {
        launchCheckTask?.cancel()
        guard !customPages.isEmpty else { return }
        pages = customPages
        currentPageIndex = 0
        isPresented = true
    }

    /// Dismisses the modal and persists `currentVersion` in Rust `UserDb`.
    public func dismiss(currentVersion: String = SettingsAppVersion.semanticVersion) {
        isPresented = false
        try? engine.whatsNewMarkSeen(version: currentVersion)
    }
}

// MARK: - Active 21-Page WhatsNewOnboarding Modal (`WhatsNewOnboarding/index.tsx` 1:1)

/// Exact 1:1 SwiftUI port of `origin/develop/components/modals/WhatsNewOnboarding/`:
/// - Backdrop `rgba(0,0,0,0.6)` + centered spring-zoom card (`width = min(windowW - ms(48), ms(420))`,
///   `maxHeight = windowH * 0.72`, `borderRadius: ms(24)`, `bg: theme.backgroundSecondary`)
/// - Top-trailing absolute `Skip` button (`top: ms(16)`, `trailing: ms(20)`)
/// - Horizontally paged cards (`pagesMinHeight: ms(280)`) with RTL-aware page progression,
///   intro page (`80x80@ms` app icon + subtitle) & 20 feature pages (`100x100@ms` gradient circles
///   with exact custom SVG icons `ms(52)..ms(64)` or Ionicons symbols `ms(44)`)
/// - Animated shrink-to-fit `WhatsNewDotIndicatorView` (`inactive: ms(8)`, `active: ms(20)`, `gap: ms(6)`)
/// - Bottom CTA (`Next` -> `Get Started` on last page).
public struct WhatsNewOnboardingView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable public var controller: WhatsNewOnboardingController
    @Bindable public var settingsStore: AppSettingsStore
    public let currentVersion: String

    @State private var appeared: Bool = false
    @State private var isClosing: Bool = false
    @State private var dismissTask: Task<Void, Never>?
    @State private var measuredMaxPageHeight: CGFloat = 0

    public init(
        controller: WhatsNewOnboardingController,
        settingsStore: AppSettingsStore,
        currentVersion: String = SettingsAppVersion.semanticVersion
    ) {
        self.controller = controller
        self.settingsStore = settingsStore
        self.currentVersion = currentVersion
    }

    public var body: some View {
        if controller.isPresented, !controller.pages.isEmpty {
            GeometryReader { proxy in
                let windowW = proxy.size.width
                let windowH = proxy.size.height
                let modalWidth = min(max(240, windowW - BayaanScale.ms(48)), BayaanScale.ms(420))
                let pageWidth = max(180, modalWidth - BayaanScale.ms(64))
                let modalMaxHeight = windowH * 0.72
                // Match `WhatsNewOnboarding/index.tsx:82-85,320-340`:
                // Pager is as tall as the tallest page (floor `ms(280)`), shrinking only if the
                // card hits `modalMaxHeight` (`72%` of full window height).
                let chromeReserve = BayaanScale.ms(150)
                let maxAllowedPagesHeight = max(BayaanScale.ms(120), modalMaxHeight - chromeReserve)
                let pagesHeight = min(
                    max(BayaanScale.ms(280), measuredMaxPageHeight),
                    maxAllowedPagesHeight
                )
                let isLastPage = controller.currentPageIndex >= controller.pages.count - 1
                let meta = settingsStore.engine.settingsAboutMetadata()

                ZStack {
                    Color.black.opacity(appeared ? 0.6 : 0.0)
                        .ignoresSafeArea()
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: appeared)

                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: 0) {
                            // Pages pager
                            TabView(selection: $controller.currentPageIndex) {
                                ForEach(Array(controller.pages.enumerated()), id: \.element.id) { index, page in
                                    WhatsNewPageCardView(
                                        page: page,
                                        pageWidth: pageWidth,
                                        appName: meta.appName,
                                        settingsStore: settingsStore
                                    )
                                    .tag(index)
                                }
                            }
                            #if os(iOS)
                            .tabViewStyle(.page(indexDisplayMode: .never))
                            #endif
                            .frame(width: pageWidth, height: pagesHeight)
                            .padding(.top, BayaanScale.ms(24))

                            // Animated shrink-to-fit DotIndicator
                            WhatsNewDotIndicatorView(
                                totalPages: controller.pages.count,
                                currentIndex: controller.currentPageIndex,
                                pageWidth: pageWidth,
                                dotColor: theme.text
                            )

                            // Next / Get Started CTA
                            Button {
                                SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
                                if isLastPage {
                                    closeModal()
                                } else {
                                    let nextIndex = min(controller.pages.count - 1, controller.currentPageIndex + 1)
                                    if reduceMotion {
                                        controller.currentPageIndex = nextIndex
                                    } else {
                                        withAnimation(.easeInOut(duration: 0.25)) {
                                            controller.currentPageIndex = nextIndex
                                        }
                                    }
                                }
                            } label: {
                                let isArabic = settingsStore.language == .ar
                                Text(isLastPage
                                    ? settingsStore.translateLocalized(
                                        "settings:onboarding.getStarted",
                                        fallback: isArabic ? "لنبدأ" : "Get Started"
                                    )
                                    : settingsStore.translateLocalized(
                                        "common:actions.next",
                                        fallback: isArabic ? "التالي" : "Next"
                                    ))
                                    .font(BayaanFont.ui(
                                        size: BayaanScale.ms(16),
                                        weight: .semibold,
                                        language: settingsStore.language
                                    ))
                                    .foregroundStyle(theme.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, BayaanScale.ms(10))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("whats_new_onboarding_cta")
                        }
                        .padding(.top, BayaanScale.ms(20))
                        .padding(.bottom, BayaanScale.ms(24))
                        .padding(.horizontal, BayaanScale.ms(32))

                        // Top-trailing absolute Skip button (`top: ms(16)`, `right: ms(20)`)
                        Button {
                            SettingsHaptics.light(enabled: settingsStore.hapticsEnabled)
                            closeModal()
                        } label: {
                            Text(settingsStore.translateLocalized(
                                "settings:onboarding.skip",
                                fallback: settingsStore.language == .ar ? "تخطٍّ" : "Skip"
                            ))
                                .font(BayaanFont.ui(
                                    size: BayaanScale.ms(14),
                                    weight: .semibold,
                                    language: settingsStore.language
                                ))
                                .foregroundStyle(theme.textSecondary)
                                .padding(BayaanScale.ms(4))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, BayaanScale.ms(16))
                        .padding(.trailing, BayaanScale.ms(20))
                        .accessibilityIdentifier("whats_new_onboarding_skip")
                    }
                    .frame(width: modalWidth)
                    // Hug intrinsic content height (never force expansion to `modalMaxHeight`, since
                    // `pagesHeight` already caps at `maxAllowedPagesHeight`; `M8-R2-01`).
                    // Shadow strictly on the card's background RoundedRectangle so interior icon,
                    // title, body, Skip, and Next cast zero shadows (`M8-06`).
                    .background(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(24), style: .continuous)
                            .fill(theme.backgroundSecondary)
                            .shadow(color: Color.black.opacity(0.30), radius: 16, x: 0, y: 8)
                    )
                    // Offscreen natural-height measurement across all pages matching RN FlatList's
                    // `initialNumToRender={pages.length}` (`index.tsx:82-85, 252`).
                    .background {
                        ZStack {
                            ForEach(controller.pages) { page in
                                WhatsNewPageContentView(
                                    page: page,
                                    pageWidth: pageWidth,
                                    appName: meta.appName,
                                    settingsStore: settingsStore
                                )
                                .frame(width: pageWidth)
                                .fixedSize(horizontal: false, vertical: true)
                                .background(
                                    GeometryReader { pageGeo in
                                        Color.clear.preference(
                                            key: WhatsNewMaxPageHeightPreferenceKey.self,
                                            value: pageGeo.size.height
                                        )
                                    }
                                )
                            }
                        }
                        .hidden()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                    .onPreferenceChange(WhatsNewMaxPageHeightPreferenceKey.self) { nextMax in
                        if nextMax > 0, abs(nextMax - measuredMaxPageHeight) > 0.5 {
                            measuredMaxPageHeight = nextMax
                        }
                    }
                    .scaleEffect(appeared ? 1.0 : 0.90)
                    .opacity(appeared ? 1.0 : 0.0)
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80),
                        value: appeared
                    )
                    .allowsHitTesting(!isClosing)
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityIdentifier("whats_new_onboarding_modal")
                }
                .frame(width: windowW, height: windowH)
            }
            .ignoresSafeArea()
            .onAppear {
                dismissTask?.cancel()
                dismissTask = nil
                isClosing = false
                if reduceMotion {
                    appeared = true
                } else {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                        appeared = true
                    }
                }
            }
            .onDisappear {
                dismissTask?.cancel()
                dismissTask = nil
                if isClosing && controller.isPresented {
                    controller.dismiss(currentVersion: currentVersion)
                }
                isClosing = false
                appeared = false
                measuredMaxPageHeight = 0
            }
        }
    }

    private func closeModal() {
        guard !isClosing else { return }
        isClosing = true
        if reduceMotion {
            appeared = false
            controller.dismiss(currentVersion: currentVersion)
            isClosing = false
            return
        }
        withAnimation(.easeOut(duration: 0.20)) {
            appeared = false
        }
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(210))
            guard !Task.isCancelled else { return }
            controller.dismiss(currentVersion: currentVersion)
            isClosing = false
        }
    }
}

/// Public alias matching Wave 4A integration guide (`WhatsNewOnboarding`).
public typealias WhatsNewOnboarding = WhatsNewOnboardingView

private struct WhatsNewMaxPageHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - Single Onboarding Page Card (`OnboardingPage.tsx` 1:1)

private struct WhatsNewPageCardView: View {
    let page: WhatsNewPageSpecModel
    let pageWidth: CGFloat
    let appName: String
    let settingsStore: AppSettingsStore

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            WhatsNewPageContentView(
                page: page,
                pageWidth: pageWidth,
                appName: appName,
                settingsStore: settingsStore
            )
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("whats_new_page_\(page.id)")
    }
}

private struct WhatsNewPageContentView: View {
    @Environment(\.bayaanTheme) private var theme

    let page: WhatsNewPageSpecModel
    let pageWidth: CGFloat
    let appName: String
    let settingsStore: AppSettingsStore

    private var isIntroPage: Bool {
        page.id == "welcome"
    }

    var body: some View {
        let titleText = page.interpolatesAppName
            ? settingsStore.translateWithLocalized(
                page.titleI18nKey,
                params: [TranslationParam(key: "appName", value: appName)],
                fallback: page.id.capitalized
            )
            : settingsStore.translateLocalized(page.titleI18nKey, fallback: page.id.capitalized)

        let subtitleText: String? = page.subtitleI18nKey.map {
            settingsStore.translateLocalized($0, fallback: "")
        }

        let descriptionText = page.interpolatesAppName
            ? settingsStore.translateWithLocalized(
                page.descriptionI18nKey,
                params: [TranslationParam(key: "appName", value: appName)],
                fallback: ""
            )
            : settingsStore.translateLocalized(page.descriptionI18nKey, fallback: "")

        let horizontalPad = BayaanScale.ms(24)
        let innerWidth = max(120, pageWidth - horizontalPad * 2)
        let descriptionMaxWidth = innerWidth * 0.85

        VStack(spacing: 0) {
            // Header: App icon (intro) or 100x100 gradient icon circle
            if isIntroPage {
                SettingsAppIconView(
                    size: BayaanScale.ms(80),
                    cornerRadius: BayaanScale.ms(20)
                )
                .padding(.bottom, BayaanScale.ms(20))
            } else {
                let startColor = Color(bayaanHex: page.gradientStartHex ?? "#6366F1")
                let endColor = Color(bayaanHex: page.gradientEndHex ?? "#4F46E5")
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [startColor, endColor],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: BayaanScale.ms(100), height: BayaanScale.ms(100))

                    pageIconView
                }
                .padding(.bottom, BayaanScale.ms(20))
            }

            greedyTitleView(titleText, maxWidth: innerWidth)
                .padding(.bottom, BayaanScale.ms(8))

            if isIntroPage, let subtitle = subtitleText, !subtitle.isEmpty {
                Text(subtitle)
                    .font(BayaanFont.ui(
                        size: BayaanScale.ms(15),
                        weight: .semibold,
                        language: settingsStore.language
                    ))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, BayaanScale.ms(8))
            }

            Text(descriptionText)
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(15),
                    weight: .regular,
                    language: settingsStore.language
                ))
                .lineSpacing(BayaanLineHeight.spacing(
                    targetLineHeight: BayaanScale.ms(22),
                    fontSize: BayaanScale.ms(15),
                    weight: .regular,
                    language: settingsStore.language
                ))
                .padding(.vertical, BayaanLineHeight.verticalPad(
                    targetLineHeight: BayaanScale.ms(22),
                    fontSize: BayaanScale.ms(15),
                    weight: .regular,
                    language: settingsStore.language
                ))
                .foregroundStyle(theme.textSecondary.opacity(0.80))
                .multilineTextAlignment(.center)
                .frame(maxWidth: descriptionMaxWidth)
        }
        .padding(.horizontal, horizontalPad)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func greedyTitleView(_ text: String, maxWidth: CGFloat) -> some View {
        #if os(iOS)
        WhatsNewGreedyTitleLabel(
            text: text,
            fontSize: BayaanScale.ms(24),
            language: settingsStore.language,
            textColor: theme.text,
            maxWidth: maxWidth
        )
        #else
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(24), weight: .bold, language: settingsStore.language))
            .foregroundStyle(theme.text)
            .multilineTextAlignment(.center)
        #endif
    }

    @ViewBuilder
    private var pageIconView: some View {
        if page.isCustomIcon, let spec = customIconSpec(for: page.id) {
            SettingsVectorIconView(spec.kind, size: BayaanScale.ms(spec.size), color: .white)
        } else {
            SettingsIoniconView(name: page.icon, size: BayaanScale.ms(44), color: .white)
        }
    }

    /// Exact custom SVG icon sizes from `OnboardingPage.tsx:22-37`.
    private func customIconSpec(for pageId: String) -> (kind: SettingsVectorIconKind, size: CGFloat)? {
        switch pageId {
        case "mushaf": return (.quran, 64)
        case "memorize": return (.repeat, 64)
        case "downloads": return (.download, 56)
        case "playlists": return (.playlist, 56)
        case "wbw": return (.breakdown, 56)
        case "ambient": return (.ambient, 56)
        case "adhkar": return (.tasbih, 56)
        case "translations": return (.stackedVolumes, 56)
        case "themes": return (.groupedLines, 56)
        case "mushaf-1440": return (.mushafi, 52)
        case "ipad": return (.dualPages, 56)
        default: return nil
        }
    }
}

#if os(iOS)
/// UIKit `UILabel` wrapper enforcing strict greedy word wrapping (`lineBreakStrategy = []`)
/// so `"Welcome to\nBayaan"` wraps identically to React Native `RCTText` instead of iOS 26
/// SwiftUI `Text`'s balanced line-breaking (`M8-R2-01`).
private struct WhatsNewGreedyTitleLabel: UIViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let language: LanguageCode
    let textColor: Color
    let maxWidth: CGFloat

    func makeUIView(context _: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.lineBreakStrategy = []
        label.textAlignment = .center
        label.backgroundColor = .clear
        label.isOpaque = false
        label.setContentHuggingPriority(.required, for: .vertical)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        configure(label)
        return label
    }

    func updateUIView(_ label: UILabel, context _: Context) {
        configure(label)
    }

    private func configure(_ label: UILabel) {
        let uiFont: UIFont
        if let name = BayaanFont.fontName(for: language, weight: .bold),
           let font = UIFont(name: name, size: fontSize)
        {
            uiFont = font
        } else {
            uiFont = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        }

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.baseWritingDirection = language.isRTL ? .rightToLeft : .leftToRight
        style.lineBreakMode = .byWordWrapping
        style.lineBreakStrategy = []

        label.semanticContentAttribute = language.isRTL ? .forceRightToLeft : .forceLeftToRight
        label.preferredMaxLayoutWidth = maxWidth
        label.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: uiFont,
                .foregroundColor: UIColor(textColor),
                .paragraphStyle: style,
            ]
        )
        label.accessibilityLabel = text
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: UILabel,
        context _: Context
    ) -> CGSize? {
        let targetWidth: CGFloat
        if let proposed = proposal.width, proposed.isFinite, proposed > 0 {
            targetWidth = min(proposed, maxWidth)
        } else {
            targetWidth = maxWidth
        }
        uiView.preferredMaxLayoutWidth = targetWidth
        let fitted = uiView.sizeThatFits(CGSize(width: targetWidth, height: .greatestFiniteMagnitude))
        let scale = max(uiView.window?.screen.scale ?? UIScreen.main.scale, 1.0)
        let pixelSnappedHeight = ceil(fitted.height * scale) / scale
        return CGSize(width: targetWidth, height: pixelSnappedHeight)
    }
}
#endif

// MARK: - Animated Dynamic-Fit Dot Indicator (`DotIndicator.tsx` 1:1)

private struct WhatsNewDotIndicatorView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let totalPages: Int
    let currentIndex: Int
    let pageWidth: CGFloat
    let dotColor: Color

    var body: some View {
        let inactive = BayaanScale.ms(8)
        let active = BayaanScale.ms(20)
        let gap = BayaanScale.ms(6)
        let naturalWidth = CGFloat(max(0, totalPages - 1)) * (inactive + gap) + active
        let fit = naturalWidth > pageWidth ? (pageWidth / naturalWidth) : 1.0
        let scaledInactive = inactive * fit
        let scaledActive = active * fit
        let scaledGap = gap * fit

        HStack(spacing: scaledGap) {
            ForEach(0 ..< totalPages, id: \.self) { index in
                let isActive = index == currentIndex
                Capsule(style: .continuous)
                    .fill(dotColor.opacity(isActive ? 1.0 : 0.30))
                    .frame(width: isActive ? scaledActive : scaledInactive, height: scaledInactive)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: currentIndex)
            }
        }
        .padding(.vertical, BayaanScale.ms(16))
        .accessibilityHidden(true)
    }
}

// MARK: - Legacy WhatsNewModal (`components/modals/WhatsNewModal.tsx` 1:1)

/// Legacy multi-release changelog modal hydrated from Rust `settingsMissedChangelogReleases` /
/// `settingsLatestChangelogRelease` (`#8dc9d6` brand accent, full-width inverted Continue CTA).
public struct LegacyWhatsNewModalView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding public var isPresented: Bool
    @Bindable public var settingsStore: AppSettingsStore
    public let releases: [ChangelogReleaseModel]
    public let onDismiss: () -> Void

    public init(
        isPresented: Binding<Bool>,
        settingsStore: AppSettingsStore,
        releases: [ChangelogReleaseModel],
        onDismiss: @escaping () -> Void
    ) {
        self._isPresented = isPresented
        self.settingsStore = settingsStore
        self.releases = releases
        self.onDismiss = onDismiss
    }

    public var body: some View {
        if isPresented, !releases.isEmpty {
            let meta = settingsStore.engine.settingsAboutMetadata()
            let latestVersion = releases.first?.version ?? ""
            let hasMultiple = releases.count > 1

            GeometryReader { proxy in
                let modalWidth = min(max(240, proxy.size.width - BayaanScale.ms(48)), BayaanScale.ms(400))

                ZStack {
                    Color.black.opacity(0.60)
                        .ignoresSafeArea()
                        .onTapGesture { dismissModal() }

                    VStack(spacing: 0) {
                        SettingsAppIconView(
                            size: BayaanScale.ms(64),
                            cornerRadius: BayaanScale.ms(16)
                        )
                        .padding(.bottom, BayaanScale.ms(16))

                        legacyWhatsNewTitleView(appName: meta.appName)
                            .multilineTextAlignment(.center)
                            .padding(.bottom, BayaanScale.ms(8))

                        Text(hasMultiple
                            ? settingsStore.translateWithLocalized(
                                "settings:whatsNew.versionRange",
                                params: [
                                    TranslationParam(key: "from", value: releases.last?.version ?? ""),
                                    TranslationParam(key: "to", value: latestVersion),
                                ],
                                fallback: settingsStore.language == .ar
                                    ? settingsStore.localizeDigits("الإصدارات \(releases.last?.version ?? "") - \(latestVersion)")
                                    : "Versions \(releases.last?.version ?? "") - \(latestVersion)"
                            )
                            : settingsStore.translateWithLocalized(
                                "settings:whatsNew.version",
                                params: [TranslationParam(key: "version", value: latestVersion)],
                                fallback: settingsStore.language == .ar
                                    ? settingsStore.localizeDigits("الإصدار \(latestVersion)")
                                    : "Version \(latestVersion)"
                            ))
                            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .regular, language: settingsStore.language))
                            .foregroundStyle(theme.textSecondary)
                            .padding(.bottom, BayaanScale.ms(16))

                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: BayaanScale.ms(16)) {
                                ForEach(releases) { release in
                                    VStack(alignment: .leading, spacing: BayaanScale.ms(12)) {
                                        if hasMultiple {
                                            HStack(spacing: BayaanScale.ms(12)) {
                                                Rectangle().fill(theme.textSecondary.opacity(0.20)).frame(height: 1)
                                                Text(settingsStore.translateWithLocalized(
                                                    "settings:whatsNew.versionShort",
                                                    params: [TranslationParam(key: "version", value: release.version)],
                                                    fallback: settingsStore.language == .ar
                                                        ? settingsStore.localizeDigits("الإصدار \(release.version)")
                                                        : "v\(release.version)"
                                                ))
                                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: settingsStore.language))
                                                .foregroundStyle(theme.textSecondary.opacity(0.60))
                                                Rectangle().fill(theme.textSecondary.opacity(0.20)).frame(height: 1)
                                            }
                                        }

                                        ForEach(release.highlights) { highlight in
                                            HStack(alignment: .top, spacing: BayaanScale.ms(14)) {
                                                SettingsIoniconView(
                                                    name: highlight.icon,
                                                    size: BayaanScale.ms(26),
                                                    color: theme.text
                                                )

                                                VStack(alignment: .leading, spacing: BayaanScale.ms(4)) {
                                                    Text(highlight.title)
                                                        .font(BayaanFont.ui(size: BayaanScale.ms(17), weight: .bold, language: settingsStore.language))
                                                        .foregroundStyle(theme.text)
                                                        .frame(maxWidth: .infinity, alignment: .leading)
                                                    Text(highlight.description)
                                                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: settingsStore.language))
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
                                            .padding(.vertical, BayaanScale.ms(6))
                                        }
                                    }
                                }
                            }
                            .padding(.bottom, BayaanScale.ms(8))
                        }
                        .frame(maxHeight: BayaanScale.ms(380))

                        Button {
                            dismissModal()
                        } label: {
                            Text(settingsStore.translateLocalized(
                                "common:actions.continue",
                                fallback: settingsStore.language == .ar ? "متابعة" : "Continue"
                            ))
                                .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: settingsStore.language))
                                .foregroundStyle(theme.background)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, BayaanScale.ms(14))
                                .padding(.horizontal, BayaanScale.ms(32))
                                .background(
                                    theme.text,
                                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .padding(.top, BayaanScale.ms(16))
                        .accessibilityIdentifier("legacy_whats_new_continue")
                    }
                    .padding(BayaanScale.ms(32))
                    .frame(width: modalWidth)
                    .background(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(24), style: .continuous)
                            .fill(theme.backgroundSecondary)
                            .shadow(color: .black.opacity(0.30), radius: 16, x: 0, y: 8)
                    )
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .ignoresSafeArea()
            .transition(reduceMotion ? .identity : .opacity)
        }
    }

    private func legacyWhatsNewTitleView(appName: String) -> Text {
        let lang = settingsStore.language
        let raw = settingsStore.translateWithLocalized(
            "settings:whatsNew.title",
            params: [TranslationParam(key: "appName", value: appName)],
            fallback: lang == .ar
                ? "ما الجديد في <brand>\(appName)</brand>"
                : "What's new in <brand>\(appName)</brand>"
        )
        let baseFont = BayaanFont.ui(size: BayaanScale.ms(24), weight: .bold, language: lang)
        let brandFont = BayaanFont.ui(size: BayaanScale.ms(26), weight: .heavy, language: lang)
        let brandColor = Color(bayaanHex: "#8dc9d6")

        if let openRange = raw.range(of: "<brand>"),
           let closeRange = raw.range(of: "</brand>", range: openRange.upperBound ..< raw.endIndex)
        {
            let prefix = String(raw[..<openRange.lowerBound])
            let brand = String(raw[openRange.upperBound ..< closeRange.lowerBound])
            let suffix = String(raw[closeRange.upperBound...])
            return Text(prefix).font(baseFont).foregroundColor(theme.text)
                + Text(brand).font(brandFont).foregroundColor(brandColor)
                + Text(suffix).font(baseFont).foregroundColor(theme.text)
        }
        return Text(raw).font(baseFont).foregroundColor(theme.text)
    }

    private func dismissModal() {
        isPresented = false
        onDismiss()
    }
}
