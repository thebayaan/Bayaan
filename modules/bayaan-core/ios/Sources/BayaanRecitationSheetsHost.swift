import Foundation
import SwiftUI
import UIKit

// MARK: - Pure Native SwiftUI Tilawa Recitation Sheets (Exact 1:1 Match to all 5 RN Sheets)
// 1. RecitationIntroSheet (`recitation-intro`)
// 2. RecitationMistakeSheet (`recitation-mistake`)
// 3. RecitationSummarySheet (`recitation-summary`)
// 4. RecitationPracticeSheet (`recitation-practice`)
// 5. WhichAyahSheet (`which-ayah`)

enum BayaanRecitationSheetKind: String {
    case intro = "recitation-intro"
    case mistake = "recitation-mistake"
    case summary = "recitation-summary"
    case practice = "recitation-practice"
    case whichAyah = "which-ayah"

    init?(flexibleRaw raw: String) {
        if let direct = Self(rawValue: raw) {
            self = direct
            return
        }
        switch raw {
        case "intro": self = .intro
        case "mistake": self = .mistake
        case "summary": self = .summary
        case "practice": self = .practice
        case "whichAyah": self = .whichAyah
        default: return nil
        }
    }
}

struct BayaanRecitationMarkPayload: Identifiable, Equatable {
    let id: String
    let surah: Int
    let ayah: Int
    let word: Int            // 0-based
    let totalWords: Int
    let displayWordPos: Int  // 1-based DK word position
    let kind: String         // "missed" | "wrong" | "added"
    let status: String       // "mistake" | "corrected"
    let surahName: String
    let writtenWord: String
    let fullAyahText: String
    let page: Int
}

struct BayaanRecitationFlagPayload: Identifiable, Equatable {
    let id: String
    let surah: Int
    let ayah: Int
    let kind: String         // "skippedAyah" | "skippedWord" | "similarAyah" | "differentWord"
    let surahName: String
    let page: Int
}

@available(iOS 16.0, *)
final class BayaanRecitationPracticeLiveState: ObservableObject {
    @Published var status: String = "loading"  // downloading|loading|listening|paused|done|error
    @Published var downloadPercent: Int = 0
    @Published var verdict: String? = nil      // clean|flagged|partial|other|nothing
    @Published var flags: [BayaanRecitationFlagPayload] = []
    @Published var errorMessage: String? = nil
}

@available(iOS 16.0, *)
final class BayaanWhichAyahLiveState: ObservableObject {
    @Published var needsDownload: Bool = false
    @Published var downloadMb: Int = 112
    @Published var status: String = "loading"  // intro|loading|downloading|listening|paused|found|stopped|notFound|error
    @Published var downloadPercent: Int = 0
    @Published var foundSurah: Int = 1
    @Published var foundAyah: Int = 1
    @Published var foundPage: Int = 1
    @Published var foundSurahName: String = ""
    @Published var foundAyahText: String = ""
    @Published var twins: [(surah: Int, ayah: Int, page: Int)] = []
    @Published var micOn: Bool = false
    @Published var errorKind: String? = nil
    @Published var errorMessage: String? = nil
    @Published var isHafs: Bool = true
}

// MARK: - Host Controller (Fitted Native Sheet matching `AdaptiveActionSheet` + `NativeSheetHost.ios.tsx`)

@MainActor
final class BayaanRecitationSheetsHost: NSObject, UIAdaptivePresentationControllerDelegate {
    static let shared = BayaanRecitationSheetsHost()

    var onRecitationSheetEvent: (([String: Any]) -> Void)?

    private weak var presentedVC: UIViewController?
    private var activeKind: BayaanRecitationSheetKind?
    private var fittedHeight: CGFloat = 420
    private var practiceStateBox: AnyObject?
    private var whichAyahStateBox: AnyObject?

    private override init() { super.init() }

    func present(kind: String, raw: [String: Any]) {
        guard #available(iOS 16.0, *),
              let sheetKind = BayaanRecitationSheetKind(flexibleRaw: kind)
        else { return }
        BayaanFontRegistry.ensureRegistered()

        if let existing = presentedVC, existing.presentingViewController != nil {
            existing.dismiss(animated: false) { [weak self] in
                self?.presentFresh(kind: sheetKind, raw: raw)
            }
        } else {
            presentFresh(kind: sheetKind, raw: raw)
        }
    }

    func updatePracticeState(raw: [String: Any]) {
        guard #available(iOS 16.0, *),
              let st = practiceStateBox as? BayaanRecitationPracticeLiveState
        else { return }
        if let s = raw["status"] as? String { st.status = s }
        if let p = raw["downloadPercent"] as? Int { st.downloadPercent = p }
        if let v = raw["verdict"] as? String { st.verdict = v }
        if let e = raw["errorMessage"] as? String { st.errorMessage = e }
        if let rawFlags = raw["flags"] as? [[String: Any]] {
            st.flags = rawFlags.enumerated().map { idx, f in
                BayaanRecitationFlagPayload(
                    id: (f["id"] as? String) ?? "f-\(idx)",
                    surah: (f["surah"] as? Int) ?? 1,
                    ayah: (f["ayah"] as? Int) ?? 1,
                    kind: (f["kind"] as? String) ?? "differentWord",
                    surahName: (f["surahName"] as? String) ?? BayaanStudyDatabaseHost.shared.surahNameEnglish((f["surah"] as? Int) ?? 1),
                    page: (f["page"] as? Int) ?? 1
                )
            }
        }
    }

