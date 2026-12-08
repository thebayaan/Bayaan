import Foundation
import SwiftUI
import UIKit

// MARK: - Payload & Route Models (1:1 Match to VerseActionsSheet.tsx)

struct BayaanVerseActionsPayload {
    let surahNumber: Int
    let ayahNumber: Int
    let verseKey: String
    let verseKeys: [String]
    let surahName: String
    let verseRefText: String
    let rewayah: String
    let initialScreen: String?
    let initialWordKey: String?
    let wordStudyOnly: Bool
    let isBookmarked: Bool
    let highlightColor: String?
    let existingNote: String
    let hasSimilarVerses: Bool
    let hasSharedPhrases: Bool
    let theme: BayaanNativeSheetTheme
}

@available(iOS 16.0, *)
enum BayaanVerseActionScreen: Equatable {
    case translation
    case tafseer
    case theme
    case wbw
    case wordStudy(initialWordKey: String?)
    case rootSearch(root: String, lemma: String?)
    case similarVerses
    case sharedPhrases
    case highlight
    case note
    case share

    var title: String {
        switch self {
        case .translation: return "Translation"
        case .tafseer: return "Tafseer"
        case .theme: return "Theme"
        case .wbw: return "Word by Word"
        case .wordStudy: return "Word Study"
        case .rootSearch: return "Root search"
        case .similarVerses: return "Similar Verses"
        case .sharedPhrases: return "Shared Phrases"
        case .highlight: return "Highlight"
        case .note: return "Add Note"
        case .share: return "Share"
        }
    }

    var needsFullHeight: Bool {
        switch self {
        case .highlight, .share:
            return false
        default:
            return true
        }
    }
}

// MARK: - Pure Native UIKit Sheet Host (1:1 Match to NativeSheetHost.ios.tsx + VerseActionsSheet.tsx)

@MainActor
final class BayaanVerseActionsHost: NSObject, UIAdaptivePresentationControllerDelegate {
    static let shared = BayaanVerseActionsHost()

    var onActionEvent: (([String: Any]) -> Void)?

    private weak var presentedHostingVC: UIViewController?
    private var activePayload: BayaanVerseActionsPayload?
    private var currentFittedHeight: CGFloat = 680
    private var currentIsLarge: Bool = false

    private override init() {
        super.init()
    }

