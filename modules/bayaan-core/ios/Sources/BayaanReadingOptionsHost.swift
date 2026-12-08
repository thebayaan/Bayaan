import Foundation
import SwiftUI
import UIKit

// MARK: - Reading Theme Definitions (1:1 Match to constants/readingThemes.ts)

struct BayaanReadingThemeOption: Identifiable, Equatable {
    let id: String
    let name: String
    let isDark: Bool
    let backgroundHex: String
    let backgroundSecondaryHex: String
    let textHex: String
    let textSecondaryHex: String
    let cardHex: String

    var backgroundColor: Color { Color(BayaanColorParser.parse(backgroundHex) ?? .systemBackground) }
    var textColor: Color { Color(BayaanColorParser.parse(textHex) ?? .label) }
    var textSecondaryColor: Color { Color(BayaanColorParser.parse(textSecondaryHex) ?? .secondaryLabel) }
    var cardColor: Color { Color(BayaanColorParser.parse(cardHex) ?? .secondarySystemBackground) }

    static let lightThemes: [BayaanReadingThemeOption] = [
        .init(id: "default", name: "Cream", isDark: false, backgroundHex: "#f4f3ec", backgroundSecondaryHex: "#edebe3", textHex: "#06151C", textSecondaryHex: "#052c39", cardHex: "#dcdeda"),
        .init(id: "parchment", name: "Parchment", isDark: false, backgroundHex: "#f5e6c8", backgroundSecondaryHex: "#eddcba", textHex: "#2c1810", textSecondaryHex: "#5a3a28", cardHex: "#e5d4b2"),
        .init(id: "white", name: "White", isDark: false, backgroundHex: "#ffffff", backgroundSecondaryHex: "#f5f5f5", textHex: "#1a1a1a", textSecondaryHex: "#666666", cardHex: "#eeeeee"),
        .init(id: "sage", name: "Sage", isDark: false, backgroundHex: "#e8ebe4", backgroundSecondaryHex: "#dfe3db", textHex: "#1c2b1e", textSecondaryHex: "#4a5c4e", cardHex: "#d5d9d0"),
        .init(id: "rose", name: "Rose", isDark: false, backgroundHex: "#f5ece8", backgroundSecondaryHex: "#ede2dd", textHex: "#241a18", textSecondaryHex: "#6b4f47", cardHex: "#e3d8d3"),
        .init(id: "cool", name: "Cool Gray", isDark: false, backgroundHex: "#eef0f2", backgroundSecondaryHex: "#e4e7ea", textHex: "#1a1d21", textSecondaryHex: "#5a5f66", cardHex: "#d9dce0"),
        .init(id: "sand", name: "Sand", isDark: false, backgroundHex: "#f0d59a", backgroundSecondaryHex: "#e8c888", textHex: "#1a0800", textSecondaryHex: "#5c3418", cardHex: "#e0c07a"),
    ]

    static let darkThemes: [BayaanReadingThemeOption] = [
        .init(id: "dark-default", name: "Dark Navy", isDark: true, backgroundHex: "#050b10", backgroundSecondaryHex: "#06151C", textHex: "#ffffff", textSecondaryHex: "#B0B0B0", cardHex: "#050b10"),
        .init(id: "dark-sepia", name: "Dark Sepia", isDark: true, backgroundHex: "#140f0a", backgroundSecondaryHex: "#1c1610", textHex: "#d4c4a8", textSecondaryHex: "#8a7a60", cardHex: "#140f0a"),
        .init(id: "oled", name: "True Black", isDark: true, backgroundHex: "#000000", backgroundSecondaryHex: "#0a0a0a", textHex: "#e8e8e8", textSecondaryHex: "#808080", cardHex: "#000000"),
        .init(id: "dark-sage", name: "Dark Sage", isDark: true, backgroundHex: "#141a16", backgroundSecondaryHex: "#1a221c", textHex: "#c0ccc2", textSecondaryHex: "#6e7e70", cardHex: "#141a16"),
        .init(id: "charcoal", name: "Charcoal", isDark: true, backgroundHex: "#1a1a1a", backgroundSecondaryHex: "#222222", textHex: "#e0e0e0", textSecondaryHex: "#888888", cardHex: "#1a1a1a"),
        .init(id: "indigo", name: "Indigo", isDark: true, backgroundHex: "#0e0c18", backgroundSecondaryHex: "#141120", textHex: "#d8d4e8", textSecondaryHex: "#7a74a0", cardHex: "#0e0c18"),
        .init(id: "dark-amber", name: "Dark Amber", isDark: true, backgroundHex: "#150e04", backgroundSecondaryHex: "#1e1508", textHex: "#e8d4a8", textSecondaryHex: "#8a6e48", cardHex: "#150e04"),
    ]

    static func theme(forId id: String, isDark: Bool) -> BayaanReadingThemeOption {
        let list = isDark ? darkThemes : lightThemes
        return list.first(where: { $0.id == id }) ?? list[0]
    }
}

// MARK: - Live Observable Reading Options State

@available(iOS 16.0, *)
final class BayaanReadingOptionsState: ObservableObject {
    let context: String // "mushaf" | "player" | "settings"
    @Published var viewMode: String          // "mushaf" | "list"
    @Published var scrollDirection: String   // "horizontal" | "vertical"
    @Published var pageLayout: String        // "book" | "fullscreen"
    @Published var themeMode: String         // "light" | "dark" | "system"
    @Published var systemIsDark: Bool
    @Published var lightThemeId: String
    @Published var darkThemeId: String
    @Published var arabicTextWeight: String  // "normal" | "medium" | "bold"
    @Published var arabicFontSize: Double
    @Published var translationFontSize: Double
    @Published var transliterationFontSize: Double
    @Published var showTranslation: Bool
    @Published var showTransliteration: Bool
    @Published var showWBW: Bool
    @Published var showTajweed: Bool
    @Published var showAllahNameHighlight: Bool
    @Published var allahNameHighlightColor: String // "gold" | "emerald" | "blue" | "rose"
    @Published var showThemes: Bool
    @Published var wbwShowTranslation: Bool
    @Published var wbwShowTransliteration: Bool
    @Published var mushafRenderer: String    // "dk_v1" | "dk_v2" | "dk_indopak" | "qcf_v2"
    @Published var rewayah: String           // "hafs" | "shubah" | "warsh" | ...
    @Published var showRewayahDiffs: Bool
    @Published var accentHex: String
    @Published var translationLabel: String

    var effectiveIsDark: Bool {
        if themeMode == "dark" { return true }
        if themeMode == "light" { return false }
        return systemIsDark
    }

    var activeReadingTheme: BayaanReadingThemeOption {
        let id = effectiveIsDark ? darkThemeId : lightThemeId
        return BayaanReadingThemeOption.theme(forId: id, isDark: effectiveIsDark)
    }

    var textColor: Color { activeReadingTheme.textColor }
    var bgColor: Color { activeReadingTheme.backgroundColor }
    var mutedText: Color { activeReadingTheme.textColor.opacity(0.55) }
    var helperText: Color { activeReadingTheme.textColor.opacity(0.50) }
    var cardFill: Color {
        effectiveIsDark ? Color.white.opacity(0.07) : activeReadingTheme.textColor.opacity(0.05)
    }
    var separatorColor: Color { activeReadingTheme.textColor.opacity(0.14) }
    var accentColor: Color { Color(BayaanColorParser.parse(accentHex) ?? .systemBlue) }