    func updateWhichAyahState(raw: [String: Any]) {
        guard #available(iOS 16.0, *),
              let st = whichAyahStateBox as? BayaanWhichAyahLiveState
        else { return }
        if let s = raw["status"] as? String { st.status = s }
        if let p = raw["downloadPercent"] as? Int { st.downloadPercent = p }
        if let surah = raw["surah"] as? Int { st.foundSurah = surah }
        if let ayah = raw["ayah"] as? Int { st.foundAyah = ayah }
        if let page = raw["page"] as? Int { st.foundPage = page }
        if let sName = raw["surahName"] as? String { st.foundSurahName = sName }
        if let txt = raw["ayahText"] as? String { st.foundAyahText = txt }
        if let m = raw["micOn"] as? Bool { st.micOn = m }
        if let ek = raw["errorKind"] as? String { st.errorKind = ek }
        if let em = raw["errorMessage"] as? String { st.errorMessage = em }
        if let rawTwins = raw["twins"] as? [[String: Any]] {
            st.twins = rawTwins.compactMap { t in
                guard let s = t["surah"] as? Int, let a = t["ayah"] as? Int else { return nil }
                return (s, a, (t["page"] as? Int) ?? 1)
            }
        }
    }

    func dismiss() {
        guard let vc = presentedVC else { return }
        let k = activeKind
        presentedVC = nil
        activeKind = nil
        practiceStateBox = nil
        whichAyahStateBox = nil
        vc.dismiss(animated: true) { [weak self] in
            if let k {
                self?.onRecitationSheetEvent?(["sheet": k.rawValue, "type": "dismissed"])
            }
        }
    }

