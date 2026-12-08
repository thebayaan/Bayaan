import Foundation
import SQLite3
import SwiftUI
import UIKit

// MARK: - Pure Native SwiftUI Translations & Tafaseer Settings Screen
// Exact 1:1 visual & interaction match to `app/translations.tsx` + `components/screens/TranslationsContent.tsx`.

struct BayaanEditionItem: Identifiable, Equatable {
    let id: String
    let name: String
    let englishName: String
    let language: String
    let languageDisplay: String
    let direction: String
    let isBundled: Bool
    var isDownloaded: Bool
}

@available(iOS 16.0, *)
final class BayaanTranslationsSettingsState: ObservableObject {
    @Published var activeTab: Int // 0 = Translations, 1 = Tafaseer
    @Published var selectedTranslationId: String
    @Published var selectedTafseerId: String?
    @Published var translations: [BayaanEditionItem]
    @Published var tafaseer: [BayaanEditionItem]
    @Published var downloadingTranslationId: String? = nil
    @Published var downloadingTranslationProgress: Int = 0
    @Published var downloadingTafseerId: String? = nil
    @Published var downloadingTafseerProgress: Int = 0
    @Published var alertMessage: String? = nil

    let theme: BayaanNativeSheetTheme

    init(
        initialTab: Int,
        selectedTranslationId: String,
        selectedTafseerId: String?,
        translations: [BayaanEditionItem],
        tafaseer: [BayaanEditionItem],
        theme: BayaanNativeSheetTheme
    ) {
        self.activeTab = initialTab
        self.selectedTranslationId = selectedTranslationId
        self.selectedTafseerId = selectedTafseerId
        self.translations = translations
        self.tafaseer = tafaseer
        self.theme = theme
    }
}

@MainActor
final class BayaanTranslationsSettingsHost: NSObject {
    static let shared = BayaanTranslationsSettingsHost()

    var onSettingsEvent: (([String: Any]) -> Void)?
    private weak var presentedVC: UIViewController?
    private var stateBox: AnyObject?

    private override init() { super.init() }

    func present(raw: [String: Any]) {
        guard #available(iOS 16.0, *) else { return }
        BayaanFontRegistry.ensureRegistered()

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
            dkFontName: "DigitalKhatt",
            arabicFontSize: 26,
            rewayah: "hafs",
            wbwShowTranslation: true,
            wbwShowTransliteration: false,
            selectedTranslationId: (raw["selectedTranslationId"] as? String) ?? "saheeh"
        )

        let initialTab = ((raw["initialTab"] as? String) == "tafseer") ? 1 : 0
        let selectedTrans = (raw["selectedTranslationId"] as? String) ?? "saheeh"
        let selectedTaf = raw["selectedTafseerId"] as? String

        let downloadedTransIds = Self.readDownloadedIds(dbFilename: "translations.db", table: "translation_metadata")
        let downloadedTafIds = Self.readDownloadedIds(dbFilename: "tafaseer.db", table: "tafseer_metadata")

        let rawTranslations = (raw["availableTranslations"] as? [[String: Any]]) ?? []
        var transItems: [BayaanEditionItem] = rawTranslations.map { dict in
            let id = (dict["identifier"] as? String) ?? ""
            let bundled = (id == "saheeh" || id == "clear-quran")
            let lang = (dict["language"] as? String) ?? "en"
            return BayaanEditionItem(
                id: id,
                name: (dict["name"] as? String) ?? id,
                englishName: (dict["englishName"] as? String) ?? (dict["name"] as? String) ?? id,
                language: lang,
                languageDisplay: (dict["languageDisplay"] as? String) ?? Locale.current.localizedString(forLanguageCode: lang) ?? lang.uppercased(),
                direction: (dict["direction"] as? String) ?? "ltr",
                isBundled: bundled,
                isDownloaded: bundled || downloadedTransIds.contains(id) || ((dict["isDownloaded"] as? Bool) ?? false)
            )
        }
        if transItems.isEmpty {
            transItems = [
                BayaanEditionItem(id: "saheeh", name: "Saheeh International", englishName: "Saheeh International", language: "en", languageDisplay: "English", direction: "ltr", isBundled: true, isDownloaded: true),
                BayaanEditionItem(id: "clear-quran", name: "The Clear Quran", englishName: "The Clear Quran", language: "en", languageDisplay: "English", direction: "ltr", isBundled: true, isDownloaded: true),
            ]
        }