    init(raw: [String: Any], systemIsDark: Bool) {
        self.context = (raw["context"] as? String) ?? "mushaf"
        self.viewMode = (raw["viewMode"] as? String) ?? "mushaf"
        self.scrollDirection = (raw["scrollDirection"] as? String) ?? "horizontal"
        self.pageLayout = (raw["pageLayout"] as? String) ?? "book"
        self.themeMode = (raw["themeMode"] as? String) ?? "light"
        self.systemIsDark = systemIsDark
        self.lightThemeId = (raw["lightThemeId"] as? String) ?? "default"
        self.darkThemeId = (raw["darkThemeId"] as? String) ?? "dark-default"
        self.arabicTextWeight = (raw["arabicTextWeight"] as? String) ?? "normal"
        self.arabicFontSize = (raw["arabicFontSize"] as? Double) ?? 26
        self.translationFontSize = (raw["translationFontSize"] as? Double) ?? 18
        self.transliterationFontSize = (raw["transliterationFontSize"] as? Double) ?? 18
        self.showTranslation = (raw["showTranslation"] as? Bool) ?? true
        self.showTransliteration = (raw["showTransliteration"] as? Bool) ?? false
        self.showWBW = (raw["showWBW"] as? Bool) ?? false
        self.showTajweed = (raw["showTajweed"] as? Bool) ?? false
        self.showAllahNameHighlight = (raw["showAllahNameHighlight"] as? Bool) ?? false
        self.allahNameHighlightColor = (raw["allahNameHighlightColor"] as? String) ?? "gold"
        self.showThemes = (raw["showThemes"] as? Bool) ?? false
        self.wbwShowTranslation = (raw["wbwShowTranslation"] as? Bool) ?? true
        self.wbwShowTransliteration = (raw["wbwShowTransliteration"] as? Bool) ?? false
        self.mushafRenderer = (raw["mushafRenderer"] as? String) ?? "dk_v2"
        self.rewayah = (raw["rewayah"] as? String) ?? "hafs"
        self.showRewayahDiffs = (raw["showRewayahDiffs"] as? Bool) ?? true
        self.accentHex = (raw["accentColor"] as? String) ?? "#2B6CB0"
        self.translationLabel = (raw["translationLabel"] as? String) ?? "Saheeh International"
    }
}

// MARK: - Pure UIKit Sheet Host (1:1 Match to MushafLayoutSheet.tsx + NativeSheetHost.ios.tsx)

@MainActor
final class BayaanReadingOptionsHost: NSObject, UIAdaptivePresentationControllerDelegate {
    static let shared = BayaanReadingOptionsHost()

    var onOptionEvent: (([String: Any]) -> Void)?

    private weak var presentedHostingVC: UIViewController?
    private var stateBox: AnyObject?

    private override init() {
        super.init()
    }

    func present(raw: [String: Any]) {
        guard #available(iOS 16.0, *) else { return }
        BayaanFontRegistry.ensureRegistered()

        if let existing = presentedHostingVC, existing.presentingViewController != nil {
            existing.dismiss(animated: false) { [weak self] in
                self?.presentFresh(raw: raw)
            }
        } else {
            presentFresh(raw: raw)
        }
    }

    func dismiss() {
        guard let vc = presentedHostingVC else { return }
        presentedHostingVC = nil
        stateBox = nil
        vc.dismiss(animated: true)
    }

    @available(iOS 16.0, *)
    private func presentFresh(raw: [String: Any]) {
        guard let presenter = Self.topViewController() else { return }
        let sysDark = presenter.traitCollection.userInterfaceStyle == .dark
        let state = BayaanReadingOptionsState(raw: raw, systemIsDark: sysDark)
        self.stateBox = state

        let rootView = BayaanReadingOptionsView(
            state: state,
            onEmit: { [weak self] event in
                self?.onOptionEvent?(event)
            },
            onSetLargeDetent: { [weak self] large in
                self?.setLargeDetent(large)
            },
            onUpdateAppearance: { [weak self] isDark in
                self?.presentedHostingVC?.overrideUserInterfaceStyle = isDark ? .dark : .light
            },
            onClose: { [weak self] in
                self?.dismissWithEvent()
            }
        )

        let hosting = UIHostingController(rootView: rootView)
        hosting.overrideUserInterfaceStyle = state.effectiveIsDark ? .dark : .light
        hosting.view.backgroundColor = .clear

        if UIDevice.current.userInterfaceIdiom == .pad {
            hosting.modalPresentationStyle = .formSheet
            hosting.preferredContentSize = CGSize(width: 520, height: 680)
        } else {
            hosting.modalPresentationStyle = .pageSheet
            if let sheet = hosting.sheetPresentationController {
                // Exact parity with MushafLayoutSheet: opens at medium (so Mushaf stays visible behind)
                // and grows to large when opening any folded card or pushing Mushaf Text!
                sheet.detents = [.medium(), .large()]
                sheet.selectedDetentIdentifier = .medium
                sheet.largestUndimmedDetentIdentifier = .medium
                sheet.prefersGrabberVisible = true
                sheet.prefersScrollingExpandsWhenScrolledToEdge = true
                sheet.preferredCornerRadius = 28
            }
        }
        hosting.presentationController?.delegate = self
        self.presentedHostingVC = hosting
        presenter.present(hosting, animated: true)
    }

    private func setLargeDetent(_ large: Bool) {
        guard UIDevice.current.userInterfaceIdiom != .pad,
              let sheet = presentedHostingVC?.sheetPresentationController
        else { return }
        sheet.animateChanges {
            sheet.selectedDetentIdentifier = large ? .large : .medium
        }
    }