    @available(iOS 16.0, *)
    private func presentFresh(kind: BayaanRecitationSheetKind, raw: [String: Any]) {
        guard let presenter = Self.topViewController() else { return }
        let theme = Self.parseTheme(raw: raw)
        self.activeKind = kind

        let emit: ([String: Any]) -> Void = { [weak self] evt in
            var full = evt
            full["sheet"] = kind.rawValue
            self?.onRecitationSheetEvent?(full)
        }
        let closeSheet: (Bool, [String: Any]?) -> Void = { [weak self] notifyDismiss, finalEvent in
            guard let self else { return }
            let vc = self.presentedVC
            self.presentedVC = nil
            self.activeKind = nil
            self.practiceStateBox = nil
            self.whichAyahStateBox = nil
            if let finalEvent {
                emit(finalEvent)
            }
            vc?.dismiss(animated: true) {
                if notifyDismiss {
                    emit(["type": "dismissed"])
                }
            }
        }
        let onHeight: (CGFloat) -> Void = { [weak self] h in
            self?.updateFittedHeight(h)
        }

        let rootView: AnyView
        switch kind {
        case .intro:
            let sizeMb = (raw["downloadMb"] as? Int) ?? 112
            self.fittedHeight = 450
            rootView = AnyView(
                BayaanRecitationIntroView(
                    downloadMb: sizeMb,
                    theme: theme,
                    onAllow: { closeSheet(false, ["type": "allow"]) },
                    onCancel: { closeSheet(false, ["type": "cancel"]) },
                    onMeasureHeight: onHeight
                )
            )

        case .mistake:
            let mark = Self.parseMark(raw["mark"] as? [String: Any] ?? raw)
            self.fittedHeight = 460
            rootView = AnyView(
                BayaanRecitationMistakeView(
                    mark: mark,
                    theme: theme,
                    onListenAyah: {
                        closeSheet(false, [
                            "type": "listenAyah",
                            "surah": mark.surah,
                            "ayah": mark.ayah,
                            "page": mark.page,
                        ])
                    },
                    onDismissMark: {
                        closeSheet(false, [
                            "type": "dismissMark",
                            "surah": mark.surah,
                            "ayah": mark.ayah,
                            "word": mark.word,
                            "kind": mark.kind,
                        ])
                    },
                    onContinue: { closeSheet(true, nil) },
                    onMeasureHeight: onHeight
                )
            )

        case .summary:
            let rangeLabel = (raw["rangeLabel"] as? String) ?? ""
            let rawMarks = (raw["marks"] as? [[String: Any]]) ?? []
            let rawFlags = (raw["flags"] as? [[String: Any]]) ?? []
            let marks = rawMarks.map { Self.parseMark($0) }
            let flags = rawFlags.enumerated().map { idx, f in
                BayaanRecitationFlagPayload(
                    id: (f["id"] as? String) ?? "f-\(idx)",
                    surah: (f["surah"] as? Int) ?? 1,
                    ayah: (f["ayah"] as? Int) ?? 1,
                    kind: (f["kind"] as? String) ?? "differentWord",
                    surahName: (f["surahName"] as? String) ?? BayaanStudyDatabaseHost.shared.surahNameEnglish((f["surah"] as? Int) ?? 1),
                    page: (f["page"] as? Int) ?? 1
                )
            }
            self.fittedHeight = min(640, CGFloat(240 + (marks.count + flags.count) * 115))
            rootView = AnyView(
                BayaanRecitationSummaryView(
                    rangeLabel: rangeLabel,
                    marks: marks,
                    initialFlags: flags,
                    theme: theme,
                    onShowAyah: { surah, ayah, page in
                        closeSheet(false, ["type": "showAyah", "surah": surah, "ayah": ayah, "page": page])
                    },
                    onRetryAyah: { surah, ayah in
                        closeSheet(false, ["type": "retryAyah", "surah": surah, "ayah": ayah])
                    },
                    onDismissFlag: { flag in
                        emit(["type": "dismissFlag", "id": flag.id, "surah": flag.surah, "ayah": flag.ayah, "kind": flag.kind])
                    },
                    onDone: { closeSheet(true, nil) },
                    onMeasureHeight: onHeight
                )
            )

        case .practice:
            let surah = (raw["surah"] as? Int) ?? 1
            let ayah = (raw["ayah"] as? Int) ?? 1
            let ayahEnd = (raw["ayahEnd"] as? Int) ?? ayah
            let surahName = (raw["surahName"] as? String) ?? BayaanStudyDatabaseHost.shared.surahNameEnglish(surah)
            let ayahText = (raw["ayahText"] as? String)
                ?? BayaanStudyDatabaseHost.shared.getVerseArabicText(verseKey: "\(surah):\(ayah)", rewayah: "hafs")
            let pState = BayaanRecitationPracticeLiveState()
            if let s = raw["status"] as? String { pState.status = s }
            self.practiceStateBox = pState
            self.fittedHeight = 400
            rootView = AnyView(
                BayaanRecitationPracticeView(
                    surahName: surahName,
                    ayah: ayah,
                    ayahEnd: ayahEnd,
                    ayahText: ayahText,
                    liveState: pState,
                    theme: theme,
                    onRetry: { emit(["type": "retryPractice", "surah": surah, "ayah": ayah, "ayahEnd": ayahEnd]) },
                    onDone: { closeSheet(true, nil) },
                    onMeasureHeight: onHeight
                )
            )

        case .whichAyah:
            let wState = BayaanWhichAyahLiveState()
            wState.needsDownload = (raw["needsDownload"] as? Bool) ?? false
            wState.downloadMb = (raw["downloadMb"] as? Int) ?? 112
            wState.isHafs = ((raw["rewayah"] as? String) ?? "hafs") == "hafs"
            wState.status = wState.needsDownload ? "intro" : ((raw["status"] as? String) ?? "loading")
            self.whichAyahStateBox = wState
            self.fittedHeight = 420
            rootView = AnyView(
                BayaanWhichAyahView(
                    liveState: wState,
                    theme: theme,
                    onAllowDownload: {
                        wState.needsDownload = false
                        wState.status = "downloading"
                        emit(["type": "allowDownload"])
                    },
                    onOpenInMushaf: { s, a, p in
                        closeSheet(false, ["type": "openInMushaf", "surah": s, "ayah": a, "page": p])
                    },
                    onPlayFromHere: { s, a, p in
                        closeSheet(false, ["type": "playFromHere", "surah": s, "ayah": a, "page": p])
                    },
                    onListenAgain: {
                        wState.status = "listening"
                        emit(["type": "listenAgain"])
                    },
                    onOpenSettings: {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    },
                    onCancel: { closeSheet(true, nil) },
                    onMeasureHeight: onHeight
                )
            )
        }

        let hosting = UIHostingController(rootView: rootView)
        hosting.overrideUserInterfaceStyle = theme.isDarkMode ? .dark : .light
        hosting.view.backgroundColor = .clear

        if UIDevice.current.userInterfaceIdiom == .pad {
            hosting.modalPresentationStyle = .formSheet
            hosting.preferredContentSize = CGSize(width: 560, height: min(760, fittedHeight))
        } else {
            hosting.modalPresentationStyle = .pageSheet
            if let sheet = hosting.sheetPresentationController {
                let fittedId = UISheetPresentationController.Detent.Identifier("recitation_fitted")
                let detent = UISheetPresentationController.Detent.custom(identifier: fittedId) { [weak self] ctx in
                    min(ceil(self?.fittedHeight ?? 440), ctx.maximumDetentValue)
                }
                sheet.detents = [detent]
                sheet.selectedDetentIdentifier = fittedId
                sheet.prefersGrabberVisible = true
                sheet.preferredCornerRadius = 28
            }
        }
        hosting.presentationController?.delegate = self
        self.presentedVC = hosting
        presenter.present(hosting, animated: true)
    }

    private func updateFittedHeight(_ height: CGFloat) {
        guard height.isFinite, height > 120 else { return }
        let next = ceil(height)
        guard abs(next - fittedHeight) >= 2 else { return }
        fittedHeight = next
        guard UIDevice.current.userInterfaceIdiom != .pad,
              let sheet = presentedVC?.sheetPresentationController
        else { return }
        sheet.animateChanges {
            sheet.invalidateDetents()
        }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        let k = activeKind
        presentedVC = nil
        activeKind = nil
        practiceStateBox = nil
        whichAyahStateBox = nil
        if let k {
            onRecitationSheetEvent?(["sheet": k.rawValue, "type": "dismissed"])
        }
    }