    func present(raw: [String: Any]) {
        guard #available(iOS 16.0, *) else { return }
        BayaanFontRegistry.ensureRegistered()

        let verseKey = (raw["verseKey"] as? String) ?? "1:1"
        let parts = verseKey.split(separator: ":")
        let parsedS = parts.count == 2 ? (Int(parts[0]) ?? 1) : 1
        let parsedA = parts.count == 2 ? (Int(parts[1]) ?? 1) : 1
        let surahNumber = (raw["surahNumber"] as? Int) ?? parsedS
        let ayahNumber = (raw["ayahNumber"] as? Int) ?? parsedA
        let verseKeys = (raw["verseKeys"] as? [String]).flatMap { $0.isEmpty ? nil : $0 } ?? [verseKey]
        let rewayah = (raw["rewayah"] as? String) ?? "hafs"
        let surahName = (raw["surahName"] as? String) ?? BayaanStudyDatabaseHost.shared.surahNameEnglish(surahNumber)
        let verseRefText = (raw["verseRefText"] as? String) ?? (
            verseKeys.count > 1 ? "\(verseKeys.first ?? verseKey)-\(verseKeys.last?.split(separator: ":").last ?? "")" : verseKey
        )
        let initialScreen = raw["initialScreen"] as? String
        let initialWordKey = raw["initialWordKey"] as? String
        let wordStudyOnly = (raw["wordStudyOnly"] as? Bool) ?? false
        let isBookmarked = (raw["isBookmarked"] as? Bool) ?? false
        let highlightColor = (raw["highlightColor"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let existingNote = (raw["existingNote"] as? String) ?? ""

        let isDarkMode = (raw["isDarkMode"] as? Bool) ?? false
        let textUIColor = BayaanColorParser.parse(raw["textColor"] as? String)
            ?? (isDarkMode ? .white : UIColor(red: 6/255, green: 21/255, blue: 28/255, alpha: 1))
        let secondaryUIColor = BayaanColorParser.parse(raw["textSecondary"] as? String)
            ?? (isDarkMode ? UIColor(white: 0.69, alpha: 1) : UIColor(red: 5/255, green: 44/255, blue: 57/255, alpha: 1))
        let tertiaryUIColor = BayaanColorParser.parse(raw["textTertiary"] as? String)
            ?? (isDarkMode ? UIColor(white: 0.53, alpha: 1) : UIColor(red: 72/255, green: 100/255, blue: 107/255, alpha: 1))
        let borderUIColor = BayaanColorParser.parse(raw["borderColor"] as? String)
            ?? (isDarkMode ? UIColor(red: 51/255, green: 47/255, blue: 56/255, alpha: 1) : UIColor(white: 0.64, alpha: 1))
        let bgUIColor = BayaanColorParser.parse(raw["backgroundColor"] as? String)
            ?? (isDarkMode ? UIColor(red: 5/255, green: 11/255, blue: 16/255, alpha: 1) : UIColor(red: 244/255, green: 243/255, blue: 236/255, alpha: 1))
        let cardUIColor = BayaanColorParser.parse(raw["cardColor"] as? String)
            ?? (isDarkMode ? UIColor(red: 5/255, green: 11/255, blue: 16/255, alpha: 1) : UIColor(red: 220/255, green: 222/255, blue: 218/255, alpha: 1))
        let accentUIColor = BayaanColorParser.parse(raw["accentColor"] as? String) ?? .systemBlue
        let script = raw["script"] as? String
        let arabicFontSize = CGFloat((raw["arabicFontSize"] as? Double) ?? 26.0)
        let wbwTrans = (raw["wbwShowTranslation"] as? Bool) ?? true
        let wbwTranslit = (raw["wbwShowTransliteration"] as? Bool) ?? false
        let translationId = (raw["selectedTranslationId"] as? String) ?? "saheeh"

        let theme = BayaanNativeSheetTheme(
            isDarkMode: isDarkMode,
            textColor: Color(textUIColor),
            textSecondary: Color(secondaryUIColor),
            textTertiary: Color(tertiaryUIColor),
            borderColor: Color(borderUIColor),
            backgroundColor: Color(bgUIColor),
            cardColor: Color(cardUIColor),
            accentColor: Color(accentUIColor),
            textUIColor: textUIColor,
            backgroundUIColor: bgUIColor,
            accentUIColor: accentUIColor,
            dkFontName: BayaanRewayahLabels.dkFontPostScriptName(for: script),
            arabicFontSize: arabicFontSize,
            rewayah: rewayah,
            wbwShowTranslation: wbwTrans,
            wbwShowTransliteration: wbwTranslit,
            selectedTranslationId: translationId
        )

        let isRange = verseKeys.count > 1
        let hasSimilarVerses: Bool
        let hasSharedPhrases: Bool
        if !isRange && !wordStudyOnly {
            let studyHost = BayaanStudyDatabaseHost.shared
            hasSimilarVerses = studyHost.hasSimilarVerses(verseKey: verseKey)
            hasSharedPhrases = studyHost.hasSharedPhrases(verseKey: verseKey)
        } else {
            hasSimilarVerses = false
            hasSharedPhrases = false
        }

        let payload = BayaanVerseActionsPayload(
            surahNumber: surahNumber,
            ayahNumber: ayahNumber,
            verseKey: verseKey,
            verseKeys: verseKeys,
            surahName: surahName,
            verseRefText: verseRefText,
            rewayah: rewayah,
            initialScreen: initialScreen,
            initialWordKey: initialWordKey,
            wordStudyOnly: wordStudyOnly,
            isBookmarked: isBookmarked,
            highlightColor: highlightColor,
            existingNote: existingNote,
            hasSimilarVerses: hasSimilarVerses,
            hasSharedPhrases: hasSharedPhrases,
            theme: theme
        )
        self.activePayload = payload

        if let existing = presentedHostingVC, existing.presentingViewController != nil {
            existing.dismiss(animated: false) { [weak self] in
                self?.presentFresh(payload: payload)
            }
        } else {
            presentFresh(payload: payload)
        }
    }

    func dismiss() {
        guard let vc = presentedHostingVC else { return }
        presentedHostingVC = nil
        vc.dismiss(animated: true)
    }

    @available(iOS 16.0, *)
    private func presentFresh(payload: BayaanVerseActionsPayload) {
        guard let presenter = Self.topViewController() else { return }

        let rootView = BayaanVerseActionsRootView(
            payload: payload,
            onRequestDetent: { [weak self] expandLarge in
                self?.updateDetent(large: expandLarge)
            },
            onFittedHeightChange: { [weak self] measuredHeight in
                self?.updateFittedHeight(measuredHeight)
            },
            onEmitAction: { [weak self] action in
                self?.onActionEvent?(action)
            },
            onDismissSheet: { [weak self] notifyDismiss in
                guard let self else { return }
                let vc = self.presentedHostingVC
                self.presentedHostingVC = nil
                vc?.dismiss(animated: true) {
                    if notifyDismiss {
                        self.onActionEvent?(["type": "dismissed"])
                    }
                }
            }
        )

        let hosting = UIHostingController(rootView: rootView)
        hosting.overrideUserInterfaceStyle = payload.theme.isDarkMode ? .dark : .light
        // Transparent hosting background — NO NavigationStack / UINavigationBar!
        // Matches Osman's NativeSheetHost.ios.tsx so iOS 26 renders ONE consistent
        // native Liquid Glass sheet surface across both menu and every sub-screen!
        hosting.view.backgroundColor = .clear

        // Pre-compute exact initial fitted height matching RN's `fitNativeSheet` so the
        // entire menu (including Share) is visible immediately on frame 1 without dragging.
        let isRange = payload.verseKeys.count > 1
        let exploreRows = isRange ? 2 : (5 + (payload.hasSimilarVerses ? 1 : 0) + (payload.hasSharedPhrases ? 1 : 0))
        let totalRows = 2 + 3 + exploreRows + 2
        let rowHeight = bayaanMS(12) * 2 + bayaanMS(18) + 2
        let estimatedHeight = 18 + bayaanMS(60) + CGFloat(totalRows) * rowHeight + CGFloat(3) * bayaanMS(12) + bayaanMS(16)
        self.currentFittedHeight = ceil(estimatedHeight)
        let startsLarge = payload.wordStudyOnly || payload.initialScreen == "words" || payload.initialScreen == "share"
        self.currentIsLarge = startsLarge

        if UIDevice.current.userInterfaceIdiom == .pad {
            hosting.modalPresentationStyle = .formSheet
            hosting.preferredContentSize = CGSize(width: 560, height: 740)
        } else {
            hosting.modalPresentationStyle = .pageSheet
            if let sheet = hosting.sheetPresentationController {
                let fittedId = UISheetPresentationController.Detent.Identifier("fitted")
                let fittedDetent = UISheetPresentationController.Detent.custom(identifier: fittedId) { [weak self] ctx in
                    let target = self?.currentFittedHeight ?? 680
                    return min(ceil(target), ctx.maximumDetentValue)
                }
                sheet.detents = startsLarge ? [.large()] : [fittedDetent]
                sheet.selectedDetentIdentifier = startsLarge ? .large : fittedId
                sheet.prefersGrabberVisible = true
                sheet.prefersScrollingExpandsWhenScrolledToEdge = true
                sheet.preferredCornerRadius = 28
            }
        }
        hosting.presentationController?.delegate = self
        self.presentedHostingVC = hosting
        presenter.present(hosting, animated: true)
    }

    private func updateDetent(large: Bool) {
        currentIsLarge = large
        guard UIDevice.current.userInterfaceIdiom != .pad,
              let sheet = presentedHostingVC?.sheetPresentationController
        else { return }
        let fittedId = UISheetPresentationController.Detent.Identifier("fitted")
        let fittedDetent = UISheetPresentationController.Detent.custom(identifier: fittedId) { [weak self] ctx in
            let target = self?.currentFittedHeight ?? 680
            return min(ceil(target), ctx.maximumDetentValue)
        }
        sheet.animateChanges {
            if large {
                sheet.detents = [.large()]
                sheet.selectedDetentIdentifier = .large
            } else {
                sheet.detents = [fittedDetent]
                sheet.selectedDetentIdentifier = fittedId
            }
        }
    }

    private func updateFittedHeight(_ height: CGFloat) {
        guard height.isFinite, height > 80 else { return }
        let next = ceil(height)
        guard abs(next - currentFittedHeight) >= 2 else { return }
        currentFittedHeight = next
        guard !currentIsLarge,
              UIDevice.current.userInterfaceIdiom != .pad,
              let sheet = presentedHostingVC?.sheetPresentationController
        else { return }
        sheet.animateChanges {
            sheet.invalidateDetents()
        }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        presentedHostingVC = nil
        BayaanWordAudioPlayer.shared.stop()
        onActionEvent?(["type": "dismissed"])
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

// MARK: - 1:1 Pure SwiftUI VerseActionsSheet (NO UINavigationBar, Exact RN Back Row & Grouped Cards)

@available(iOS 16.0, *)
private struct BayaanFittedHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

@available(iOS 16.0, *)
private struct BayaanVerseActionsRootView: View {
    let payload: BayaanVerseActionsPayload
    let onRequestDetent: (Bool) -> Void
    let onFittedHeightChange: (CGFloat) -> Void
    let onEmitAction: ([String: Any]) -> Void
    let onDismissSheet: (Bool) -> Void

    @State private var activeScreen: BayaanVerseActionScreen?
    @State private var wordStudyFromWbw: Bool = false
    @State private var lastWordKey: String?
    @State private var isBookmarked: Bool
    @State private var highlightColor: String?
    @State private var noteText: String

    init(
        payload: BayaanVerseActionsPayload,
        onRequestDetent: @escaping (Bool) -> Void,
        onFittedHeightChange: @escaping (CGFloat) -> Void,
        onEmitAction: @escaping ([String: Any]) -> Void,
        onDismissSheet: @escaping (Bool) -> Void
    ) {
        self.payload = payload
        self.onRequestDetent = onRequestDetent
        self.onFittedHeightChange = onFittedHeightChange
        self.onEmitAction = onEmitAction
        self.onDismissSheet = onDismissSheet
        let initial: BayaanVerseActionScreen? = (payload.wordStudyOnly || payload.initialScreen == "words")
            ? .wordStudy(initialWordKey: payload.initialWordKey)
            : (payload.initialScreen == "share" ? .share : nil)
        _activeScreen = State(initialValue: initial)
        _lastWordKey = State(initialValue: payload.initialWordKey)
        _isBookmarked = State(initialValue: payload.isBookmarked)
        _highlightColor = State(initialValue: payload.highlightColor)
        _noteText = State(initialValue: payload.existingNote)
    }

    private var theme: BayaanNativeSheetTheme { payload.theme }
    private var isRange: Bool { payload.verseKeys.count > 1 }
    private var hasSimilarVerses: Bool { payload.hasSimilarVerses }
    private var hasSharedPhrases: Bool { payload.hasSharedPhrases }
    private var isFittedScreen: Bool {
        guard let screen = activeScreen else { return !payload.wordStudyOnly }
        return !screen.needsFullHeight
    }

    var body: some View {
        VStack(spacing: 0) {
            if let screen = activeScreen {
                // Exact RN `backRowContainer` (`VerseActionsSheet.tsx` lines 1065–1122)
                HStack {
                    Button {
                        handleBack()
                    } label: {
                        HStack(spacing: bayaanMS(4)) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: bayaanMS(14), weight: .semibold))
                                .foregroundStyle(theme.textColor)
                            Text(screen.title)
                                .font(theme.manropeSemiBold(13))
                                .foregroundStyle(theme.textColor)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if screen == .translation || screen == .tafseer {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onEmitAction(["type": "openTranslationsSettings"])
                            onDismissSheet(true)
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: bayaanMS(15), weight: .regular))
                                .foregroundStyle(theme.textColor.opacity(0.5))
                                .padding(4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, bayaanMS(10))

                if screen.needsFullHeight {
                    // Full-height sub-screen fills remaining space
                    screenContent(for: screen)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    // Fitted sub-screen (Highlight, Share) measures its own natural height
                    ScrollView(.vertical, showsIndicators: false) {
                        screenContent(for: screen)
                            .padding(.bottom, bayaanMS(12))
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: BayaanFittedHeightKey.self,
                                        // 18 top + ~34 back row + content height
                                        value: 18 + 38 + geo.size.height
                                    )
                                }
                            )
                    }
                }
            } else if !payload.wordStudyOnly {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        // Exact RN Header (`styles.header`)
                        VStack(spacing: bayaanMS(2)) {
                            Text(payload.surahName)
                                .font(theme.manropeBold(18))
                                .foregroundStyle(theme.textColor)
                                .multilineTextAlignment(.center)
                            Text(payload.verseRefText)
                                .font(theme.manropeMedium(13))
                                .foregroundStyle(theme.textTertiary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, bayaanMS(4))
                        .padding(.bottom, bayaanMS(14))

                        menuCards
                    }
                    .padding(.bottom, bayaanMS(12))
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: BayaanFittedHeightKey.self,
                                // 18 top padding + full header & cards height
                                value: 18 + geo.size.height
                            )
                        }
                    )
                }
            }
        }
        // Exact RN `NATIVE_BODY_TOP = 18` + `container.paddingHorizontal = moderateScale(20)`
        .padding(.top, 18)
        .padding(.horizontal, bayaanMS(20))
        .onPreferenceChange(BayaanFittedHeightKey.self) { measured in
            if isFittedScreen && measured > 80 {
                onFittedHeightChange(measured)
            }
        }
        .onChange(of: activeScreen) { next in
            onRequestDetent(next?.needsFullHeight ?? false)
        }
    }

    // MARK: - Root Action Menu (Exact 1:1 `VerseActionsSheet.tsx` lines 1268–1555)

    @ViewBuilder
    private var menuCards: some View {
        VStack(spacing: bayaanMS(12)) {
                // LISTEN CARD
                groupedCard {
                    actionRow(
                        title: isRange ? "Play Selection" : "Play from Here",
                        icon: {
                            Image(systemName: "play.fill")
                                .font(.system(size: bayaanMS(15)))
                                .foregroundStyle(theme.textColor)
                        }
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onEmitAction([
                            "type": "playSelection",
                            "loop": false,
                            "verseKey": payload.verseKey,
                            "verseKeys": payload.verseKeys,
                        ])
                        onDismissSheet(true)
                    }
                    cardDivider
                    actionRow(
                        title: "Repeat",
                        icon: {
                            Image(systemName: "repeat")
                                .font(.system(size: bayaanMS(16), weight: .medium))
                                .foregroundStyle(theme.textColor)
                        }
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onEmitAction([
                            "type": "playSelection",
                            "loop": true,
                            "verseKey": payload.verseKey,
                            "verseKeys": payload.verseKeys,
                        ])
                        onDismissSheet(true)
                    }
                }

                // STUDY / ANNOTATIONS CARD
                groupedCard {
                    actionRow(
                        title: isBookmarked ? "Remove Bookmark" : "Bookmark",
                        icon: {
                            Image(systemName: isBookmarked ? "minus.circle" : "bookmark")
                                .font(.system(size: bayaanMS(16), weight: .regular))
                                .foregroundStyle(theme.textColor)
                        }
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        isBookmarked.toggle()
                        let vks = payload.verseKeys
                        let bm = isBookmarked
                        let rew = payload.rewayah
                        DispatchQueue.global(qos: .userInitiated).async {
                            BayaanAnnotationsStore.shared.setBookmarks(verseKeys: vks, bookmarked: bm, rewayahId: rew)
                        }
                        onEmitAction([
                            "type": "toggleBookmark",
                            "verseKey": payload.verseKey,
                            "verseKeys": payload.verseKeys,
                            "bookmarked": isBookmarked,
                        ])
                        onDismissSheet(true)
                    }
                    cardDivider
                    actionRow(
                        title: highlightColor != nil ? "Remove Highlight" : "Highlight",
                        icon: {
                            if highlightColor != nil {
                                Image(systemName: "minus.circle")
                                    .font(.system(size: bayaanMS(16), weight: .regular))
                                    .foregroundStyle(theme.textColor)
                            } else {
                                BayaanIcons.Highlight(size: bayaanMS(18), color: theme.textColor)
                            }
                        }
                    ) {
                        if highlightColor != nil {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            highlightColor = nil
                            let vks = payload.verseKeys
                            let rew = payload.rewayah
                            DispatchQueue.global(qos: .userInitiated).async {
                                BayaanAnnotationsStore.shared.setHighlights(verseKeys: vks, color: nil, rewayahId: rew)
                            }
                            onEmitAction([
                                "type": "setHighlight",
                                "verseKey": payload.verseKey,
                                "verseKeys": payload.verseKeys,
                                "color": "",
                            ])
                            onDismissSheet(true)
                        } else {
                            transitionTo(.highlight)
                        }
                    }
                    cardDivider
                    actionRow(
                        title: "Add Note",
                        icon: {
                            BayaanIcons.PageQuill(size: bayaanMS(18), color: theme.textColor)
                        }
                    ) {
                        transitionTo(.note)
                    }
                }

                // EXPLORE CARD
                groupedCard {
                    actionRow(
                        title: "Translation",
                        icon: {
                            Image(systemName: "translate")
                                .font(.system(size: bayaanMS(16), weight: .regular))
                                .foregroundStyle(theme.textColor)
                        }
                    ) {
                        transitionTo(.translation)
                    }
                    if !isRange {
                        cardDivider
                        actionRow(
                            title: "Tafseer",
                            icon: {
                                BayaanIcons.StackedVolumes(size: bayaanMS(18), color: theme.textColor)
                            }
                        ) {
                            transitionTo(.tafseer)
                        }
                        cardDivider
                        actionRow(
                            title: "Theme",
                            icon: {
                                BayaanIcons.GroupedLines(size: bayaanMS(18), color: theme.textColor)
                            }
                        ) {
                            transitionTo(.theme)
                        }
                        cardDivider
                        actionRow(
                            title: "Word by Word",
                            icon: {
                                BayaanIcons.Breakdown(size: bayaanMS(18), color: theme.textColor)
                            }
                        ) {
                            transitionTo(.wbw)
                        }
                    }
                    cardDivider
                    actionRow(
                        title: "Word Study",
                        icon: {
                            Image(systemName: "list.bullet.indent")
                                .font(.system(size: bayaanMS(16), weight: .regular))
                                .foregroundStyle(theme.textColor)
                        }
                    ) {
                        wordStudyFromWbw = false
                        lastWordKey = nil
                        transitionTo(.wordStudy(initialWordKey: nil))
                    }
                    if !isRange && hasSimilarVerses {
                        cardDivider
                        actionRow(
                            title: "Similar Verses",
                            icon: {
                                BayaanIcons.MirrorWaves(size: bayaanMS(18), color: theme.textColor)
                            }
                        ) {
                            transitionTo(.similarVerses)
                        }
                    }
                    if !isRange && hasSharedPhrases {
                        cardDivider
                        actionRow(
                            title: "Shared Phrases",
                            icon: {
                                Image(systemName: "link")
                                    .font(.system(size: bayaanMS(16), weight: .regular))
                                    .foregroundStyle(theme.textColor)
                            }
                        ) {
                            transitionTo(.sharedPhrases)
                        }
                    }
                }

                // SHARE CARD
                groupedCard {
                    actionRow(
                        title: "Copy",
                        icon: {
                            BayaanIcons.Copy(size: bayaanMS(18), color: theme.textColor)
                        }
                    ) {
                        copySelectionToClipboard()
                    }
                    cardDivider
                    actionRow(
                        title: "Share",
                        icon: {
                            BayaanIcons.Share(size: bayaanMS(18), color: theme.textColor)
                        }
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        transitionTo(.share)
                    }
                }
            }
    }

    // MARK: - Sub-Screen Router

    @ViewBuilder
    private func screenContent(for screen: BayaanVerseActionScreen) -> some View {
        switch screen {
        case .translation:
            BayaanTranslationView(
                surah: payload.surahNumber,
                ayah: payload.ayahNumber,
                rangeVerseKeys: payload.verseKeys,
                theme: theme
            )
        case .tafseer:
            BayaanTafseerView(
                surah: payload.surahNumber,
                ayah: payload.ayahNumber,
                theme: theme,
                onOpenSettings: {
                    onEmitAction(["type": "openTranslationsSettings"])
                    onDismissSheet(true)
                }
            )
        case .theme:
            BayaanThemeView(
                surah: payload.surahNumber,
                ayah: payload.ayahNumber,
                theme: theme
            )
        case .wbw:
            BayaanWBWView(
                surah: payload.surahNumber,
                ayah: payload.ayahNumber,
                theme: theme,
                onOpenWordStudy: { vk, pos in
                    wordStudyFromWbw = true
                    lastWordKey = "\(vk):\(pos)"
                    transitionTo(.wordStudy(initialWordKey: "\(vk):\(pos)"))
                }
            )
        case .wordStudy(let initKey):
            BayaanWordStudyView(
                verseKeys: payload.verseKeys,
                initialWordKey: initKey ?? lastWordKey,
                theme: theme,
                onOpenRootSearch: { root, lemma in
                    transitionTo(.rootSearch(root: root, lemma: lemma))
                },
                onJumpToVerse: { vk, page, positions in
                    jumpToVerse(verseKey: vk, page: page, flashPositions: positions)
                }
            )
        case .rootSearch(let root, let lemma):
            BayaanRootSearchView(
                rootText: root,
                initialLemma: lemma,
                theme: theme,
                onSelectVerse: { vk, page, positions in
                    jumpToVerse(verseKey: vk, page: page, flashPositions: positions)
                }
            )
        case .similarVerses:
            BayaanSimilarVersesView(
                verseKey: payload.verseKey,
                mode: "similar",
                theme: theme,
                onOpenVerse: { vk, page in
                    jumpToVerse(verseKey: vk, page: page, flashPositions: [])
                }
            )
        case .sharedPhrases:
            BayaanSimilarVersesView(
                verseKey: payload.verseKey,
                mode: "phrases",
                theme: theme,
                onOpenVerse: { vk, page in
                    jumpToVerse(verseKey: vk, page: page, flashPositions: [])
                }
            )
        case .highlight:
            let ar = payload.verseKeys
                .map { BayaanStudyDatabaseHost.shared.getVerseArabicText(verseKey: $0, rewayah: payload.rewayah) }
                .joined(separator: " ")
            BayaanHighlightPickerView(
                arabicPreview: ar,
                currentColor: highlightColor,
                theme: theme,
                onPickColor: { picked in
                    highlightColor = picked
                    let vks = payload.verseKeys
                    let rew = payload.rewayah
                    DispatchQueue.global(qos: .userInitiated).async {
                        BayaanAnnotationsStore.shared.setHighlights(verseKeys: vks, color: picked, rewayahId: rew)
                    }
                    onEmitAction([
                        "type": "setHighlight",
                        "verseKey": payload.verseKey,
                        "verseKeys": payload.verseKeys,
                        "color": picked ?? "",
                    ])
                    onDismissSheet(true)
                }
            )
        case .note:
            let ar = payload.verseKeys
                .map { BayaanStudyDatabaseHost.shared.getVerseArabicText(verseKey: $0, rewayah: payload.rewayah) }
                .joined(separator: " ")
            BayaanNoteEditorView(
                arabicPreview: ar,
                isRange: isRange,
                initialText: noteText,
                theme: theme,
                onSave: { text in
                    noteText = text
                    let vk = payload.verseKey
                    let vks = payload.verseKeys
                    let rew = payload.rewayah
                    DispatchQueue.global(qos: .userInitiated).async {
                        BayaanAnnotationsStore.shared.saveNote(verseKey: vk, verseKeys: vks, content: text, rewayahId: rew)
                    }
                    onEmitAction([
                        "type": "saveNote",
                        "verseKey": payload.verseKey,
                        "verseKeys": payload.verseKeys,
                        "content": text,
                    ])
                    onDismissSheet(true)
                }
            )
        case .share:
            let host = BayaanStudyDatabaseHost.shared
            let ar = payload.verseKeys.map { host.getVerseArabicText(verseKey: $0, rewayah: payload.rewayah) }.joined(separator: " ")
            let tr = payload.verseKeys.map { host.getTranslation(verseKey: $0, editionId: theme.selectedTranslationId).text }.joined(separator: " ")
            BayaanRichShareVerseView(
                surahNumber: payload.surahNumber,
                ayahNumber: payload.ayahNumber,
                verseKeys: payload.verseKeys,
                surahName: payload.surahName,
                verseRefLabel: payload.verseRefText,
                arabicText: ar,
                translationText: tr,
                theme: theme,
                onDone: { onDismissSheet(true) }
            )
        }
    }

    // MARK: - Helpers

    private func transitionTo(_ next: BayaanVerseActionScreen?) {
        withAnimation(.easeInOut(duration: 0.20)) {
            activeScreen = next
        }
    }

    private func handleBack() {
        switch activeScreen {
        case .rootSearch:
            transitionTo(.wordStudy(initialWordKey: lastWordKey))
        case .wordStudy where wordStudyFromWbw:
            wordStudyFromWbw = false
            transitionTo(.wbw)
        case .wordStudy where payload.wordStudyOnly:
            onDismissSheet(true)
        default:
            transitionTo(nil)
        }
    }

    /// Exact `VerseActionsSheet.tsx` `styles.card`:
    /// `borderRadius: GROUPED_CARD_RADIUS (24)`, continuous, `groupedCardFill`
    @ViewBuilder
    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: bayaanMS(24), style: .continuous)
                .fill(theme.groupedCardFill)
        )
        .clipShape(RoundedRectangle(cornerRadius: bayaanMS(24), style: .continuous))
    }

    /// Exact `VerseActionsSheet.tsx` `styles.divider`:
    /// `height: hairlineWidth, backgroundColor: groupedSeparatorColor(theme), marginHorizontal: 16`
    private var cardDivider: some View {
        Rectangle()
            .fill(theme.groupedSeparator)
            .frame(height: 0.5)
            .padding(.horizontal, bayaanMS(16))
    }

    /// Exact `VerseActionsSheet.tsx` `styles.option` + `styles.optionText`
    @ViewBuilder
    private func actionRow<Icon: View>(
        title: String,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: bayaanMS(10)) {
                icon()
                    .frame(width: bayaanMS(20), height: bayaanMS(18), alignment: .center)
                Text(title)
                    .font(theme.manropeSemiBold(14))
                    .foregroundStyle(theme.textColor)
                Spacer()
            }
            .padding(.vertical, bayaanMS(12))
            .padding(.horizontal, bayaanMS(16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func copySelectionToClipboard() {
        let host = BayaanStudyDatabaseHost.shared
        let ar = payload.verseKeys.map { host.getVerseArabicText(verseKey: $0, rewayah: payload.rewayah) }.joined(separator: " ")
        let tr = payload.verseKeys.map { host.getTranslation(verseKey: $0, editionId: theme.selectedTranslationId).text }.joined(separator: " ")
        var lines: [String] = []
        if !ar.isEmpty { lines.append(ar) }
        if !tr.isEmpty { lines.append(tr) }
        lines.append("— Quran \(payload.verseRefText)")
        UIPasteboard.general.string = lines.joined(separator: "\n\n")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onDismissSheet(true)
    }

    private func jumpToVerse(verseKey: String, page: Int, flashPositions: [Int]) {
        onDismissSheet(false)
        onEmitAction([
            "type": "navigateToVerse",
            "verseKey": verseKey,
            "page": page,
            "flashPositions": flashPositions,
        ])
    }
}