        let rawTafaseer = (raw["availableTafaseer"] as? [[String: Any]]) ?? []
        var tafItems: [BayaanEditionItem] = rawTafaseer.map { dict in
            let id = (dict["identifier"] as? String) ?? ""
            let lang = (dict["language"] as? String) ?? "en"
            return BayaanEditionItem(
                id: id,
                name: (dict["name"] as? String) ?? id,
                englishName: (dict["englishName"] as? String) ?? (dict["name"] as? String) ?? id,
                language: lang,
                languageDisplay: (dict["languageDisplay"] as? String) ?? Locale.current.localizedString(forLanguageCode: lang) ?? lang.uppercased(),
                direction: (dict["direction"] as? String) ?? "ltr",
                isBundled: false,
                isDownloaded: downloadedTafIds.contains(id) || ((dict["isDownloaded"] as? Bool) ?? false)
            )
        }
        if tafItems.isEmpty {
            tafItems = [
                BayaanEditionItem(id: "169", name: "Tafsir Ibn Kathir (Abridged)", englishName: "Tafsir Ibn Kathir (Abridged)", language: "en", languageDisplay: "English", direction: "ltr", isBundled: false, isDownloaded: downloadedTafIds.contains("169")),
                BayaanEditionItem(id: "168", name: "Ma'arif al-Qur'an", englishName: "Ma'arif al-Qur'an", language: "en", languageDisplay: "English", direction: "ltr", isBundled: false, isDownloaded: downloadedTafIds.contains("168")),
                BayaanEditionItem(id: "16", name: "تفسير الميسر", englishName: "Tafsir Al-Muyassar", language: "ar", languageDisplay: "Arabic", direction: "rtl", isBundled: false, isDownloaded: downloadedTafIds.contains("16")),
                BayaanEditionItem(id: "14", name: "تفسير ابن كثير", englishName: "Tafsir Ibn Kathir (Arabic)", language: "ar", languageDisplay: "Arabic", direction: "rtl", isBundled: false, isDownloaded: downloadedTafIds.contains("14")),
            ]
        }

        let state = BayaanTranslationsSettingsState(
            initialTab: initialTab,
            selectedTranslationId: selectedTrans,
            selectedTafseerId: selectedTaf,
            translations: transItems,
            tafaseer: tafItems,
            theme: theme
        )
        self.stateBox = state

        guard let presenter = Self.topViewController() else { return }
        let view = BayaanTranslationsSettingsView(
            state: state,
            onEmit: { [weak self] evt in
                self?.onSettingsEvent?(evt)
            },
            onClose: { [weak self] in
                self?.dismiss()
            }
        )
        let hosting = UIHostingController(rootView: view)
        hosting.overrideUserInterfaceStyle = isDarkMode ? .dark : .light
        hosting.view.backgroundColor = bgUIColor