    private static func parseMark(_ dict: [String: Any]) -> BayaanRecitationMarkPayload {
        let surah = (dict["surah"] as? Int) ?? 1
        let ayah = (dict["ayah"] as? Int) ?? 1
        let word = (dict["word"] as? Int) ?? 0
        let total = (dict["totalWords"] as? Int) ?? 1
        let pos = (dict["displayWordPos"] as? Int) ?? (word + 1)
        let kind = (dict["kind"] as? String) ?? "wrong"
        let status = (dict["status"] as? String) ?? "mistake"
        let surahName = (dict["surahName"] as? String) ?? BayaanStudyDatabaseHost.shared.surahNameEnglish(surah)
        let vk = "\(surah):\(ayah)"
        let fullAyah = (dict["fullAyahText"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? BayaanStudyDatabaseHost.shared.getVerseArabicText(verseKey: vk, rewayah: "hafs")
        var written = (dict["writtenWord"] as? String) ?? ""
        if written.isEmpty && kind != "added" {
            let tokens = fullAyah.split(separator: " ").map(String.init)
            if pos >= 1 && pos <= tokens.count {
                written = tokens[pos - 1]
            }
        }
        return BayaanRecitationMarkPayload(
            id: (dict["id"] as? String) ?? "\(surah):\(ayah):\(word):\(kind)",
            surah: surah,
            ayah: ayah,
            word: word,
            totalWords: total,
            displayWordPos: pos,
            kind: kind,
            status: status,
            surahName: surahName,
            writtenWord: written,
            fullAyahText: fullAyah,
            page: (dict["page"] as? Int) ?? 1
        )
    }

    private static func parseTheme(raw: [String: Any]) -> BayaanNativeSheetTheme {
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
        return BayaanNativeSheetTheme(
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
            dkFontName: "DigitalKhatt",
            arabicFontSize: 26,
            rewayah: "hafs",
            wbwShowTranslation: true,
            wbwShowTransliteration: false,
            selectedTranslationId: "saheeh"
        )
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

// MARK: - Shared Height Measurement & Standard Recitation Buttons

@available(iOS 16.0, *)
private struct BayaanRecitationHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let v = nextValue()
        if v > 0 { value = v }
    }
}

@available(iOS 16.0, *)
private func recitationPrimaryButton(title: String, theme: BayaanNativeSheetTheme, action: @escaping () -> Void) -> some View {
    Button {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        action()
    } label: {
        Text(title)
            .font(theme.manropeSemiBold(15))
            .foregroundStyle(theme.backgroundColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, bayaanMS(14))
            .background(
                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                    .fill(theme.textColor)
            )
    }
    .buttonStyle(.plain)
}

@available(iOS 16.0, *)
private func recitationSecondaryButton(title: String, theme: BayaanNativeSheetTheme, vPad: CGFloat = 10, action: @escaping () -> Void) -> some View {
    Button {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        action()
    } label: {
        Text(title)
            .font(theme.manropeMedium(14))
            .foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, bayaanMS(vPad))
            .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
}

private func recitationMarkHeadline(kind: String, status: String) -> String {
    if status == "corrected" { return "You went back and recited it correctly." }
    switch kind {
    case "missed": return "You may have missed this word."
    case "added": return "An extra word may have been heard here."
    default: return "You may have said a different word here."
    }
}

private func recitationFlagMessage(kind: String) -> String {
    switch kind {
    case "skippedAyah": return "You may have skipped this ayah."
    case "skippedWord": return "A word here may have been skipped."
    case "similarAyah": return "This may have turned into a similar ayah."
    default: return "A word here may have been different."
    }
}

// MARK: - Sheet 1: RecitationIntroSheet (1:1 Match)

@available(iOS 16.0, *)
private struct BayaanRecitationIntroView: View {
    let downloadMb: Int
    let theme: BayaanNativeSheetTheme
    let onAllow: () -> Void
    let onCancel: () -> Void
    let onMeasureHeight: (CGFloat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("Follow my recitation")
                .font(theme.manropeBold(18))
                .foregroundStyle(theme.textColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, bayaanMS(16))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.textColor.opacity(0.06)).frame(height: 1)
                }

            VStack(alignment: .leading, spacing: bayaanMS(16)) {
                bullet(icon: "book", text: "Recite and the page follows you, ayah by ayah and word by word, turning pages as you go.")
                bullet(icon: "lock", text: "Recognition runs on your phone. Your voice is never uploaded, and it works offline.")
                bullet(icon: "square.and.arrow.down", text: "Needs the microphone and a one-time \(downloadMb) MB download.")
                bullet(icon: "info.circle", text: "Follows Hafs recitation. It finds your place; it does not check tajweed.")

                recitationPrimaryButton(title: "Allow microphone and download", theme: theme, action: onAllow)
                    .padding(.top, bayaanMS(8))
                recitationSecondaryButton(title: "Not now", theme: theme, vPad: 8, action: onCancel)
            }
            .padding(.horizontal, bayaanMS(20))
            .padding(.top, bayaanMS(20))
            .padding(.bottom, bayaanMS(16))
        }
        .padding(.top, 18)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: BayaanRecitationHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(BayaanRecitationHeightKey.self, perform: onMeasureHeight)
    }

    private func bullet(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: bayaanMS(12)) {
            Image(systemName: icon)
                .font(.system(size: bayaanMS(17), weight: .regular))
                .foregroundStyle(theme.textColor)
                .frame(width: bayaanMS(22), alignment: .center)
                .padding(.top, 2)
            Text(text)
                .font(theme.manropeRegular(14))
                .foregroundStyle(theme.textSecondary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Sheet 2: RecitationMistakeSheet (1:1 Match)

@available(iOS 16.0, *)
private struct BayaanRecitationMistakeView: View {
    let mark: BayaanRecitationMarkPayload
    let theme: BayaanNativeSheetTheme
    let onListenAyah: () -> Void
    let onDismissMark: () -> Void
    let onContinue: () -> Void
    let onMeasureHeight: (CGFloat) -> Void

    private var subtitleRef: String {
        if mark.kind == "added" {
            return "\(mark.surahName) · ayah \(mark.ayah) · before word \(mark.displayWordPos)"
        }
        return "\(mark.surahName) · ayah \(mark.ayah) · word \(mark.displayWordPos)"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: bayaanMS(4)) {
                Text(recitationMarkHeadline(kind: mark.kind, status: mark.status))
                    .font(theme.manropeBold(17))
                    .foregroundStyle(theme.textColor)
                    .multilineTextAlignment(.center)
                Text(subtitleRef)
                    .font(theme.manropeMedium(14))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, bayaanMS(14))
            .padding(.horizontal, bayaanMS(20))
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.textColor.opacity(0.06)).frame(height: 1)
            }

            VStack(spacing: bayaanMS(12)) {
                VStack(spacing: bayaanMS(8)) {
                    if mark.kind != "added", !mark.writtenWord.isEmpty {
                        Text(mark.writtenWord)
                            .font(Font.custom("DigitalKhatt", size: bayaanMS(34)))
                            .foregroundStyle(theme.textColor)
                            .multilineTextAlignment(.center)
                    }
                    if !mark.fullAyahText.isEmpty {
                        Text(mark.fullAyahText)
                            .font(Font.custom("DigitalKhatt", size: bayaanMS(19)))
                            .foregroundStyle(theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(6)
                    }
                }
                .frame(maxWidth: .infinity)

                recitationPrimaryButton(title: "Listen to this ayah", theme: theme, action: onListenAyah)

                Text("Listening ends this recitation. Tap the mic to start again.")
                    .font(theme.manropeRegular(12))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)

                if mark.status == "mistake" {
                    recitationSecondaryButton(title: "I read it correctly", theme: theme, vPad: 10, action: onDismissMark)
                }

                recitationSecondaryButton(title: "Continue", theme: theme, vPad: 10, action: onContinue)

                Text("These are possible slips the phone heard. It does not check tajweed or harakat; a teacher does.")
                    .font(theme.manropeRegular(12))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
            .padding(.horizontal, bayaanMS(20))
            .padding(.top, bayaanMS(16))
            .padding(.bottom, bayaanMS(16))
        }
        .padding(.top, 18)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: BayaanRecitationHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(BayaanRecitationHeightKey.self, perform: onMeasureHeight)
    }
}