    private func dismissWithEvent() {
        let vc = presentedHostingVC
        presentedHostingVC = nil
        stateBox = nil
        vc?.dismiss(animated: true) { [weak self] in
            self?.onOptionEvent?(["type": "dismissed"])
        }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        presentedHostingVC = nil
        stateBox = nil
        onOptionEvent?(["type": "dismissed"])
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

// MARK: - 1:1 SwiftUI Reading Options View (`MushafOptionsContent.tsx`)

@available(iOS 16.0, *)
private struct BayaanReadingOptionsView: View {
    @ObservedObject var state: BayaanReadingOptionsState
    let onEmit: ([String: Any]) -> Void
    let onSetLargeDetent: (Bool) -> Void
    let onUpdateAppearance: (Bool) -> Void
    let onClose: () -> Void

    private enum FoldCard: Equatable {
        case text, verse, highlights, words
    }

    @State private var openCard: FoldCard? = nil
    @State private var showingMushafText: Bool = false
    @State private var sizeTarget: String = "arabic" // "arabic" | "translation" | "transliteration"
    @State private var legendOpen: Bool = false

    private var fromPlayer: Bool { state.context == "player" }
    private var listLike: Bool { fromPlayer || state.viewMode == "list" }

    private var pageInset: CGFloat { bayaanMS(16) }
    private var rowInset: CGFloat { bayaanMS(18) }
    private var sectionGap: CGFloat { bayaanMS(22) }
    private var cardRadius: CGFloat { bayaanMS(24) }

    var body: some View {
        VStack(spacing: 0) {
            // Exact RN `MushafOptionsContent.tsx` header: "Reading" + 32pt circle X button
            HStack {
                Text("Reading")
                    .font(Font.custom("Manrope-Bold", size: bayaanMS(18)))
                    .foregroundStyle(state.textColor)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: bayaanMS(13), weight: .semibold))
                        .foregroundStyle(state.textColor)
                        .frame(width: bayaanMS(32), height: bayaanMS(32))
                        .background(Circle().fill(state.textColor.opacity(0.07)))
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, pageInset + bayaanMS(6))
            .padding(.trailing, pageInset)
            .padding(.top, 20)
            .padding(.bottom, bayaanMS(12))

            // Cross-sliding body: main options vs pushed Mushaf Text screen
            ZStack {
                if !showingMushafText {
                    mainScroll
                        .transition(.asymmetric(
                            insertion: .move(edge: .leading).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                } else {
                    mushafTextScreen
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing),
                            removal: .move(edge: .trailing)
                        ))
                }
            }
            .animation(.easeOut(duration: 0.24), value: showingMushafText)
        }
        .onChange(of: openCard) { next in
            onSetLargeDetent(next != nil || showingMushafText)
        }
        .onChange(of: showingMushafText) { pushed in
            onSetLargeDetent(pushed || openCard != nil)
        }
        .onChange(of: state.viewMode) { next in
            if next != "list" && openCard == .verse {
                openCard = nil
            }
        }
    }

    // MARK: - Main Scroll Content

    private var mainScroll: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: sectionGap) {
                if !fromPlayer {
                    viewSection
                    layoutSection
                }
                themeSection
                textCard
                if listLike {
                    underVerseCard
                }
                highlightsCard
                wordDetailsCard
                mushafTextPushRow
            }
            .padding(.horizontal, pageInset)
            .padding(.top, bayaanMS(4))
            .padding(.bottom, bayaanMS(32))
        }
    }

    // MARK: - 1. View Section (`TopSections.tsx::ViewSection`)

    private var viewSection: some View {
        VStack(alignment: .leading, spacing: bayaanMS(8)) {
            sectionHeader("View")
            HStack(spacing: bayaanMS(10)) {
                pictureTile(label: "Mushaf", selected: state.viewMode == "mushaf") {
                    BayaanTileArt(kind: .mushaf, selected: state.viewMode == "mushaf", textColor: state.textColor, pageColor: state.bgColor)
                } action: {
                    selectViewMode("mushaf")
                }
                pictureTile(label: "List", selected: state.viewMode == "list") {
                    BayaanTileArt(kind: .list, selected: state.viewMode == "list", textColor: state.textColor, pageColor: state.bgColor)
                } action: {
                    selectViewMode("list")
                }
            }
            helperLabel(state.viewMode == "mushaf"
                ? "The printed page, exactly as in the mushaf."
                : "One verse at a time, with translation underneath.")
        }
    }

    private func selectViewMode(_ mode: String) {
        guard state.viewMode != mode else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeInOut(duration: 0.2)) {
            state.viewMode = mode
        }
        onEmit(["type": "setViewMode", "value": mode])
    }

    // MARK: - 2. Layout Section (`TopSections.tsx::LayoutSection`)

    private var currentReadingLayout: String {
        if state.viewMode == "list" {
            return state.scrollDirection == "vertical" ? "continuous" : "pages"
        }
        if state.scrollDirection == "vertical" { return "scroll" }
        return state.pageLayout == "book" ? "book" : "single"
    }

    private var layoutSection: some View {
        VStack(alignment: .leading, spacing: bayaanMS(8)) {
            sectionHeader("Layout")
            if state.viewMode == "mushaf" {
                HStack(spacing: bayaanMS(10)) {
                    pictureTile(label: "Single page", selected: currentReadingLayout == "single") {
                        BayaanTileArt(kind: .single, selected: currentReadingLayout == "single", textColor: state.textColor, pageColor: state.bgColor)
                    } action: {
                        chooseLayout("single")
                    }
                    pictureTile(label: "Book", selected: currentReadingLayout == "book") {
                        BayaanTileArt(kind: .book, selected: currentReadingLayout == "book", textColor: state.textColor, pageColor: state.bgColor)
                    } action: {
                        chooseLayout("book")
                    }
                    pictureTile(label: "Scroll", selected: currentReadingLayout == "scroll") {
                        BayaanTileArt(kind: .scroll, selected: currentReadingLayout == "scroll", textColor: state.textColor, pageColor: state.bgColor)
                    } action: {
                        chooseLayout("scroll")
                    }
                }
            } else {
                HStack(spacing: bayaanMS(10)) {
                    pictureTile(label: "Pages", selected: currentReadingLayout == "pages") {
                        BayaanTileArt(kind: .pages, selected: currentReadingLayout == "pages", textColor: state.textColor, pageColor: state.bgColor)
                    } action: {
                        chooseLayout("pages")
                    }
                    pictureTile(label: "Continuous", selected: currentReadingLayout == "continuous") {
                        BayaanTileArt(kind: .continuous, selected: currentReadingLayout == "continuous", textColor: state.textColor, pageColor: state.bgColor)
                    } action: {
                        chooseLayout("continuous")
                    }
                }
            }
            helperLabel(layoutHelperText(currentReadingLayout))
        }
    }

    private func layoutHelperText(_ layout: String) -> String {
        switch layout {
        case "single": return "Swipe sideways, one page at a time."
        case "book": return "Swipe sideways, with a spine and page edges like a printed mushaf."
        case "scroll": return "Pages run top to bottom. Scroll up to keep reading."
        case "pages": return "Swipe sideways through a page of verses at a time."
        case "continuous": return "Verses flow top to bottom without breaks."
        default: return ""
        }
    }

    private func chooseLayout(_ layout: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        switch layout {
        case "single":
            state.scrollDirection = "horizontal"
            state.pageLayout = "fullscreen"
            onEmit(["type": "setLayout", "scrollDirection": "horizontal", "pageLayout": "fullscreen"])
        case "book":
            state.scrollDirection = "horizontal"
            state.pageLayout = "book"
            onEmit(["type": "setLayout", "scrollDirection": "horizontal", "pageLayout": "book"])
        case "scroll", "continuous":
            state.scrollDirection = "vertical"
            onEmit(["type": "setLayout", "scrollDirection": "vertical"])
        case "pages":
            state.scrollDirection = "horizontal"
            onEmit(["type": "setLayout", "scrollDirection": "horizontal"])
        default:
            break
        }
    }

    // MARK: - 3. Theme Section (`TopSections.tsx::ThemeSection`)

    private var themeModeDisplayName: String {
        switch state.themeMode {
        case "dark": return "Dark"
        case "system": return "Auto"
        default: return "Light"
        }
    }

    private var themeSection: some View {
        let themes = state.effectiveIsDark ? BayaanReadingThemeOption.darkThemes : BayaanReadingThemeOption.lightThemes
        let selectedId = state.effectiveIsDark ? state.darkThemeId : state.lightThemeId

        return VStack(alignment: .leading, spacing: bayaanMS(8)) {
            HStack {
                Text("Theme")
                    .font(Font.custom("Manrope-SemiBold", size: bayaanMS(12)))
                    .foregroundStyle(state.mutedText)
                    .padding(.leading, rowInset)
                Spacer()
                Menu {
                    Button { chooseThemeMode("light") } label: {
                        if state.themeMode == "light" { Label("Light", systemImage: "checkmark") } else { Text("Light") }
                    }
                    Button { chooseThemeMode("dark") } label: {
                        if state.themeMode == "dark" { Label("Dark", systemImage: "checkmark") } else { Text("Dark") }
                    }
                    Button { chooseThemeMode("system") } label: {
                        if state.themeMode == "system" { Label("Auto", systemImage: "checkmark") } else { Text("Auto") }
                    }
                } label: {
                    HStack(spacing: bayaanMS(4)) {
                        Text(themeModeDisplayName)
                            .font(Font.custom("Manrope-SemiBold", size: bayaanMS(12)))
                            .foregroundStyle(state.textColor)
                        Image(systemName: "chevron.down")
                            .font(.system(size: bayaanMS(10), weight: .semibold))
                            .foregroundStyle(state.textColor)
                    }
                    .padding(.horizontal, bayaanMS(10))
                    .padding(.vertical, bayaanMS(5))
                    .background(Capsule().fill(state.textColor.opacity(0.07)))
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: bayaanMS(10)) {
                    ForEach(themes) { option in
                        let isSelected = option.id == selectedId
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            if state.effectiveIsDark {
                                state.darkThemeId = option.id
                            } else {
                                state.lightThemeId = option.id
                            }
                            onEmit(["type": "setReadingTheme", "value": option.id])
                        } label: {
                            VStack(spacing: bayaanMS(6)) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                        .fill(option.backgroundColor)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                                .stroke(option.textColor.opacity(0.18), lineWidth: 0.5)
                                        )
                                        .overlay(
                                            VStack(alignment: .trailing, spacing: bayaanMS(4)) {
                                                RoundedRectangle(cornerRadius: 2).fill(option.textColor.opacity(0.45)).frame(height: 3)
                                                RoundedRectangle(cornerRadius: 2).fill(option.textColor.opacity(0.45)).frame(height: 3)
                                                RoundedRectangle(cornerRadius: 2).fill(option.textColor.opacity(0.45)).frame(width: bayaanMS(24), height: 3)
                                            }
                                            .padding(.horizontal, bayaanMS(8))
                                        )
                                        .padding(bayaanMS(3))
                                }
                                .frame(width: bayaanMS(64), height: bayaanMS(52))
                                .overlay(
                                    RoundedRectangle(cornerRadius: bayaanMS(17), style: .continuous)
                                        .stroke(isSelected ? state.textColor : Color.clear, lineWidth: 2.5)
                                )
                                .scaleEffect(isSelected ? 1.0 : 0.98)

                                Text(option.name)
                                    .font(Font.custom(isSelected ? "Manrope-SemiBold" : "Manrope-Medium", size: bayaanMS(11)))
                                    .foregroundStyle(isSelected ? state.textColor : state.mutedText)
                                    .lineLimit(1)
                            }
                            .frame(width: bayaanMS(68))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, pageInset)
                .padding(.vertical, 2)
            }
            .padding(.horizontal, -pageInset)

            helperLabel("Light, Dark and Auto change the whole app. Auto follows your phone.")
        }
    }

    private func chooseThemeMode(_ next: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let prevDark = state.effectiveIsDark
        state.themeMode = next
        let newDark = state.effectiveIsDark
        var pairedId: String? = nil
        if prevDark != newDark {
            let fromList = prevDark ? BayaanReadingThemeOption.darkThemes : BayaanReadingThemeOption.lightThemes
            let toList = newDark ? BayaanReadingThemeOption.darkThemes : BayaanReadingThemeOption.lightThemes
            let curId = prevDark ? state.darkThemeId : state.lightThemeId
            let idx = fromList.firstIndex(where: { $0.id == curId }) ?? 0
            let paired = toList[min(max(idx, 0), toList.count - 1)].id
            pairedId = paired
            if newDark { state.darkThemeId = paired } else { state.lightThemeId = paired }
        }
        onUpdateAppearance(newDark)
        var evt: [String: Any] = ["type": "setThemeMode", "value": next]
        if let pairedId { evt["pairedThemeId"] = pairedId }
        onEmit(evt)
    }

    // MARK: - 4. Text Card (`TextCard.tsx`)

    private var weightLabel: String {
        switch state.arabicTextWeight {
        case "medium": return "Medium"
        case "bold": return "Bold"
        default: return "Normal"
        }
    }

    private var textSummary: String {
        if listLike {
            return "Arabic size \(Int(round(state.arabicFontSize))) · \(weightLabel)"
        }
        return "\(weightLabel) weight"
    }

    private var textCard: some View {
        let isOpen = openCard == .text
        return groupedCard {
            foldHeader(title: "Text", summary: textSummary, open: isOpen) {
                toggleCard(.text)
            }
            if isOpen {
                VStack(alignment: .leading, spacing: bayaanMS(10)) {
                    if listLike {
                        sizeControl
                    }
                    Text("Weight")
                        .font(Font.custom("Manrope-SemiBold", size: bayaanMS(12)))
                        .foregroundStyle(state.mutedText)
                        .padding(.horizontal, rowInset)
                        .padding(.top, bayaanMS(4))

                    HStack(spacing: bayaanMS(10)) {
                        ForEach(["normal", "medium", "bold"], id: \.self) { opt in
                            let label = opt.capitalized
                            let sel = state.arabicTextWeight == opt
                            pictureTile(label: label, selected: sel) {
                                Text("ٱللَّه")
                                    .font(Font.custom(dkFontNameForActiveRenderer, size: bayaanMS(24)))
                                    .foregroundStyle(state.textColor)
                                    .shadow(color: opt == "bold" ? state.textColor.opacity(0.85) : (opt == "medium" ? state.textColor.opacity(0.45) : .clear), radius: 0.35, x: 0.3, y: 0)
                            } action: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                state.arabicTextWeight = opt
                                onEmit(["type": "setArabicTextWeight", "value": opt])
                            }
                        }
                    }
                    .padding(.horizontal, bayaanMS(12))

                    helperLabel(listLike
                        ? "Each text keeps its own size."
                        : "Mushaf pages keep their printed size. Switch to List to resize.")
                }
                .padding(.bottom, bayaanMS(14))
            }
        }
    }

    private var currentSliderBinding: Binding<Double> {
        Binding<Double>(
            get: {
                switch sizeTarget {
                case "translation": return state.translationFontSize
                case "transliteration": return state.transliterationFontSize
                default: return state.arabicFontSize
                }
            },
            set: { newVal in
                let rounded = round(newVal)
                switch sizeTarget {
                case "translation":
                    state.translationFontSize = rounded
                    onEmit(["type": "setTranslationFontSize", "value": rounded])
                case "transliteration":
                    state.transliterationFontSize = rounded
                    onEmit(["type": "setTransliterationFontSize", "value": rounded])
                default:
                    state.arabicFontSize = rounded
                    onEmit(["type": "setArabicFontSize", "value": rounded])
                }
            }
        )
    }

    private var sizeControl: some View {
        VStack(spacing: bayaanMS(10)) {
            // Preview box
            VStack {
                if sizeTarget == "arabic" {
                    Text("بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ")
                        .font(Font.custom(dkFontNameForActiveRenderer, size: bayaanMS(state.arabicFontSize)))
                        .foregroundStyle(state.textColor)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                } else if sizeTarget == "translation" {
                    Text("In the name of Allah, the Entirely Merciful, the Especially Merciful.")
                        .font(Font.custom("Manrope-Regular", size: bayaanMS(state.translationFontSize)))
                        .foregroundStyle(state.textColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("Bismi Allahi alrrahmani alrraheemi")
                        .font(Font.custom("Manrope-Regular", size: bayaanMS(state.transliterationFontSize)))
                        .foregroundStyle(state.textColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, bayaanMS(12))
            .padding(.vertical, bayaanMS(10))
            .background(
                RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                    .fill(state.bgColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                            .stroke(state.textColor.opacity(0.10), lineWidth: 0.5)
                    )
            )
            .padding(.horizontal, bayaanMS(12))

            Picker("Text target", selection: $sizeTarget) {
                Text("Arabic").tag("arabic")
                Text("Translation").tag("translation")
                Text("Translit.").tag("transliteration")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, rowInset)

            HStack(spacing: bayaanMS(14)) {
                Text("A")
                    .font(Font.custom("Manrope-SemiBold", size: bayaanMS(12)))
                    .foregroundStyle(state.mutedText)
                Slider(value: currentSliderBinding, in: 14...40, step: 1)
                    .tint(state.textColor)
                Text("A")
                    .font(Font.custom("Manrope-SemiBold", size: bayaanMS(18)))
                    .foregroundStyle(state.mutedText)
            }
            .padding(.horizontal, rowInset)
        }
    }

    // MARK: - 5. Under Each Verse Card (List / Player only, `WordCards.tsx::UnderVerseCard`)

    private var underVerseSummary: String {
        var parts: [String] = []
        if state.showTranslation { parts.append("Translation") }
        if state.showTransliteration { parts.append("Transliteration") }
        if state.showWBW { parts.append("Word by word") }
        return parts.isEmpty ? "Nothing" : parts.joined(separator: ", ")
    }

    private var underVerseCard: some View {
        let isOpen = openCard == .verse
        return groupedCard {
            foldHeader(title: "Under each verse", summary: underVerseSummary, open: isOpen) {
                toggleCard(.verse)
            }
            if isOpen {
                VStack(alignment: .leading, spacing: bayaanMS(10)) {
                    HStack(spacing: bayaanMS(8)) {
                        toggleChip("Translation", checked: state.showTranslation) {
                            state.showTranslation.toggle()
                            onEmit(["type": "toggleTranslation", "value": state.showTranslation])
                        }
                        toggleChip("Transliteration", checked: state.showTransliteration) {
                            state.showTransliteration.toggle()
                            onEmit(["type": "toggleTransliteration", "value": state.showTransliteration])
                        }
                    }
                    .padding(.horizontal, rowInset)

                    HStack(spacing: bayaanMS(8)) {
                        toggleChip("Word by word", checked: state.showWBW) {
                            state.showWBW.toggle()
                            onEmit(["type": "toggleWBW", "value": state.showWBW])
                        }
                    }
                    .padding(.horizontal, rowInset)

                    Text("Pick any. Translation is \(state.translationLabel).")
                        .font(Font.custom("Manrope-Regular", size: bayaanMS(12)))
                        .foregroundStyle(state.helperText)
                        .padding(.horizontal, rowInset)
                }
                .padding(.top, 2)
                .padding(.bottom, bayaanMS(14))
            }
        }
    }

    private func toggleChip(_ label: String, checked: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: bayaanMS(6)) {
                if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: bayaanMS(11), weight: .bold))
                        .foregroundStyle(state.bgColor)
                }
                Text(label)
                    .font(Font.custom("Manrope-SemiBold", size: bayaanMS(12)))
                    .foregroundStyle(checked ? state.bgColor : state.textColor)
            }
            .padding(.horizontal, bayaanMS(12))
            .frame(minHeight: bayaanMS(36))
            .background(
                Capsule()
                    .fill(checked ? state.textColor : Color.clear)
                    .overlay(
                        Capsule()
                            .stroke(checked ? state.textColor : state.textColor.opacity(0.16), lineWidth: 1.5)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 6. Highlights Card (`HighlightsCard.tsx`)

    private var isHafs: Bool { state.rewayah == "hafs" }
    private var tajweedShown: Bool { isHafs && state.showTajweed }

    private var highlightsSummary: String {
        var parts: [String] = []
        if tajweedShown { parts.append("Tajweed") }
        if state.showAllahNameHighlight { parts.append("Names of Allah") }
        if state.showThemes { parts.append("Thematic") }
        return parts.isEmpty ? "Off" : parts.joined(separator: ", ")
    }

    private var allahSwatches: [(id: String, label: String, light: String, dark: String)] {
        [
            ("gold", "Gold", "#A86A00", "#F6C453"),
            ("emerald", "Emerald", "#1F7A52", "#68D391"),
            ("blue", "Blue", "#2B6CB0", "#63B3ED"),
            ("rose", "Rose", "#C05669", "#FC8181"),
        ]
    }

    private var activeAllahHex: String {
        let opt = allahSwatches.first(where: { $0.id == state.allahNameHighlightColor }) ?? allahSwatches[0]
        return state.effectiveIsDark ? opt.dark : opt.light
    }

    private var tajweedLegendEntries: [(label: String, detail: String, hex: String)] {
        let dark = state.effectiveIsDark
        return [
            ("Necessary madd", "6 counts", dark ? "#E85D75" : "#C41E3A"),
            ("Obligatory madd", "4 or 5 counts", dark ? "#F07A8C" : "#D92B4B"),
            ("Permissible madd", "2, 4 or 6", dark ? "#F5A352" : "#E07B24"),
            ("Normal madd", "2 counts", dark ? "#E8B768" : "#C98A2E"),
            ("Ghunnah", "nasal sound", dark ? "#52C77A" : "#169200"),
            ("Qalqalah", "echo", dark ? "#4DB5FF" : "#0094FF"),
            ("Tafkhim", "heavy letters", dark ? "#7C9EFF" : "#2E5AAC"),
            ("Silent", "not pronounced", dark ? "#8E96A0" : "#999999"),
        ]
    }

    private var highlightsCard: some View {
        let isOpen = openCard == .highlights
        let rewayahShort = rewayahShortLabel(state.rewayah)
        let tajweedSub = isHafs
            ? "Each rule of recitation gets its own color"
            : "Hafs only. Not shown for \(rewayahShort)."

        return groupedCard {
            foldHeader(title: "Highlights", summary: highlightsSummary, open: isOpen) {
                toggleCard(.highlights)
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    // Live 2:7 Highlight Preview Box
                    ZStack {
                        RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                            .fill(state.bgColor)
                        if state.showThemes {
                            RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                .fill(state.textColor.opacity(0.12))
                        }
                        highlightPreviewAttributedText
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, bayaanMS(12))
                            .padding(.vertical, bayaanMS(10))
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                            .stroke(state.textColor.opacity(0.10), lineWidth: 0.5)
                    )
                    .padding(.horizontal, bayaanMS(12))
                    .padding(.vertical, bayaanMS(4))

                    switchRow(
                        title: "Tajweed colors",
                        subtitle: tajweedSub,
                        isOn: Binding(
                            get: { tajweedShown },
                            set: { val in
                                state.showTajweed = val
                                onEmit(["type": "setTajweed", "value": val])
                            }
                        ),
                        disabled: !isHafs
                    )

                    // Collapsible "What the colors mean" legend
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { legendOpen.toggle() }
                    } label: {
                        HStack(spacing: bayaanMS(8)) {
                            HStack(spacing: 4) {
                                ForEach(["#169200", "#2E5AAC", "#C41E3A", "#C98A2E"], id: \.self) { hex in
                                    Circle()
                                        .fill(Color(BayaanColorParser.parse(hex) ?? .label))
                                        .frame(width: 7, height: 7)
                                }
                            }
                            Text("What the colors mean")
                                .font(Font.custom("Manrope-SemiBold", size: bayaanMS(12)))
                                .foregroundStyle(state.mutedText)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: bayaanMS(11), weight: .semibold))
                                .foregroundStyle(state.textColor.opacity(0.40))
                                .rotationEffect(.degrees(legendOpen ? 90 : 0))
                        }
                        .padding(.horizontal, rowInset)
                        .frame(minHeight: 38)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if legendOpen {
                        VStack(spacing: bayaanMS(6)) {
                            ForEach(tajweedLegendEntries, id: \.label) { entry in
                                HStack(spacing: bayaanMS(8)) {
                                    Circle()
                                        .fill(Color(BayaanColorParser.parse(entry.hex) ?? .label))
                                        .frame(width: 8, height: 8)
                                    Text(entry.label)
                                        .font(Font.custom("Manrope-SemiBold", size: bayaanMS(12)))
                                        .foregroundStyle(state.textColor)
                                    Spacer()
                                    Text(entry.detail)
                                        .font(Font.custom("Manrope-Regular", size: bayaanMS(11)))
                                        .foregroundStyle(state.helperText)
                                }
                            }
                        }
                        .padding(.horizontal, rowInset)
                        .padding(.bottom, bayaanMS(10))
                    }

                    cardSeparator

                    switchRow(
                        title: "Names of Allah",
                        subtitle: "Allah and Rabb in the color you pick",
                        isOn: Binding(
                            get: { state.showAllahNameHighlight },
                            set: { val in
                                state.showAllahNameHighlight = val
                                onEmit(["type": "setAllahHighlight", "value": val])
                            }
                        )
                    )

                    if state.showAllahNameHighlight {
                        HStack(spacing: bayaanMS(14)) {
                            ForEach(allahSwatches, id: \.id) { swatch in
                                let hex = state.effectiveIsDark ? swatch.dark : swatch.light
                                let sel = state.allahNameHighlightColor == swatch.id
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    state.allahNameHighlightColor = swatch.id
                                    onEmit(["type": "setAllahHighlightColor", "value": swatch.id])
                                } label: {
                                    Circle()
                                        .fill(Color(BayaanColorParser.parse(hex) ?? .systemYellow))
                                        .frame(width: bayaanMS(28), height: bayaanMS(28))
                                        .padding(3)
                                        .overlay(
                                            Circle()
                                                .stroke(sel ? state.textColor : Color.clear, lineWidth: 2)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, rowInset)
                        .padding(.bottom, bayaanMS(12))
                    }

                    cardSeparator

                    switchRow(
                        title: "Thematic passages",
                        subtitle: "Shades each passage so you can see where the theme changes",
                        isOn: Binding(
                            get: { state.showThemes },
                            set: { val in
                                state.showThemes = val
                                onEmit(["type": "setShowThemes", "value": val])
                            }
                        )
                    )
                }
                .padding(.bottom, bayaanMS(4))
            }
        }
    }

    private var highlightPreviewAttributedText: Text {
        let dkFont = Font.custom(dkFontNameForActiveRenderer, size: bayaanMS(20))
        let baseColor = state.textColor
        let allahCol = state.showAllahNameHighlight
            ? Color(BayaanColorParser.parse(activeAllahHex) ?? .systemOrange)
            : baseColor
        let ghunnahCol = tajweedShown ? Color(BayaanColorParser.parse(state.effectiveIsDark ? "#52C77A" : "#169200") ?? .systemGreen) : baseColor
        let maddCol = tajweedShown ? Color(BayaanColorParser.parse(state.effectiveIsDark ? "#E8B768" : "#C98A2E") ?? .systemOrange) : baseColor

        return Text("خَتَمَ ").font(dkFont).foregroundColor(baseColor)
            + Text("ٱللَّهُ").font(dkFont).foregroundColor(allahCol)
            + Text(" عَلَىٰ قُلُوبِهِمْ وَعَلَىٰ سَمْعِهِمْ ۖ وَعَلَىٰٓ ").font(dkFont).foregroundColor(maddCol)
            + Text("أَبْصَـٰرِهِمْ غِشَـٰوَةٌ").font(dkFont).foregroundColor(ghunnahCol)
    }

    // MARK: - 7. Word Details Card (`WordCards.tsx::WordDetailsCard`)

    private var wordDetailsSummary: String {
        var parts: [String] = []
        if state.wbwShowTranslation { parts.append("Meaning") }
        if state.wbwShowTransliteration { parts.append("Transliteration") }
        return parts.isEmpty ? "Off" : parts.joined(separator: ", ")
    }

    private var wordDetailsCard: some View {
        let isOpen = openCard == .words
        return groupedCard {
            foldHeader(title: "Word details", summary: wordDetailsSummary, open: isOpen) {
                toggleCard(.words)
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    // RTL 2-word live preview
                    HStack(spacing: bayaanMS(24)) {
                        wordDetailSample(arabic: "ٱلرَّحِيمِ", meaning: "the Most Merciful", translit: "ar-raḥīm")
                        wordDetailSample(arabic: "ٱللَّهِ", meaning: "(of) Allah", translit: "allāhi")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, bayaanMS(12))
                    .padding(.vertical, bayaanMS(10))
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                            .fill(state.bgColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                    .stroke(state.textColor.opacity(0.10), lineWidth: 0.5)
                            )
                    )
                    .padding(.horizontal, bayaanMS(12))
                    .padding(.vertical, bayaanMS(4))

                    switchRow(
                        title: "Meaning",
                        subtitle: nil,
                        isOn: Binding(
                            get: { state.wbwShowTranslation },
                            set: { val in
                                state.wbwShowTranslation = val
                                onEmit(["type": "setWBWTranslation", "value": val])
                            }
                        )
                    )

                    cardSeparator

                    switchRow(
                        title: "Transliteration",
                        subtitle: nil,
                        isOn: Binding(
                            get: { state.wbwShowTransliteration },
                            set: { val in
                                state.wbwShowTransliteration = val
                                onEmit(["type": "setWBWTransliteration", "value": val])
                            }
                        )
                    )

                    Text("Shown when you tap a word, and under each word when Word by word is on.")
                        .font(Font.custom("Manrope-Regular", size: bayaanMS(12)))
                        .foregroundStyle(state.helperText)
                        .padding(.horizontal, rowInset)
                        .padding(.top, bayaanMS(8))
                        .padding(.bottom, bayaanMS(14))
                }
            }
        }
    }

    private func wordDetailSample(arabic: String, meaning: String, translit: String) -> some View {
        VStack(spacing: 3) {
            Text(arabic)
                .font(Font.custom(dkFontNameForActiveRenderer, size: bayaanMS(21)))
                .foregroundStyle(state.textColor)
            if state.wbwShowTranslation {
                Text(meaning)
                    .font(Font.custom("Manrope-SemiBold", size: bayaanMS(12)))
                    .foregroundStyle(state.textColor)
            }
            if state.wbwShowTransliteration {
                Text(translit)
                    .font(Font.custom("Manrope-Regular", size: bayaanMS(11)))
                    .italic()
                    .foregroundStyle(state.mutedText)
            }
        }
        .frame(minWidth: bayaanMS(90))
    }

    // MARK: - 8. Mushaf Text Push Row & Pushed Screen (`MushafTextScreen.tsx`)

    private var mushafTextSummary: String {
        "\(scriptLabel(state.mushafRenderer)) · \(rewayahShortLabel(state.rewayah))"
    }

    private var mushafTextPushRow: some View {
        groupedCard {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showingMushafText = true
            } label: {
                HStack(spacing: bayaanMS(12)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mushaf text")
                            .font(Font.custom("Manrope-SemiBold", size: bayaanMS(15)))
                            .foregroundStyle(state.textColor)
                        Text(mushafTextSummary)
                            .font(Font.custom("Manrope-Regular", size: bayaanMS(12)))
                            .foregroundStyle(state.helperText)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: bayaanMS(13), weight: .semibold))
                        .foregroundStyle(state.textColor.opacity(0.40))
                }
                .padding(.horizontal, rowInset)
                .padding(.vertical, bayaanMS(10))
                .frame(minHeight: bayaanMS(56))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var mushafTextScreen: some View {
        let scripts: [(id: String, label: String, subtitle: String, fontName: String, isBeta: Bool)] = [
            ("dk_v1", "Madani 1405", "Classic King Fahd Complex print", "DigitalKhattQuranicV1", false),
            ("dk_v2", "Madani 1421", "Modern King Fahd Complex print", "DigitalKhatt", false),
            ("dk_indopak", "IndoPak", "Subcontinent style", "DigitalKhattIndoPak", false),
            ("qcf_v2", "Mushaf 1440", "Modern Madinah print · beta", "DigitalKhatt", true),
        ]

        let rewayahGroups: [(qari: String, items: [(id: String, label: String)])] = [
            ("ʿĀṣim", [("hafs", "Ḥafṣ ʿan ʿĀṣim"), ("shubah", "Shuʿbah ʿan ʿĀṣim")]),
            ("Nāfiʿ", [("warsh", "Warsh ʿan Nāfiʿ"), ("qalun", "Qālūn ʿan Nāfiʿ")]),
            ("Ibn Kathīr", [("al-bazzi", "Al-Bazzī ʿan Ibn Kathīr"), ("qunbul", "Qunbul ʿan Ibn Kathīr")]),
            ("Abū ʿAmr", [("al-duri-abi-amr", "Al-Dūrī ʿan Abī ʿAmr"), ("al-susi", "Al-Sūsī ʿan Abī ʿAmr")]),
        ]

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: bayaanMS(14)) {
                Button {
                    showingMushafText = false
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: bayaanMS(16), weight: .semibold))
                            .foregroundStyle(state.textColor)
                        Text("Reading")
                            .font(Font.custom("Manrope-SemiBold", size: bayaanMS(15)))
                            .foregroundStyle(state.textColor)
                    }
                    .frame(minHeight: bayaanMS(36))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text("Mushaf text")
                    .font(Font.custom("Manrope-Bold", size: bayaanMS(18)))
                    .foregroundStyle(state.textColor)
                    .padding(.leading, bayaanMS(6))

                // Script section
                VStack(alignment: .leading, spacing: bayaanMS(8)) {
                    sectionHeader("Script")
                    groupedCard {
                        ForEach(Array(scripts.enumerated()), id: \.element.id) { idx, script in
                            let selected = state.mushafRenderer == script.id
                            let hafsOnlyDisabled = script.id == "dk_indopak" && !isHafs
                            if idx > 0 { cardSeparator }
                            Button {
                                guard !hafsOnlyDisabled else { return }
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                state.mushafRenderer = script.id
                                onEmit(["type": "setMushafRenderer", "value": script.id])
                            } label: {
                                HStack(spacing: bayaanMS(12)) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: bayaanMS(8)) {
                                            Text(script.label)
                                                .font(Font.custom("Manrope-SemiBold", size: bayaanMS(15)))
                                                .foregroundStyle(state.textColor)
                                            if script.isBeta {
                                                Text("Beta")
                                                    .font(Font.custom("Manrope-Bold", size: bayaanMS(10)))
                                                    .foregroundStyle(state.textColor.opacity(0.70))
                                                    .padding(.horizontal, bayaanMS(7))
                                                    .padding(.vertical, 2)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: bayaanMS(6), style: .continuous)
                                                            .fill(state.textColor.opacity(0.08))
                                                    )
                                            }
                                        }
                                        Text(hafsOnlyDisabled
                                            ? "Hafs only. This font lacks marks used by \(rewayahShortLabel(state.rewayah))."
                                            : script.subtitle)
                                            .font(Font.custom("Manrope-Regular", size: bayaanMS(12)))
                                            .foregroundStyle(state.helperText)
                                        Text("عَلَّمَهُ ٱلْبَيَانَ")
                                            .font(Font.custom(script.fontName, size: bayaanMS(19)))
                                            .foregroundStyle(state.textColor)
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                            .padding(.top, 2)
                                    }
                                    Image(systemName: "checkmark")
                                        .font(.system(size: bayaanMS(16), weight: .semibold))
                                        .foregroundStyle(state.textColor)
                                        .opacity(selected ? 1 : 0)
                                }
                                .padding(.horizontal, rowInset)
                                .padding(.vertical, bayaanMS(12))
                                .opacity(hafsOnlyDisabled ? 0.42 : 1.0)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(hafsOnlyDisabled)
                        }
                    }
                    if state.mushafRenderer == "dk_indopak" {
                        helperLabel("IndoPak shows Hafs only. Choosing another rewayah switches the font to Madani 1421.")
                    }
                }

                // Rewayah section
                VStack(alignment: .leading, spacing: bayaanMS(8)) {
                    sectionHeader("Rewayah")
                    if state.mushafRenderer == "qcf_v2" {
                        Text("Mushaf 1440’s printed glyphs are Hafs. Other rewayat are shown in Madani 1421.")
                            .font(Font.custom("Manrope-Regular", size: bayaanMS(12)))
                            .foregroundStyle(state.helperText)
                            .padding(.horizontal, rowInset)
                    }

                    if !isHafs {
                        groupedCard {
                            switchRow(
                                title: "Show differences from Hafs",
                                subtitle: "Tints words that read differently from Hafs.",
                                isOn: Binding(
                                    get: { state.showRewayahDiffs },
                                    set: { val in
                                        state.showRewayahDiffs = val
                                        onEmit(["type": "setShowRewayahDiffs", "value": val])
                                    }
                                )
                            )
                        }
                        .padding(.bottom, bayaanMS(4))
                    }

                    groupedCard {
                        ForEach(rewayahGroups, id: \.qari) { group in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(group.qari)
                                    .font(Font.custom("Manrope-SemiBold", size: bayaanMS(11)))
                                    .foregroundStyle(state.mutedText)
                                    .padding(.horizontal, rowInset)
                                    .padding(.top, bayaanMS(12))
                                    .padding(.bottom, bayaanMS(4))

                                ForEach(group.items, id: \.id) { item in
                                    let sel = state.rewayah == item.id
                                    Button {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        state.rewayah = item.id
                                        if item.id != "hafs" && state.mushafRenderer == "dk_indopak" {
                                            state.mushafRenderer = "dk_v2"
                                        }
                                        onEmit(["type": "setRewayah", "value": item.id])
                                    } label: {
                                        HStack {
                                            Text(item.label)
                                                .font(Font.custom("Manrope-SemiBold", size: bayaanMS(15)))
                                                .foregroundStyle(state.textColor)
                                            Spacer()
                                            Image(systemName: "checkmark")
                                                .font(.system(size: bayaanMS(16), weight: .semibold))
                                                .foregroundStyle(state.textColor)
                                                .opacity(sel ? 1 : 0)
                                        }
                                        .padding(.horizontal, rowInset)
                                        .frame(minHeight: bayaanMS(46))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    helperLabel("12 more rewayat are coming once their text is ready.")
                    helperLabel("A rewayah is one transmitted way of reciting the Quran.")
                }
            }
            .padding(.horizontal, pageInset)
            .padding(.bottom, bayaanMS(32))
        }
    }

    // MARK: - Reusable Chrome Helpers (`optionStyles.ts` + `OptionRows.tsx`)

    private var dkFontNameForActiveRenderer: String {
        switch state.mushafRenderer {
        case "dk_indopak": return "DigitalKhattIndoPak"
        case "dk_v1": return "DigitalKhattQuranicV1"
        default: return "DigitalKhatt"
        }
    }

    private func scriptLabel(_ renderer: String) -> String {
        switch renderer {
        case "dk_v1": return "Madani 1405"
        case "dk_indopak": return "IndoPak"
        case "qcf_v2": return "Mushaf 1440"
        default: return "Madani 1421"
        }
    }

    private func rewayahShortLabel(_ id: String) -> String {
        switch id {
        case "shubah": return "Shuʿbah"
        case "warsh": return "Warsh"
        case "qalun": return "Qālūn"
        case "al-bazzi": return "Al-Bazzī"
        case "qunbul": return "Qunbul"
        case "al-duri-abi-amr": return "Al-Dūrī"
        case "al-susi": return "Al-Sūsī"
        default: return "Hafs"
        }
    }

    private func toggleCard(_ card: FoldCard) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeInOut(duration: 0.22)) {
            openCard = (openCard == card) ? nil : card
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(Font.custom("Manrope-SemiBold", size: bayaanMS(12)))
            .foregroundStyle(state.mutedText)
            .padding(.leading, rowInset)
    }

    private func helperLabel(_ text: String) -> some View {
        Text(text)
            .font(Font.custom("Manrope-Regular", size: bayaanMS(12)))
            .foregroundStyle(state.helperText)
            .lineSpacing(3)
            .padding(.horizontal, rowInset)
    }

    @ViewBuilder
    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .fill(state.cardFill)
        )
        .clipShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
    }

    private var cardSeparator: some View {
        Rectangle()
            .fill(state.separatorColor)
            .frame(height: 0.5)
            .padding(.leading, rowInset)
    }

    private func foldHeader(title: String, summary: String, open: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: bayaanMS(12)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Font.custom("Manrope-SemiBold", size: bayaanMS(15)))
                        .foregroundStyle(state.textColor)
                    Text(summary)
                        .font(Font.custom("Manrope-Regular", size: bayaanMS(12)))
                        .foregroundStyle(state.helperText)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: bayaanMS(13), weight: .semibold))
                    .foregroundStyle(state.textColor.opacity(0.40))
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .padding(.horizontal, rowInset)
            .padding(.vertical, bayaanMS(10))
            .frame(minHeight: bayaanMS(56))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func switchRow(
        title: String,
        subtitle: String?,
        isOn: Binding<Bool>,
        disabled: Bool = false
    ) -> some View {
        HStack(spacing: bayaanMS(12)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Font.custom("Manrope-SemiBold", size: bayaanMS(15)))
                    .foregroundStyle(state.textColor)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Font.custom("Manrope-Regular", size: bayaanMS(12)))
                        .foregroundStyle(state.helperText)
                        .lineSpacing(2)
                }
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .disabled(disabled)
        }
        .padding(.horizontal, rowInset)
        .padding(.vertical, bayaanMS(10))
        .frame(minHeight: bayaanMS(56))
        .opacity(disabled ? 0.42 : 1.0)
    }

    @ViewBuilder
    private func pictureTile<Art: View>(
        label: String,
        selected: Bool,
        @ViewBuilder art: () -> Art,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: bayaanMS(6)) {
                ZStack {
                    RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                        .fill(state.bgColor.opacity(0.92))
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                .fill(state.textColor.opacity(0.04))
                        )
                        .overlay(art().clipped())
                        .clipShape(RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                                .stroke(state.textColor.opacity(0.16), lineWidth: 0.5)
                        )
                        .padding(bayaanMS(3))
                }
                .aspectRatio(1.3, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: bayaanMS(20), style: .continuous)
                        .stroke(selected ? state.textColor : Color.clear, lineWidth: 3)
                )

                Text(label)
                    .font(Font.custom(selected ? "Manrope-SemiBold" : "Manrope-Medium", size: bayaanMS(12)))
                    .foregroundStyle(selected ? state.textColor : state.mutedText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Animated Tile Illustrations (1:1 Match to `TileArt.tsx`)

@available(iOS 16.0, *)
private struct BayaanTileArt: View {
    enum Kind { case mushaf, list, single, book, scroll, pages, continuous }
    let kind: Kind
    let selected: Bool
    let textColor: Color
    let pageColor: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                switch kind {
                case .mushaf:
                    mushafArt(phase: t.truncatingRemainder(dividingBy: 1.6) / 1.6)
                case .single, .pages:
                    swipeArt(phase: t.truncatingRemainder(dividingBy: 2.6) / 2.6)
                case .book:
                    bookArt(phase: t.truncatingRemainder(dividingBy: 2.6) / 2.6)
                case .scroll:
                    scrollArt(phase: t.truncatingRemainder(dividingBy: 5.0) / 5.0)
                case .list, .continuous:
                    listArt(phase: t.truncatingRemainder(dividingBy: 5.0) / 5.0, continuous: kind == .continuous)
                }
            }
            .opacity(selected ? 1.0 : 0.55)
        }
        .allowsHitTesting(false)
    }

    private var lineColor: Color { textColor.opacity(0.38) }
    private var faintColor: Color { textColor.opacity(0.16) }

    private func mushafArt(phase: Double) -> some View {
        VStack(spacing: 4) {
            Capsule()
                .stroke(lineColor, lineWidth: 1)
                .frame(width: 24, height: 5)
            ForEach(0..<4, id: \.self) { row in
                ZStack(alignment: .trailing) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(lineColor)
                        .frame(width: row == 3 ? 20 : 32, height: 3)
                    let shift = CGFloat(((phase + Double(row) * 0.22).truncatingRemainder(dividingBy: 1.0)) * 32 - 16)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(textColor.opacity(0.35))
                        .frame(width: 10, height: 3)
                        .offset(x: -shift)
                }
                .clipped()
            }
        }
        .padding(6)
        .frame(width: 46, height: 52)
        .background(RoundedRectangle(cornerRadius: 5).fill(pageColor))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(lineColor, lineWidth: 1))
    }

    private func swipeArt(phase: Double) -> some View {
        let move: Double = phase < 0.4 ? 0 : (phase < 0.75 ? smoothstep((phase - 0.4) / 0.35) : 1)
        let step: CGFloat = 44
        return HStack(spacing: 8) {
            ForEach(0..<5, id: \.self) { _ in
                VStack(alignment: .trailing, spacing: 4) {
                    ForEach(0..<4, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(lineColor)
                            .frame(width: i == 3 ? 14 : 24, height: 2.5)
                    }
                }
                .padding(5)
                .frame(width: 36, height: 46)
                .background(RoundedRectangle(cornerRadius: 4).fill(pageColor))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(lineColor, lineWidth: 1))
            }
        }
        .offset(x: CGFloat(move) * step - step)
    }

    private func bookArt(phase: Double) -> some View {
        let turn: Double = phase < 0.35 ? 0 : (phase < 0.8 ? smoothstep((phase - 0.35) / 0.45) : 1)
        return ZStack {
            HStack(spacing: 0) {
                bookHalf(isLeft: true)
                bookHalf(isLeft: false)
            }
            bookHalf(isLeft: true)
                .offset(x: -15)
                .rotation3DEffect(.degrees(turn * 180), axis: (x: 0, y: 1, z: 0), anchor: .trailing, perspective: 0.45)
                .offset(x: 0)
        }
    }

    private func bookHalf(isLeft: Bool) -> some View {
        VStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(lineColor)
                    .frame(width: i == 2 ? 12 : 18, height: 2.5)
            }
        }
        .frame(width: 30, height: 44)
        .background(
            ZStack(alignment: isLeft ? .trailing : .leading) {
                pageColor
                faintColor.frame(width: 4)
            }
        )
        .overlay(Rectangle().stroke(lineColor, lineWidth: 0.8))
    }

    private func scrollArt(phase: Double) -> some View {
        let step: CGFloat = 30
        return VStack(spacing: 4) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .trailing, spacing: 3) {
                    RoundedRectangle(cornerRadius: 1.5).fill(lineColor).frame(width: 32, height: 2.5)
                    RoundedRectangle(cornerRadius: 1.5).fill(lineColor).frame(width: 20, height: 2.5)
                }
                .padding(5)
                .frame(width: 44, height: 26)
                .background(RoundedRectangle(cornerRadius: 4).fill(pageColor))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(lineColor, lineWidth: 1))
            }
        }
        .offset(y: -CGFloat(phase) * (step * 3) + step)
    }

    private func listArt(phase: Double, continuous: Bool) -> some View {
        let blockH: CGFloat = continuous ? 36 : 44
        return VStack(spacing: 4) {
            ForEach(0..<6, id: \.self) { idx in
                VStack(alignment: .trailing, spacing: 3) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(lineColor)
                        .frame(width: idx % 2 == 0 ? 28 : 22, height: 4)
                    HStack {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(faintColor)
                            .frame(width: 30, height: 2.5)
                        Spacer(minLength: 0)
                    }
                    if !continuous {
                        Rectangle().fill(faintColor).frame(height: 0.5).padding(.top, 2)
                    }
                }
                .frame(width: 34)
            }
        }
        .offset(y: -CGFloat(phase) * blockH + 18)
        .frame(width: 46, height: 52)
        .background(RoundedRectangle(cornerRadius: 5).fill(pageColor))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(lineColor, lineWidth: 1))
    }

    private func smoothstep(_ x: Double) -> Double {
        let c = min(max(x, 0), 1)
        return c * c * (3 - 2 * c)
    }
}