        if UIDevice.current.userInterfaceIdiom == .pad {
            hosting.modalPresentationStyle = .formSheet
            hosting.preferredContentSize = CGSize(width: 560, height: 760)
        } else {
            hosting.modalPresentationStyle = .overFullScreen
        }
        self.presentedVC = hosting
        presenter.present(hosting, animated: true)
    }

    func updateProgress(kind: String, id: String, progress: Int, done: Bool, failed: Bool) {
        guard #available(iOS 16.0, *), let state = stateBox as? BayaanTranslationsSettingsState else { return }
        if kind == "translation" {
            if done {
                state.downloadingTranslationId = nil
                state.downloadingTranslationProgress = 0
                if let idx = state.translations.firstIndex(where: { $0.id == id }) {
                    state.translations[idx].isDownloaded = true
                }
            } else if failed {
                state.downloadingTranslationId = nil
                state.downloadingTranslationProgress = 0
                state.alertMessage = "Failed to download translation. Please check your connection and try again."
            } else {
                state.downloadingTranslationId = id
                state.downloadingTranslationProgress = progress
            }
        } else {
            if done {
                state.downloadingTafseerId = nil
                state.downloadingTafseerProgress = 0
                if let idx = state.tafaseer.firstIndex(where: { $0.id == id }) {
                    state.tafaseer[idx].isDownloaded = true
                }
                if state.selectedTafseerId == nil {
                    state.selectedTafseerId = id
                }
            } else if failed {
                state.downloadingTafseerId = nil
                state.downloadingTafseerProgress = 0
                state.alertMessage = "Failed to download tafseer. Please check your connection and try again."
            } else {
                state.downloadingTafseerId = id
                state.downloadingTafseerProgress = progress
            }
        }
    }

    func dismiss() {
        guard let vc = presentedVC else { return }
        presentedVC = nil
        stateBox = nil
        vc.dismiss(animated: true)
    }

    private static func readDownloadedIds(dbFilename: String, table: String) -> Set<String> {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return []
        }
        let path = docs.appendingPathComponent("SQLite").appendingPathComponent(dbFilename).path
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let opened = db else {
            if let db { sqlite3_close(db) }
            return []
        }
        defer { sqlite3_close(opened) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(opened, "SELECT identifier FROM \(table)", -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        var out: Set<String> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let s = sqlite3_column_text(stmt, 0).map({ String(cString: $0) }) {
                out.insert(s)
            }
        }
        return out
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

@available(iOS 16.0, *)
private struct BayaanTranslationsSettingsView: View {
    @ObservedObject var state: BayaanTranslationsSettingsState
    let onEmit: ([String: Any]) -> Void
    let onClose: () -> Void

    @State private var deleteTarget: (kind: String, item: BayaanEditionItem)? = nil

    private var theme: BayaanNativeSheetTheme { state.theme }
    private var cardBg: Color {
        theme.isDarkMode ? Color.white.opacity(0.07) : Color.white
    }

    var body: some View {
        VStack(spacing: 0) {
            // Exact RN header: Back/Close + native segmented control (`Translations` | `Tafaseer`)
            HStack(spacing: bayaanMS(12)) {
                Button(action: onClose) {
                    Image(systemName: UIDevice.current.userInterfaceIdiom == .pad ? "xmark" : "chevron.left")
                        .font(.system(size: bayaanMS(15), weight: .semibold))
                        .foregroundStyle(theme.textColor)
                        .frame(width: bayaanMS(34), height: bayaanMS(34))
                        .background(Circle().fill(theme.textColor.opacity(0.06)))
                }
                .buttonStyle(.plain)

                Picker("Tab", selection: $state.activeTab) {
                    Text("Translations").tag(0)
                    Text("Tafaseer").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: bayaanMS(220))

                Spacer()
            }
            .padding(.horizontal, bayaanMS(16))
            .padding(.top, bayaanMS(10))
            .padding(.bottom, bayaanMS(10))

            if state.activeTab == 0 {
                translationsList
            } else {
                tafaseerList
            }
        }
        .background(theme.backgroundColor.ignoresSafeArea())
        .alert("Remove download?", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("Cancel", role: .cancel) { deleteTarget = nil }
            Button("Remove", role: .destructive) {
                if let target = deleteTarget {
                    confirmDelete(kind: target.kind, item: target.item)
                }
                deleteTarget = nil
            }
        } message: {
            Text("You can download \(deleteTarget?.item.englishName ?? "") again later.")
        }
        .alert("Notice", isPresented: Binding(
            get: { state.alertMessage != nil },
            set: { if !$0 { state.alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { state.alertMessage = nil }
        } message: {
            Text(state.alertMessage ?? "")
        }
    }

    // MARK: - Translations Tab

    private var translationsList: some View {
        let activeItem = state.translations.first(where: { $0.id == state.selectedTranslationId })
        let availableItems = state.translations
            .filter { $0.isDownloaded && $0.id != state.selectedTranslationId }
            .sorted { $0.englishName.localizedCaseInsensitiveCompare($1.englishName) == .orderedAscending }
        let notDownloaded = state.translations.filter { !$0.isDownloaded }
        let grouped = groupByLanguage(notDownloaded)

        return ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let activeItem {
                    metaHeader("Active translation", topPad: bayaanMS(8))
                    editionGroupCard(kind: "translation", items: [activeItem], activeId: state.selectedTranslationId)
                }

                if !availableItems.isEmpty {
                    metaHeader("Available", topPad: bayaanMS(22))
                    editionGroupCard(kind: "translation", items: availableItems, activeId: state.selectedTranslationId)
                }

                ForEach(grouped, id: \.code) { group in
                    langHeader(name: group.displayName, count: group.items.count)
                    editionGroupCard(kind: "translation", items: group.items, activeId: state.selectedTranslationId)
                }
            }
            .padding(.bottom, bayaanMS(34))
        }
    }

    // MARK: - Tafaseer Tab

    private var tafaseerList: some View {
        let activeItem = state.selectedTafseerId.flatMap { sel in
            state.tafaseer.first(where: { $0.id == sel && $0.isDownloaded })
        }
        let availableItems = state.tafaseer
            .filter { $0.isDownloaded && $0.id != activeItem?.id }
            .sorted { $0.englishName.localizedCaseInsensitiveCompare($1.englishName) == .orderedAscending }
        let notDownloaded = state.tafaseer.filter { !$0.isDownloaded }
        let grouped = groupByLanguage(notDownloaded)

        return ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let activeItem {
                    metaHeader("Active tafseer", topPad: bayaanMS(8))
                    editionGroupCard(kind: "tafseer", items: [activeItem], activeId: activeItem.id)
                }

                if !availableItems.isEmpty {
                    metaHeader("Available", topPad: bayaanMS(22))
                    editionGroupCard(kind: "tafseer", items: availableItems, activeId: activeItem?.id)
                }

                ForEach(grouped, id: \.code) { group in
                    langHeader(name: group.displayName, count: group.items.count)
                    editionGroupCard(kind: "tafseer", items: group.items, activeId: activeItem?.id)
                }
            }
            .padding(.bottom, bayaanMS(34))
        }
    }

    // MARK: - Shared List Components (`TranslationsContent.tsx`)

    private func metaHeader(_ title: String, topPad: CGFloat) -> some View {
        Text(title)
            .font(theme.manropeSemiBold(12))
            .foregroundStyle(theme.textColor.opacity(0.55))
            .padding(.horizontal, bayaanMS(34))
            .padding(.top, topPad)
            .padding(.bottom, bayaanMS(8))
    }

    private func langHeader(name: String, count: Int) -> some View {
        HStack(spacing: bayaanMS(6)) {
            Text(name)
                .font(theme.manropeSemiBold(12))
                .foregroundStyle(theme.textColor.opacity(0.55))
            Text("\(count)")
                .font(theme.manropeRegular(12))
                .foregroundStyle(theme.textColor.opacity(0.35))
        }
        .padding(.horizontal, bayaanMS(34))
        .padding(.top, bayaanMS(22))
        .padding(.bottom, bayaanMS(8))
    }

    private func editionGroupCard(kind: String, items: [BayaanEditionItem], activeId: String?) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                if idx > 0 {
                    Rectangle()
                        .fill(theme.textColor.opacity(0.14))
                        .frame(height: 0.5)
                        .padding(.horizontal, bayaanMS(18))
                }
                editionRow(kind: kind, item: item, isActive: item.id == activeId)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: bayaanMS(24), style: .continuous)
                .fill(cardBg)
        )
        .clipShape(RoundedRectangle(cornerRadius: bayaanMS(24), style: .continuous))
        .padding(.horizontal, bayaanMS(16))
    }

    private func editionRow(kind: String, item: BayaanEditionItem, isActive: Bool) -> some View {
        let isDownloading = (kind == "translation" ? state.downloadingTranslationId : state.downloadingTafseerId) == item.id
        let progress = kind == "translation" ? state.downloadingTranslationProgress : state.downloadingTafseerProgress
        let showSubtitle = item.name != item.englishName || isActive
        let subtitle = isActive ? item.languageDisplay : item.name

        return Button {
            handleTap(kind: kind, item: item)
        } label: {
            HStack(spacing: bayaanMS(10)) {
                VStack(alignment: .leading, spacing: bayaanMS(2)) {
                    Text(item.englishName)
                        .font(isActive ? theme.manropeBold(14) : theme.manropeSemiBold(14))
                        .foregroundStyle(theme.textColor)
                        .lineLimit(1)
                    if showSubtitle {
                        Text(subtitle)
                            .font(theme.manropeRegular(12))
                            .foregroundStyle(theme.textColor.opacity(0.50))
                            .lineLimit(1)
                    }
                }
                Spacer()

                if isDownloading {
                    HStack(spacing: bayaanMS(6)) {
                        ProgressView().scaleEffect(0.8)
                        Text("\(progress)%")
                            .font(theme.manropeMedium(12))
                            .foregroundStyle(theme.textTertiary)
                    }
                } else if item.isDownloaded {
                    HStack(spacing: bayaanMS(6)) {
                        if isActive {
                            Image(systemName: "checkmark")
                                .font(.system(size: bayaanMS(16), weight: .semibold))
                                .foregroundStyle(theme.textColor)
                        }
                        if !item.isBundled {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                deleteTarget = (kind, item)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .font(.system(size: bayaanMS(15)))
                                    .foregroundStyle(theme.textColor.opacity(0.25))
                                    .padding(bayaanMS(6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    Image(systemName: "arrow.down")
                        .font(.system(size: bayaanMS(15), weight: .medium))
                        .foregroundStyle(theme.textColor.opacity(0.35))
                }
            }
            .padding(.horizontal, bayaanMS(18))
            .padding(.vertical, bayaanMS(10))
            .frame(minHeight: bayaanMS(56))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func handleTap(kind: String, item: BayaanEditionItem) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if item.isDownloaded {
            if kind == "translation" {
                state.selectedTranslationId = item.id
                onEmit(["type": "selectTranslation", "identifier": item.id])
            } else {
                state.selectedTafseerId = item.id
                onEmit(["type": "selectTafseer", "identifier": item.id])
            }
        } else {
            let activeDownload = kind == "translation" ? state.downloadingTranslationId : state.downloadingTafseerId
            if activeDownload != nil {
                state.alertMessage = "A download is already in progress. Please wait for it to finish."
                return
            }
            if kind == "translation" {
                state.downloadingTranslationId = item.id
                state.downloadingTranslationProgress = 0
                onEmit(["type": "downloadTranslation", "identifier": item.id])
            } else {
                state.downloadingTafseerId = item.id
                state.downloadingTafseerProgress = 0
                onEmit(["type": "downloadTafseer", "identifier": item.id])
            }
        }
    }

    private func confirmDelete(kind: String, item: BayaanEditionItem) {
        if kind == "translation" {
            if let idx = state.translations.firstIndex(where: { $0.id == item.id }) {
                state.translations[idx].isDownloaded = false
            }
            if state.selectedTranslationId == item.id {
                state.selectedTranslationId = "saheeh"
            }
            onEmit(["type": "deleteTranslation", "identifier": item.id])
        } else {
            if let idx = state.tafaseer.firstIndex(where: { $0.id == item.id }) {
                state.tafaseer[idx].isDownloaded = false
            }
            if state.selectedTafseerId == item.id {
                state.selectedTafseerId = state.tafaseer.first(where: { $0.isDownloaded })?.id
            }
            onEmit(["type": "deleteTafseer", "identifier": item.id])
        }
    }

    private struct LangGroup {
        let code: String
        let displayName: String
        let items: [BayaanEditionItem]
    }

    private func groupByLanguage(_ items: [BayaanEditionItem]) -> [LangGroup] {
        var dict: [String: (String, [BayaanEditionItem])] = [:]
        for item in items {
            var entry = dict[item.language] ?? (item.languageDisplay, [])
            entry.1.append(item)
            dict[item.language] = entry
        }
        return dict.map { code, pair in
            LangGroup(
                code: code,
                displayName: pair.0,
                items: pair.1.sorted { $0.englishName.localizedCaseInsensitiveCompare($1.englishName) == .orderedAscending }
            )
        }
        .sorted { a, b in
            if a.code == "en" { return true }
            if b.code == "en" { return false }
            return a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
        }
    }
}