// MARK: - Sheet 3: RecitationSummarySheet (1:1 Match)

@available(iOS 16.0, *)
private struct BayaanRecitationSummaryView: View {
    let rangeLabel: String
    let marks: [BayaanRecitationMarkPayload]
    @State var flags: [BayaanRecitationFlagPayload]
    let theme: BayaanNativeSheetTheme
    let onShowAyah: (Int, Int, Int) -> Void
    let onRetryAyah: (Int, Int) -> Void
    let onDismissFlag: (BayaanRecitationFlagPayload) -> Void
    let onDone: () -> Void
    let onMeasureHeight: (CGFloat) -> Void

    init(
        rangeLabel: String,
        marks: [BayaanRecitationMarkPayload],
        initialFlags: [BayaanRecitationFlagPayload],
        theme: BayaanNativeSheetTheme,
        onShowAyah: @escaping (Int, Int, Int) -> Void,
        onRetryAyah: @escaping (Int, Int) -> Void,
        onDismissFlag: @escaping (BayaanRecitationFlagPayload) -> Void,
        onDone: @escaping () -> Void,
        onMeasureHeight: @escaping (CGFloat) -> Void
    ) {
        self.rangeLabel = rangeLabel
        self.marks = marks
        _flags = State(initialValue: initialFlags)
        self.theme = theme
        self.onShowAyah = onShowAyah
        self.onRetryAyah = onRetryAyah
        self.onDismissFlag = onDismissFlag
        self.onDone = onDone
        self.onMeasureHeight = onMeasureHeight
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: bayaanMS(4)) {
                Text("After your recitation")
                    .font(theme.manropeBold(18))
                    .foregroundStyle(theme.textColor)
                if !rangeLabel.isEmpty {
                    Text(rangeLabel)
                        .font(theme.manropeMedium(14))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, bayaanMS(14))
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.textColor.opacity(0.06)).frame(height: 1)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: bayaanMS(12)) {
                    if marks.isEmpty && flags.isEmpty {
                        Text("Nothing to check this time.")
                            .font(theme.manropeSemiBold(15))
                            .foregroundStyle(theme.textColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, bayaanMS(8))
                    }

                    ForEach(marks) { mark in
                        VStack(alignment: .leading, spacing: bayaanMS(4)) {
                            let ref = mark.kind == "added"
                                ? "\(mark.surahName) · ayah \(mark.ayah) · before word \(mark.displayWordPos)"
                                : "\(mark.surahName) · ayah \(mark.ayah) · word \(mark.displayWordPos)"
                            Text(ref)
                                .font(theme.manropeSemiBold(13))
                                .foregroundStyle(theme.textColor)
                            Text(recitationMarkHeadline(kind: mark.kind, status: mark.status))
                                .font(theme.manropeRegular(14))
                                .foregroundStyle(theme.textSecondary)
                            HStack(spacing: bayaanMS(8)) {
                                actionPill("Show") { onShowAyah(mark.surah, mark.ayah, mark.page) }
                                actionPill("Retry") { onRetryAyah(mark.surah, mark.ayah) }
                            }
                            .padding(.top, bayaanMS(6))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(bayaanMS(12))
                        .background(
                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                .fill(theme.textColor.opacity(0.04))
                        )
                    }

                    if !flags.isEmpty {
                        Text("WORTH CHECKING")
                            .font(theme.manropeSemiBold(12))
                            .foregroundStyle(theme.textSecondary.opacity(0.70))
                            .padding(.top, bayaanMS(4))

                        ForEach(flags) { flag in
                            VStack(alignment: .leading, spacing: bayaanMS(4)) {
                                Text("\(flag.surahName) · ayah \(flag.ayah)")
                                    .font(theme.manropeSemiBold(13))
                                    .foregroundStyle(theme.textColor)
                                Text(recitationFlagMessage(kind: flag.kind))
                                    .font(theme.manropeRegular(14))
                                    .foregroundStyle(theme.textSecondary)
                                HStack(spacing: bayaanMS(8)) {
                                    actionPill("Show") { onShowAyah(flag.surah, flag.ayah, flag.page) }
                                    actionPill("Retry") { onRetryAyah(flag.surah, flag.ayah) }
                                    actionPill("I read it correctly") {
                                        withAnimation {
                                            flags.removeAll(where: { $0.id == flag.id })
                                        }
                                        onDismissFlag(flag)
                                    }
                                }
                                .padding(.top, bayaanMS(6))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(bayaanMS(12))
                            .background(
                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                    .fill(theme.textColor.opacity(0.04))
                            )
                        }
                    }

                    Text("These are possible slips the phone heard. It does not check tajweed or harakat; a teacher does.")
                        .font(theme.manropeRegular(12))
                        .foregroundStyle(theme.textSecondary)
                        .lineSpacing(4)

                    recitationPrimaryButton(title: "Done", theme: theme, action: onDone)
                        .padding(.top, bayaanMS(4))
                }
                .padding(.horizontal, bayaanMS(20))
                .padding(.top, bayaanMS(16))
                .padding(.bottom, bayaanMS(16))
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: BayaanRecitationHeightKey.self, value: 18 + 70 + geo.size.height)
                    }
                )
            }
            .frame(maxHeight: bayaanMS(520))
        }
        .padding(.top, 18)
        .onPreferenceChange(BayaanRecitationHeightKey.self, perform: onMeasureHeight)
    }

    private func actionPill(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Text(title)
                .font(theme.manropeMedium(13))
                .foregroundStyle(theme.textColor)
                .padding(.horizontal, bayaanMS(12))
                .padding(.vertical, bayaanMS(10))
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                        .fill(theme.textColor.opacity(0.07))
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Sheet 4: RecitationPracticeSheet (1:1 Match)

@available(iOS 16.0, *)
private struct BayaanRecitationPracticeView: View {
    let surahName: String
    let ayah: Int
    let ayahEnd: Int
    let ayahText: String
    @ObservedObject var liveState: BayaanRecitationPracticeLiveState
    let theme: BayaanNativeSheetTheme
    let onRetry: () -> Void
    let onDone: () -> Void
    let onMeasureHeight: (CGFloat) -> Void

    @State private var peeking: Bool = false

    private var subtitle: String {
        ayahEnd > ayah ? "\(surahName) · ayat \(ayah)–\(ayahEnd)" : "\(surahName) · ayah \(ayah)"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: bayaanMS(4)) {
                Text("Practice")
                    .font(theme.manropeBold(18))
                    .foregroundStyle(theme.textColor)
                Text(subtitle)
                    .font(theme.manropeMedium(14))
                    .foregroundStyle(theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, bayaanMS(14))
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.textColor.opacity(0.06)).frame(height: 1)
            }

            VStack(spacing: bayaanMS(12)) {
                Text("Recite from memory")
                    .font(theme.manropeSemiBold(15))
                    .foregroundStyle(theme.textColor)

                recitationSecondaryButton(title: peeking ? "Hide the ayah" : "Show the ayah", theme: theme, vPad: 10) {
                    withAnimation(.easeInOut(duration: 0.2)) { peeking.toggle() }
                }

                if peeking && !ayahText.isEmpty {
                    ScrollView(.vertical, showsIndicators: false) {
                        Text(ayahText)
                            .font(Font.custom("DigitalKhatt", size: bayaanMS(20)))
                            .foregroundStyle(theme.textColor)
                            .multilineTextAlignment(.center)
                            .lineSpacing(6)
                            .frame(maxWidth: .infinity)
                    }
                    .frame(maxHeight: bayaanMS(200))
                }

                if liveState.status == "done" {
                    VStack(spacing: bayaanMS(8)) {
                        Text(verdictTitle(liveState.verdict))
                            .font(theme.manropeSemiBold(16))
                            .foregroundStyle(theme.textColor)
                            .multilineTextAlignment(.center)
                        ForEach(liveState.flags) { flag in
                            Text("\(flag.surahName) · ayah \(flag.ayah): \(recitationFlagMessage(kind: flag.kind))")
                                .font(theme.manropeRegular(14))
                                .foregroundStyle(theme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        recitationPrimaryButton(title: "Try again", theme: theme, action: onRetry)
                    }
                } else if liveState.status == "error" {
                    VStack(spacing: bayaanMS(10)) {
                        Text(liveState.errorMessage ?? "Couldn't start listening.")
                            .font(theme.manropeSemiBold(16))
                            .foregroundStyle(theme.textColor)
                            .multilineTextAlignment(.center)
                        recitationPrimaryButton(title: "Try again", theme: theme, action: onRetry)
                    }
                } else {
                    VStack(spacing: bayaanMS(10)) {
                        ProgressView().tint(theme.textColor)
                        Text(activeStatusText)
                            .font(theme.manropeSemiBold(16))
                            .foregroundStyle(theme.textColor)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.vertical, bayaanMS(12))
                }

                Text("These are possible slips the phone heard. It does not check tajweed or harakat; a teacher does.")
                    .font(theme.manropeRegular(12))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)

                recitationSecondaryButton(title: "Done", theme: theme, vPad: 10, action: onDone)
            }
            .padding(.horizontal, bayaanMS(20))
            .padding(.top, bayaanMS(16))
            .padding(.bottom, bayaanMS(16))
        }
        .padding(.top, 18)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: BayaanRecitationHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(BayaanRecitationHeightKey.self, perform: onMeasureHeight)
    }

    private var activeStatusText: String {
        switch liveState.status {
        case "downloading": return "Downloading the recognition model… \(liveState.downloadPercent)%"
        case "paused": return "Paused until the call or audio ends…"
        case "listening": return "Listening…"
        default: return "Getting ready…"
        }
    }

    private func verdictTitle(_ v: String?) -> String {
        switch v {
        case "clean": return "Clean this time."
        case "flagged": return "Still worth checking:"
        case "partial": return "You stopped before the end."
        case "other": return "That sounded like a different ayah."
        default: return "Bayaan didn't hear the ayah."
        }
    }
}

// MARK: - Sheet 5: WhichAyahSheet (1:1 Match)

@available(iOS 16.0, *)
private struct BayaanWhichAyahView: View {
    @ObservedObject var liveState: BayaanWhichAyahLiveState
    let theme: BayaanNativeSheetTheme
    let onAllowDownload: () -> Void
    let onOpenInMushaf: (Int, Int, Int) -> Void
    let onPlayFromHere: (Int, Int, Int) -> Void
    let onListenAgain: () -> Void
    let onOpenSettings: () -> Void
    let onCancel: () -> Void
    let onMeasureHeight: (CGFloat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("Which ayah?")
                .font(theme.manropeBold(18))
                .foregroundStyle(theme.textColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, bayaanMS(16))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.textColor.opacity(0.06)).frame(height: 1)
                }

            VStack(spacing: bayaanMS(14)) {
                if liveState.status == "intro" {
                    VStack(alignment: .leading, spacing: bayaanMS(14)) {
                        introBullet("lock", "Recognition runs on your phone. Audio is never uploaded, and it works offline.")
                        introBullet("square.and.arrow.down", "Needs the microphone and a one-time \(liveState.downloadMb) MB download.")
                        introBullet("info.circle", "Recognises Hafs recitation. It names the ayah; it does not check tajweed.")
                    }
                    recitationPrimaryButton(title: "Allow microphone and download", theme: theme, action: onAllowDownload)
                    recitationSecondaryButton(title: "Not now", theme: theme, vPad: 8, action: onCancel)
                } else if liveState.status == "found" {
                    Text("\(liveState.foundSurahName) · Ayah \(liveState.foundAyah)")
                        .font(theme.manropeSemiBold(16))
                        .foregroundStyle(theme.textColor)
                        .multilineTextAlignment(.center)

                    ScrollView(.vertical, showsIndicators: false) {
                        Text(liveState.foundAyahText)
                            .font(Font.custom("DigitalKhatt", size: bayaanMS(22)))
                            .foregroundStyle(theme.textColor)
                            .multilineTextAlignment(.center)
                            .lineSpacing(8)
                            .frame(maxWidth: .infinity)
                    }
                    .frame(maxHeight: UIScreen.main.bounds.height * 0.32)

                    if !liveState.twins.isEmpty {
                        VStack(spacing: bayaanMS(8)) {
                            Text("The same words are also at")
                                .font(theme.manropeRegular(13))
                                .foregroundStyle(theme.textSecondary)
                            HStack(spacing: bayaanMS(8)) {
                                ForEach(Array(liveState.twins.prefix(3).enumerated()), id: \.offset) { _, twin in
                                    Button {
                                        onOpenInMushaf(twin.surah, twin.ayah, twin.page)
                                    } label: {
                                        Text("\(twin.surah):\(twin.ayah)")
                                            .font(theme.manropeMedium(13))
                                            .foregroundStyle(theme.textColor)
                                            .padding(.horizontal, bayaanMS(12))
                                            .padding(.vertical, bayaanMS(6))
                                            .background(Capsule().fill(theme.textColor.opacity(0.06)))
                                    }
                                    .buttonStyle(.plain)
                                }
                                if liveState.twins.count > 3 {
                                    Text("+\(liveState.twins.count - 3)")
                                        .font(theme.manropeMedium(13))
                                        .foregroundStyle(theme.textColor)
                                        .padding(.horizontal, bayaanMS(12))
                                        .padding(.vertical, bayaanMS(6))
                                        .background(Capsule().fill(theme.textColor.opacity(0.06)))
                                }
                            }
                        }
                    }

                    recitationPrimaryButton(title: "Open in mushaf", theme: theme) {
                        onOpenInMushaf(liveState.foundSurah, liveState.foundAyah, liveState.foundPage)
                    }
                    if liveState.isHafs {
                        recitationSecondaryButton(title: "Play from Here", theme: theme, vPad: 8) {
                            onPlayFromHere(liveState.foundSurah, liveState.foundAyah, liveState.foundPage)
                        }
                    }
                    if liveState.micOn {
                        HStack(spacing: bayaanMS(8)) {
                            ProgressView().scaleEffect(0.8).tint(theme.textSecondary)
                            Text("Following the recitation")
                                .font(theme.manropeRegular(13))
                                .foregroundStyle(theme.textSecondary)
                        }
                    } else {
                        recitationSecondaryButton(title: "Listen again", theme: theme, vPad: 8, action: onListenAgain)
                    }
                } else if liveState.status == "listening" || liveState.status == "paused" {
                    VStack(spacing: bayaanMS(10)) {
                        ZStack {
                            Circle()
                                .fill(theme.textColor.opacity(0.06))
                                .frame(width: bayaanMS(64), height: bayaanMS(64))
                            Image(systemName: liveState.status == "paused" ? "pause.fill" : "mic.fill")
                                .font(.system(size: bayaanMS(26)))
                                .foregroundStyle(theme.textColor)
                        }
                        Text(liveState.status == "paused" ? "Paused until the call or audio ends…" : "Listening…")
                            .font(theme.manropeSemiBold(16))
                            .foregroundStyle(theme.textColor)
                        if liveState.status == "listening" {
                            Text("Recite, or hold your phone near the reciter.")
                                .font(theme.manropeRegular(13))
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                    .padding(.vertical, bayaanMS(16))
                } else if liveState.status == "notFound" {
                    VStack(spacing: bayaanMS(8)) {
                        Text("Couldn't place that recitation.")
                            .font(theme.manropeSemiBold(16))
                            .foregroundStyle(theme.textColor)
                        Text("Try closer to the reciter, with less noise around.")
                            .font(theme.manropeRegular(13))
                            .foregroundStyle(theme.textSecondary)
                    }
                    .padding(.vertical, bayaanMS(10))
                    recitationPrimaryButton(title: "Try again", theme: theme, action: onListenAgain)
                } else if liveState.status == "stopped" {
                    Text("Listening stopped.")
                        .font(theme.manropeSemiBold(16))
                        .foregroundStyle(theme.textColor)
                        .padding(.vertical, bayaanMS(10))
                    recitationPrimaryButton(title: "Listen again", theme: theme, action: onListenAgain)
                } else if liveState.status == "error" {
                    Text(liveState.errorMessage ?? "Couldn't start listening.")
                        .font(theme.manropeSemiBold(16))
                        .foregroundStyle(theme.textColor)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, bayaanMS(10))
                    if liveState.errorKind == "permission" {
                        recitationPrimaryButton(title: "Open Settings", theme: theme, action: onOpenSettings)
                    } else {
                        recitationPrimaryButton(title: "Try again", theme: theme, action: onListenAgain)
                    }
                } else {
                    VStack(spacing: bayaanMS(10)) {
                        ProgressView().tint(theme.textColor)
                        Text(liveState.status == "downloading"
                             ? "Downloading the recognition model… \(liveState.downloadPercent)%"
                             : "Getting ready…")
                            .font(theme.manropeSemiBold(16))
                            .foregroundStyle(theme.textColor)
                    }
                    .padding(.vertical, bayaanMS(16))
                }
            }
            .padding(.horizontal, bayaanMS(20))
            .padding(.top, bayaanMS(20))
            .padding(.bottom, bayaanMS(16))
        }
        .padding(.top, 18)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: BayaanRecitationHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(BayaanRecitationHeightKey.self, perform: onMeasureHeight)
    }

    private func introBullet(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: bayaanMS(12)) {
            Image(systemName: icon)
                .font(.system(size: bayaanMS(17)))
                .foregroundStyle(theme.textColor)
                .frame(width: bayaanMS(22), alignment: .center)
            Text(text)
                .font(theme.manropeRegular(14))
                .foregroundStyle(theme.textSecondary)
                .lineSpacing(4)
        }
    }
}
