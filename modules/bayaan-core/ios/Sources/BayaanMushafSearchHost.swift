import Foundation
import SwiftUI
import UIKit

// MARK: - Search Payload & Full-Screen Overlay Host (1:1 Match to MushafSearchView.tsx)

struct BayaanSearchRecentRead: Identifiable, Hashable {
    var id: String { "\(index):\(surahId):\(page)" }
    let index: Int
    let surahId: Int
    let surahName: String
    let page: Int
}

struct BayaanSearchBookmarkChip: Identifiable, Hashable {
    var id: String { verseKey }
    let verseKey: String
    let surahName: String
    let page: Int
}

struct BayaanMushafSearchPayload {
    let autoFocus: Bool
    let recentReads: [BayaanSearchRecentRead]
    let bookmarks: [BayaanSearchBookmarkChip]
    let surahStartPages: [Int: Int]
    let theme: BayaanNativeSheetTheme
}

@MainActor
final class BayaanMushafSearchHost: NSObject, UIAdaptivePresentationControllerDelegate {
    static let shared = BayaanMushafSearchHost()

    var onSearchAction: (([String: Any]) -> Void)?

    private weak var presentedVC: UIViewController?

    private override init() {
        super.init()
    }

    func present(raw: [String: Any]) {
        guard #available(iOS 16.0, *) else { return }
        BayaanFontRegistry.ensureRegistered()

        let autoFocus = (raw["autoFocus"] as? Bool) ?? false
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
        let rewayah = (raw["rewayah"] as? String) ?? "hafs"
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
            arabicFontSize: 22,
            rewayah: rewayah,
            wbwShowTranslation: true,
            wbwShowTransliteration: false,
            selectedTranslationId: translationId
        )

        let rawRecents = (raw["recentReads"] as? [[String: Any]]) ?? []
        let recentReads: [BayaanSearchRecentRead] = rawRecents.enumerated().compactMap { idx, item in
            guard let s = item["surahId"] as? Int, let p = item["page"] as? Int else { return nil }
            let name = (item["surahName"] as? String) ?? BayaanStudyDatabaseHost.shared.surahNameEnglish(s)
            return BayaanSearchRecentRead(index: idx, surahId: s, surahName: name, page: p)
        }

        let rawBookmarks = (raw["bookmarks"] as? [[String: Any]]) ?? []
        let bookmarks: [BayaanSearchBookmarkChip] = rawBookmarks.compactMap { item in
            guard let vk = item["verseKey"] as? String else { return nil }
            let page = (item["page"] as? Int) ?? BayaanStudyDatabaseHost.shared.pageForVerse(vk)
            let s = Int(vk.split(separator: ":").first ?? "1") ?? 1
            let name = (item["surahName"] as? String) ?? BayaanStudyDatabaseHost.shared.surahNameEnglish(s)
            return BayaanSearchBookmarkChip(verseKey: vk, surahName: name, page: page)
        }

        var startPages: [Int: Int] = [:]
        if let rawPages = raw["surahStartPages"] as? [String: Int] {
            for (k, v) in rawPages {
                if let s = Int(k) { startPages[s] = v }
            }
        }

        let payload = BayaanMushafSearchPayload(
            autoFocus: autoFocus,
            recentReads: recentReads,
            bookmarks: bookmarks,
            surahStartPages: startPages,
            theme: theme
        )

        if let existing = presentedVC, existing.presentingViewController != nil {
            existing.dismiss(animated: false) { [weak self] in
                self?.presentFresh(payload: payload, bgUIColor: bgUIColor)
            }
        } else {
            presentFresh(payload: payload, bgUIColor: bgUIColor)
        }
    }

    func dismiss() {
        guard let vc = presentedVC else { return }
        presentedVC = nil
        vc.dismiss(animated: true)
    }

    @available(iOS 16.0, *)
    private func presentFresh(payload: BayaanMushafSearchPayload, bgUIColor: UIColor) {
        guard let presenter = Self.topViewController() else { return }

        let view = BayaanMushafSearchView(
            payload: payload,
            onEmit: { [weak self] action in
                guard let self else { return }
                let vc = self.presentedVC
                self.presentedVC = nil
                vc?.dismiss(animated: true) {
                    self.onSearchAction?(action)
                }
            },
            onNonClosingEmit: { [weak self] action in
                self?.onSearchAction?(action)
            },
            onClose: { [weak self] in
                guard let self else { return }
                let vc = self.presentedVC
                self.presentedVC = nil
                vc?.dismiss(animated: true) {
                    self.onSearchAction?(["type": "closed"])
                }
            }
        )

        let hosting = UIHostingController(rootView: view)
        hosting.overrideUserInterfaceStyle = payload.theme.isDarkMode ? .dark : .light
        hosting.view.backgroundColor = bgUIColor

        // 1:1 Match to MushafSearchView.tsx:
        // Phone = full-screen overlay (NO pageSheet, NO grabber, NO dimmed gap at top)
        // iPad  = centered card modal (560x760)
        if UIDevice.current.userInterfaceIdiom == .pad {
            hosting.modalPresentationStyle = .formSheet
            hosting.preferredContentSize = CGSize(width: 560, height: 760)
        } else {
            hosting.modalPresentationStyle = .overFullScreen
            hosting.modalTransitionStyle = .crossDissolve
        }
        hosting.presentationController?.delegate = self
        self.presentedVC = hosting
        presenter.present(hosting, animated: true)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        presentedVC = nil
        onSearchAction?(["type": "closed"])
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

// MARK: - Search History Persistence (Matches RN mushaf_search_history)

private struct BayaanSearchHistoryEntry: Codable, Identifiable, Equatable {
    var id: String { "\(type):\(label):\(surahId ?? 0):\(page ?? 0):\(verseKey ?? "")" }
    let type: String // surah | verse | page | juz
    let label: String
    let surahId: Int?
    let page: Int?
    let verseKey: String?
    let flashPositions: [Int]?
}

private enum BayaanSearchHistoryStore {
    private static let key = "bayaan_native_mushaf_search_history_v1"
    private static let maxItems = 15

    static func load() -> [BayaanSearchHistoryEntry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([BayaanSearchHistoryEntry].self, from: data)
        else { return [] }
        return decoded
    }

    static func save(_ items: [BayaanSearchHistoryEntry]) {
        if let data = try? JSONEncoder().encode(Array(items.prefix(maxItems))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

// MARK: - 1:1 Pure SwiftUI MushafSearchView (Browse Mode + Search Mode)

@available(iOS 16.0, *)
private struct BayaanMushafSearchView: View {
    let payload: BayaanMushafSearchPayload
    let onEmit: ([String: Any]) -> Void
    let onNonClosingEmit: ([String: Any]) -> Void
    let onClose: () -> Void

    private enum SortOption: String, CaseIterable {
        case asc
        case desc
        case revelation

        var label: String {
            switch self {
            case .asc: return "Asc"
            case .desc: return "Desc"
            case .revelation: return "Rev"
            }
        }

        var iconName: String {
            switch self {
            case .asc: return "arrow.up"
            case .desc: return "arrow.down"
            case .revelation: return "calendar"
            }
        }
    }

    struct JuzSection: Identifiable {
        let id: String
        let juzNumber: Int
        let title: String
        let surahs: [SurahMeta]
    }

    struct CommandRowItem: Identifiable {
        let id: String
        let type: String // surah | verse | page | juz
        let primary: String
        let secondary: String
        let surahId: Int?
        let page: Int
        let verseKey: String?
    }

    struct QuranTextHitRow: Identifiable {
        var id: String { verseKey }
        let verseKey: String
        let surahName: String
        let pageNumber: Int
        let arabicWords: [BayaanDKWord]
        let matchedPositions: [Int]
    }

    struct RootMatchInfo: Hashable {
        let id: Int
        let root: String
        let words: Int
        let ayahs: Int
    }

    private let isTablet = UIDevice.current.userInterfaceIdiom == .pad

    @State private var isSearchMode: Bool
    @State private var query: String = ""
    @FocusState private var searchFocused: Bool
    @State private var sortOption: SortOption = .asc
    @State private var recentReads: [BayaanSearchRecentRead]
    @State private var searchHistory: [BayaanSearchHistoryEntry] = []

    @State private var allSurahs: [SurahMeta] = []
    @State private var allRoots: [RootMatchInfo] = []

    // Search results state
    @State private var commandRows: [CommandRowItem] = []
    @State private var activeRootQuery: RootMatchInfo? = nil
    @State private var rootSuggestion: RootMatchInfo? = nil
    @State private var arabicHits: [QuranTextHitRow] = []
    @State private var arabicAyahCount: Int = 0
    @State private var arabicOccCount: Int = 0
    @State private var isSearchingQuran: Bool = false
    @State private var visibleArabicLimit: Int = 25
    @State private var searchGen: Int = 0

    init(
        payload: BayaanMushafSearchPayload,
        onEmit: @escaping ([String: Any]) -> Void,
        onNonClosingEmit: @escaping ([String: Any]) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.payload = payload
        self.onEmit = onEmit
        self.onNonClosingEmit = onNonClosingEmit
        self.onClose = onClose
        _isSearchMode = State(initialValue: payload.autoFocus)
        _recentReads = State(initialValue: payload.recentReads)
    }

    private var theme: BayaanNativeSheetTheme { payload.theme }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasArabicQuery: Bool {
        trimmedQuery.unicodeScalars.contains { $0.value >= 0x0600 && $0.value <= 0x06FF }
    }

    private var sortedSurahs: [SurahMeta] {
        switch sortOption {
        case .asc: return allSurahs.sorted { $0.id < $1.id }
        case .desc: return allSurahs.sorted { $0.id > $1.id }
        case .revelation: return allSurahs.sorted { $0.revelationOrder < $1.revelationOrder }
        }
    }

    private var juzSections: [JuzSection] {
        var sections: [JuzSection] = []
        for s in sortedSurahs {
            let juz = BayaanSurahGlyphs.juzForSurah(Int(s.id))
            if let last = sections.last, last.juzNumber == juz {
                sections[sections.count - 1] = JuzSection(
                    id: last.id,
                    juzNumber: juz,
                    title: last.title,
                    surahs: last.surahs + [s]
                )
            } else {
                sections.append(JuzSection(
                    id: "juz-\(juz)-\(sections.count)",
                    juzNumber: juz,
                    title: BayaanSurahGlyphs.juzName(juz).uppercased(),
                    surahs: [s]
                ))
            }
        }
        return sections
    }

    var body: some View {
        ZStack {
            theme.backgroundColor.ignoresSafeArea()

            // ================================================================
            // BROWSE MODE (Exact 1:1 MushafSearchView Browse Layer)
            // ================================================================
            browseModeView
                .opacity(isSearchMode ? 0 : 1)
                .allowsHitTesting(!isSearchMode)

            // ================================================================
            // SEARCH MODE (Exact 1:1 MushafSearchView Search Layer)
            // ================================================================
            searchModeView
                .background(theme.backgroundColor.ignoresSafeArea())
                .opacity(isSearchMode ? 1 : 0)
                .allowsHitTesting(isSearchMode)
        }
        .onAppear {
            loadReferenceData()
            searchHistory = BayaanSearchHistoryStore.load()
            if payload.autoFocus {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    searchFocused = true
                }
            }
        }
        .onChange(of: query) { nextValue in
            runSearch(nextValue)
        }
    }

    // MARK: - Browse Mode (Exact 1:1 Layout & Styling)

    @ViewBuilder
    private var browseModeView: some View {
        VStack(spacing: 0) {
            // Browse Header: `<` back button (44x44) + inactive search bar (NO Done button!)
            HStack(spacing: bayaanMS(4)) {
                Button(action: onClose) {
                    Image(systemName: isTablet ? "xmark" : "chevron.left")
                        .font(.system(size: bayaanMS(20), weight: .regular))
                        .foregroundStyle(theme.textColor.opacity(0.6))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // Inactive Search Bar Tap Target
                Button {
                    enterSearchMode()
                } label: {
                    HStack(spacing: bayaanMS(8)) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: bayaanMS(15), weight: .medium))
                            .foregroundStyle(theme.textSecondary.opacity(0.25))
                            .padding(.leading, bayaanMS(6))
                        Text("Search surahs, ayahs, pages, or juz…")
                            .font(theme.manropeMedium(16))
                            .foregroundStyle(theme.textColor.opacity(0.35))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, bayaanMS(12))
                    .frame(height: bayaanMS(42))
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                            .fill(theme.subtle)
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                    .strokeBorder(theme.subtleBorder, lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, bayaanMS(10))
            .padding(.bottom, bayaanMS(6))
            .padding(.horizontal, bayaanMS(12))

            // Main Browse ScrollView with Sticky Juz Headers
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // 1. RECENT READS (Exact RecentReadChips)
                    if !recentReads.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                Text("RECENT READS")
                                    .font(theme.manropeSemiBold(10.5))
                                    .tracking(1.0)
                                    .foregroundStyle(theme.textSecondary.opacity(0.5))
                                    .padding(.leading, bayaanMS(16))
                                Spacer()
                                Button {
                                    recentReads = []
                                    onNonClosingEmit(["type": "clearRecentReads"])
                                } label: {
                                    Text("Clear")
                                        .font(theme.manropeSemiBold(12))
                                        .foregroundStyle(theme.textSecondary.opacity(0.45))
                                        .padding(.vertical, bayaanMS(4))
                                        .padding(.horizontal, bayaanMS(4))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.trailing, bayaanMS(16))
                            .padding(.top, bayaanMS(4))
                            .padding(.bottom, bayaanMS(8))

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: bayaanMS(8)) {
                                    ForEach(recentReads) { item in
                                        Button {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            onEmit([
                                                "type": "resumeChain",
                                                "index": item.index,
                                                "page": item.page,
                                            ])
                                        } label: {
                                            VStack(alignment: .leading, spacing: bayaanMS(2)) {
                                                Text(item.surahName)
                                                    .font(theme.manropeSemiBold(13))
                                                    .foregroundStyle(theme.textColor)
                                                Text("Page \(item.page)")
                                                    .font(theme.manropeMedium(11))
                                                    .foregroundStyle(theme.textSecondary.opacity(0.5))
                                            }
                                            .padding(.vertical, bayaanMS(10))
                                            .padding(.horizontal, bayaanMS(14))
                                            .background(
                                                RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                                    .fill(theme.textColor.opacity(0.05))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                                            .strokeBorder(theme.hairline, lineWidth: 1)
                                                    )
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, bayaanMS(16))
                            }
                        }
                        .padding(.top, bayaanMS(4))
                    }

                    // 2. BOOKMARKS (Exact BookmarkChips.tsx)
                    if !payload.bookmarks.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("BOOKMARKS")
                                .font(theme.manropeSemiBold(10.5))
                                .tracking(1.0)
                                .foregroundStyle(theme.textTertiary)
                                .padding(.top, bayaanMS(12))
                                .padding(.bottom, bayaanMS(8))
                                .padding(.horizontal, bayaanMS(16))

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: bayaanMS(8)) {
                                    ForEach(payload.bookmarks) { bm in
                                        Button {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            onEmit([
                                                "type": "navigateToVerse",
                                                "verseKey": bm.verseKey,
                                                "page": bm.page,
                                                "flashPositions": [],
                                            ])
                                        } label: {
                                            HStack(spacing: bayaanMS(6)) {
                                                Image(systemName: "bookmark")
                                                    .font(.system(size: bayaanMS(12), weight: .regular))
                                                    .foregroundStyle(theme.textSecondary)
                                                Text("\(bm.surahName) \(bm.verseKey)")
                                                    .font(theme.manropeMedium(12))
                                                    .foregroundStyle(theme.textColor)
                                                    .lineLimit(1)
                                            }
                                            .padding(.horizontal, bayaanMS(14))
                                            .padding(.vertical, bayaanMS(10))
                                            .background(
                                                RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                                    .fill(theme.textColor.opacity(0.05))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: bayaanMS(10), style: .continuous)
                                                            .strokeBorder(theme.hairline, lineWidth: 1)
                                                    )
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, bayaanMS(16))
                            }
                        }
                    }

                    // 3. Sort Bar (Left-aligned ↑ Asc | ↓ Desc | 📅 Rev)
                    HStack(spacing: bayaanMS(8)) {
                        ForEach(SortOption.allCases, id: \.self) { opt in
                            let isActive = sortOption == opt
                            Button {
                                sortOption = opt
                            } label: {
                                HStack(spacing: bayaanMS(4)) {
                                    Image(systemName: opt.iconName)
                                        .font(.system(size: bayaanMS(13), weight: .medium))
                                        .foregroundStyle(isActive ? theme.textColor : theme.textSecondary)
                                    Text(opt.label)
                                        .font(theme.manropeSemiBold(12))
                                        .foregroundStyle(isActive ? theme.textColor : theme.textSecondary)
                                }
                                .padding(.horizontal, bayaanMS(8))
                                .padding(.vertical, bayaanMS(6))
                                .background(
                                    RoundedRectangle(cornerRadius: bayaanMS(16), style: .continuous)
                                        .fill(isActive ? theme.textColor.opacity(0.10) : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, bayaanMS(16))
                    .padding(.top, bayaanMS(12))
                    .padding(.bottom, bayaanMS(4))

                    // 4. Surah List with Sticky Juz Headers (`SurahItem` 1:1)
                    if sortOption == .revelation {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(sortedSurahs, id: \.id) { surah in
                                surahItemRow(surah)
                            }
                        }
                        .padding(.bottom, bayaanMS(40))
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                            ForEach(juzSections) { section in
                                Section {
                                    ForEach(section.surahs, id: \.id) { surah in
                                        surahItemRow(surah)
                                    }
                                } header: {
                                    HStack {
                                        Text(section.title)
                                            .font(theme.manropeSemiBold(12))
                                            .tracking(0.8)
                                            .foregroundStyle(theme.textSecondary)
                                        Spacer()
                                    }
                                    .padding(.horizontal, bayaanMS(16))
                                    .padding(.top, bayaanMS(14))
                                    .padding(.bottom, bayaanMS(6))
                                    .background(theme.backgroundColor)
                                }
                            }
                        }
                        .padding(.bottom, bayaanMS(40))
                    }
                }
            }
        }
    }

    /// Exact 1:1 SwiftUI translation of `components/SurahItem.tsx`!
    @ViewBuilder
    private func surahItemRow(_ surah: SurahMeta) -> some View {
        let isMakkah = surah.revelationPlace == .makkah
        let glyph = BayaanSurahGlyphs.glyph(for: Int(surah.id))
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onEmit(["type": "navigateToSurah", "surahId": Int(surah.id)])
        } label: {
            HStack(spacing: 0) {
                // Ornamental Arabic Surah Name Glyph (`surah_names.ttf` / `icomoon`)
                ZStack {
                    if !glyph.isEmpty {
                        Text(glyph)
                            .font(theme.surahGlyphFont(20))
                            .foregroundStyle(theme.textColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    } else {
                        Text(surah.nameArabic)
                            .font(theme.scheherazade(16, bold: true))
                            .foregroundStyle(theme.textColor)
                            .lineLimit(1)
                    }
                }
                .frame(width: bayaanMS(60), height: bayaanMS(45), alignment: .center)
                .padding(.trailing, bayaanMS(4))

                // Surah Title + Meaning + Revelation Badge
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(surah.id). \(surah.name)")
                        .font(theme.manropeBold(13))
                        .foregroundStyle(theme.textColor)
                        .lineLimit(1)

                    Text(surah.translatedNameEnglish)
                        .font(theme.manropeMedium(11))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .padding(.bottom, bayaanMS(3))

                    HStack(spacing: bayaanMS(3)) {
                        if isMakkah {
                            BayaanIcons.Makkah(size: bayaanMS(13), color: theme.textSecondary)
                        } else {
                            BayaanIcons.Madinah(size: bayaanMS(13), color: theme.textSecondary)
                        }
                        Text(isMakkah ? "Makkah" : "Madinah")
                            .font(theme.manropeMedium(9))
                            .foregroundStyle(theme.textSecondary)
                    }
                    .padding(.horizontal, bayaanMS(5))
                    .padding(.vertical, bayaanMS(1))
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(3), style: .continuous)
                            .fill(theme.cardColor.opacity(0.8))
                            .overlay(
                                RoundedRectangle(cornerRadius: bayaanMS(3), style: .continuous)
                                    .strokeBorder(theme.borderColor.opacity(0.1), lineWidth: 1)
                            )
                    )
                }
                .padding(.leading, bayaanMS(4))

                Spacer(minLength: 0)
            }
            .padding(.vertical, bayaanMS(8))
            .padding(.leading, bayaanMS(12))
            .padding(.trailing, bayaanMS(12))
            .background(theme.backgroundColor)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Search Mode (Exact 1:1 `SearchInput` + History + `SearchResultRow` + `QuranResultRowView`)

    @ViewBuilder
    private var searchModeView: some View {
        VStack(spacing: 0) {
            // Active SearchInput (`components/SearchInput.tsx`)
            HStack(spacing: bayaanMS(8)) {
                HStack(spacing: bayaanMS(8)) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: bayaanMS(15), weight: .medium))
                        .foregroundStyle(theme.textSecondary.opacity(0.8))
                        .padding(.leading, bayaanMS(6))

                    TextField(
                        "",
                        text: $query,
                        prompt: Text("Search surahs, ayahs, pages, or juz…")
                            .foregroundColor(theme.textColor.opacity(0.6))
                    )
                    .font(theme.manropeMedium(16))
                    .foregroundStyle(theme.textColor)
                    .focused($searchFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)

                    if !query.isEmpty {
                        Button {
                            query = ""
                            activeRootQuery = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: bayaanMS(14), weight: .medium))
                                .foregroundStyle(theme.textSecondary)
                                .padding(.leading, bayaanMS(4))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, bayaanMS(12))
                .frame(height: bayaanMS(40))
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                        .fill(theme.subtle)
                        .overlay(
                            RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                .strokeBorder(theme.subtleBorder, lineWidth: 1)
                        )
                )

                Button {
                    exitSearchMode()
                } label: {
                    Text("Cancel")
                        .font(theme.manropeMedium(14))
                        .foregroundStyle(theme.textColor.opacity(0.8))
                        .padding(.vertical, bayaanMS(4))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, bayaanMS(16))
            .padding(.top, bayaanMS(10))
            .padding(.bottom, bayaanMS(4))

            // Search Body
            if trimmedQuery.isEmpty {
                searchEmptyOrHistoryView
            } else if let root = activeRootQuery {
                BayaanRootSearchView(
                    rootText: root.root,
                    initialLemma: nil,
                    theme: theme,
                    onSelectVerse: { vk, page, positions in
                        let s = Int(vk.split(separator: ":").first ?? "1") ?? 1
                        let sName = BayaanStudyDatabaseHost.shared.surahNameEnglish(s)
                        recordHistory(BayaanSearchHistoryEntry(
                            type: "verse",
                            label: "\(sName) \(vk)",
                            surahId: s,
                            page: page,
                            verseKey: vk,
                            flashPositions: positions
                        ))
                        onEmit([
                            "type": "navigateToVerse",
                            "verseKey": vk,
                            "page": page,
                            "flashPositions": positions,
                        ])
                    }
                )
                .padding(.horizontal, bayaanMS(16))
            } else {
                searchResultsListView
            }
        }
    }

    @ViewBuilder
    private var searchEmptyOrHistoryView: some View {
        ScrollView(.vertical, showsIndicators: false) {
            if !searchHistory.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Recent searches")
                            .font(theme.manropeBold(17))
                            .foregroundStyle(theme.textColor)
                        Spacer()
                        Button {
                            searchHistory = []
                            BayaanSearchHistoryStore.clear()
                        } label: {
                            Text("Clear")
                                .font(theme.manropeSemiBold(13))
                                .foregroundStyle(theme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, bayaanMS(16))
                    .padding(.bottom, bayaanMS(12))

                    ForEach(searchHistory) { item in
                        Button {
                            handleHistoryTap(item)
                        } label: {
                            HStack(spacing: bayaanMS(14)) {
                                Image(systemName: "clock")
                                    .font(.system(size: bayaanMS(15)))
                                    .foregroundStyle(theme.textSecondary.opacity(0.35))
                                Text(item.label)
                                    .font(theme.manropeMedium(15))
                                    .foregroundStyle(theme.textColor.opacity(0.85))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .frame(height: bayaanMS(48))
                            .padding(.horizontal, bayaanMS(16))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, bayaanMS(8))
                .padding(.bottom, bayaanMS(40))
            } else {
                VStack(spacing: bayaanMS(5)) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: bayaanMS(34), weight: .regular))
                        .foregroundStyle(theme.textSecondary.opacity(0.12))
                    Text("Search the Mushaf")
                        .font(theme.manropeSemiBold(15))
                        .foregroundStyle(theme.textSecondary.opacity(0.35))
                        .padding(.top, bayaanMS(14))
                    Text("Find words of the Quran, surahs, pages, or juz")
                        .font(theme.manropeMedium(12.5))
                        .foregroundStyle(theme.textSecondary.opacity(0.20))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 140)
            }
        }
        .scrollDismissesKeyboard(.immediately)
    }

    @ViewBuilder
    private var searchResultsListView: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 0) {
                // 1. Flat 52pt SearchResultRows (Surah / Verse / Juz / Page)
                ForEach(commandRows) { item in
                    Button {
                        handleCommandTap(item)
                    } label: {
                        HStack(spacing: bayaanMS(14)) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: bayaanMS(15)))
                                .foregroundStyle(theme.textSecondary.opacity(0.30))
                            VStack(alignment: .leading, spacing: bayaanMS(2)) {
                                Text(item.primary)
                                    .font(theme.manropeMedium(15))
                                    .foregroundStyle(theme.textColor)
                                    .lineLimit(1)
                                Text(item.secondary)
                                    .font(theme.manropeRegular(12))
                                    .foregroundStyle(theme.textSecondary.opacity(0.45))
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .frame(height: bayaanMS(52))
                        .padding(.horizontal, bayaanMS(16))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                // 2. Root Suggestion row (`QuranResultRowView.RootSuggestion`)
                if let root = rootSuggestion {
                    Button {
                        searchFocused = false
                        activeRootQuery = root
                    } label: {
                        HStack(spacing: bayaanMS(12)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Root \(root.root)")
                                    .font(theme.manropeSemiBold(15))
                                    .foregroundStyle(theme.textColor)
                                Text("Every word from this root")
                                    .font(theme.manropeMedium(13))
                                    .foregroundStyle(theme.secondary80)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: bayaanMS(15), weight: .medium))
                                .foregroundStyle(theme.textColor.opacity(0.7))
                        }
                        .frame(minHeight: 44)
                        .padding(.horizontal, bayaanMS(16))
                        .padding(.vertical, bayaanMS(10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                // 3. Loading indicator while Rust Quran search runs
                if isSearchingQuran && arabicHits.isEmpty {
                    HStack(spacing: bayaanMS(8)) {
                        ProgressView().tint(theme.textSecondary)
                        Text("Searching the Quran…")
                            .font(theme.manropeMedium(13))
                            .foregroundStyle(theme.secondary80)
                    }
                    .padding(.horizontal, bayaanMS(16))
                    .padding(.vertical, bayaanMS(16))
                }

                // 4. Ayahs section header + flat `VerseHitRow`s (`QuranResultRowView.tsx`)
                if !arabicHits.isEmpty {
                    VStack(alignment: .leading, spacing: bayaanMS(6)) {
                        HStack(alignment: .firstTextBaseline, spacing: bayaanMS(8)) {
                            Text("AYAHS")
                                .font(theme.manropeSemiBold(12))
                                .tracking(0.5)
                                .foregroundStyle(theme.secondary80)
                            Spacer()
                            Text("\(arabicAyahCount) \(arabicAyahCount == 1 ? "ayah" : "ayahs") · \(arabicOccCount) \(arabicOccCount == 1 ? "match" : "matches")")
                                .font(theme.manropeMedium(13))
                                .foregroundStyle(theme.secondary80)
                        }
                        if theme.rewayah != "hafs" {
                            Text("Searched in the Hafs text")
                                .font(theme.manropeMedium(13))
                                .foregroundStyle(theme.textColor)
                        }
                    }
                    .padding(.horizontal, bayaanMS(16))
                    .padding(.top, bayaanMS(20))
                    .padding(.bottom, bayaanMS(6))

                    ForEach(arabicHits.prefix(visibleArabicLimit)) { hit in
                        Button {
                            recordHistory(BayaanSearchHistoryEntry(
                                type: "verse",
                                label: "\(hit.surahName) \(hit.verseKey)",
                                surahId: Int(hit.verseKey.split(separator: ":").first ?? "1"),
                                page: hit.pageNumber,
                                verseKey: hit.verseKey,
                                flashPositions: hit.matchedPositions
                            ))
                            onEmit([
                                "type": "navigateToVerse",
                                "verseKey": hit.verseKey,
                                "page": hit.pageNumber,
                                "flashPositions": hit.matchedPositions,
                            ])
                        } label: {
                            VStack(alignment: .leading, spacing: bayaanMS(6)) {
                                HStack(spacing: bayaanMS(8)) {
                                    Text("\(hit.surahName) \(hit.verseKey)")
                                        .font(theme.manropeSemiBold(14))
                                        .foregroundStyle(theme.textColor)
                                        .lineLimit(1)
                                    Spacer()
                                    if hit.matchedPositions.count > 1 {
                                        Text("\(hit.matchedPositions.count) matches")
                                            .font(theme.manropeMedium(11))
                                            .foregroundStyle(theme.textColor)
                                            .padding(.horizontal, bayaanMS(8))
                                            .padding(.vertical, bayaanMS(2))
                                            .background(
                                                RoundedRectangle(cornerRadius: bayaanMS(8), style: .continuous)
                                                    .fill(theme.subtleBorder)
                                            )
                                    }
                                }
                                Text(highlightedArabicHit(hit))
                                    .font(theme.quranWord(bayaanMS(22)))
                                    .multilineTextAlignment(.trailing)
                                    .lineSpacing(6)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                    .environment(\.layoutDirection, .rightToLeft)
                            }
                            .padding(.horizontal, bayaanMS(16))
                            .padding(.vertical, bayaanMS(12))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if arabicHits.count > visibleArabicLimit {
                        let rem = min(arabicHits.count - visibleArabicLimit, 25)
                        Button {
                            visibleArabicLimit += 25
                        } label: {
                            Text("Show \(rem) more")
                                .font(theme.manropeSemiBold(14))
                                .foregroundStyle(theme.textColor)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                                        .fill(theme.subtle)
                                )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, bayaanMS(16))
                        .padding(.vertical, bayaanMS(8))
                    }
                }

                // 5. Empty State when nothing matched
                if !isSearchingQuran && commandRows.isEmpty && rootSuggestion == nil && arabicHits.isEmpty {
                    VStack(spacing: bayaanMS(5)) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: bayaanMS(34), weight: .regular))
                            .foregroundStyle(theme.textSecondary.opacity(0.12))
                        Text("No results")
                            .font(theme.manropeSemiBold(15))
                            .foregroundStyle(theme.textSecondary.opacity(0.35))
                            .padding(.top, bayaanMS(14))
                        if hasArabicQuery {
                            Text("Try fewer words or another spelling")
                                .font(theme.manropeMedium(12.5))
                                .foregroundStyle(theme.textSecondary.opacity(0.20))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 140)
                }
            }
            .padding(.top, bayaanMS(8))
            .padding(.bottom, bayaanMS(40))
        }
        .scrollDismissesKeyboard(.immediately)
    }

    // MARK: - Mode Transitions & Handlers

    private func enterSearchMode() {
        withAnimation(.easeInOut(duration: 0.18)) {
            isSearchMode = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            searchFocused = true
        }
    }

    private func exitSearchMode() {
        searchFocused = false
        if payload.autoFocus {
            onClose()
            return
        }
        query = ""
        activeRootQuery = nil
        withAnimation(.easeInOut(duration: 0.18)) {
            isSearchMode = false
        }
    }

    private func handleCommandTap(_ item: CommandRowItem) {
        searchFocused = false
        recordHistory(BayaanSearchHistoryEntry(
            type: item.type,
            label: item.primary,
            surahId: item.surahId,
            page: item.page,
            verseKey: item.verseKey,
            flashPositions: nil
        ))
        switch item.type {
        case "surah":
            if let s = item.surahId {
                onEmit(["type": "navigateToSurah", "surahId": s])
            }
        case "verse":
            if let vk = item.verseKey {
                onEmit(["type": "navigateToVerse", "verseKey": vk, "page": item.page, "flashPositions": []])
            }
        default:
            onEmit(["type": "navigateToPage", "page": item.page])
        }
    }

    private func handleHistoryTap(_ item: BayaanSearchHistoryEntry) {
        searchFocused = false
        if let vk = item.verseKey, let p = item.page {
            onEmit([
                "type": "navigateToVerse",
                "verseKey": vk,
                "page": p,
                "flashPositions": item.flashPositions ?? [],
            ])
        } else if let s = item.surahId, item.type == "surah" {
            onEmit(["type": "navigateToSurah", "surahId": s])
        } else if let p = item.page {
            onEmit(["type": "navigateToPage", "page": p])
        }
    }

    private func recordHistory(_ entry: BayaanSearchHistoryEntry) {
        var next = searchHistory.filter { $0.id != entry.id }
        next.insert(entry, at: 0)
        searchHistory = Array(next.prefix(15))
        BayaanSearchHistoryStore.save(searchHistory)
    }

    private func highlightedArabicHit(_ hit: QuranTextHitRow) -> AttributedString {
        let matched = Set(hit.matchedPositions)
        let hlBg = theme.textColor.opacity(theme.isDarkMode ? 0.22 : 0.25)
        var out = AttributedString()
        for (i, w) in hit.arabicWords.enumerated() {
            var seg = AttributedString(i == 0 ? w.text : " " + w.text)
            seg.foregroundColor = theme.textColor
            if matched.contains(w.position) {
                seg.backgroundColor = hlBg
            }
            out.append(seg)
        }
        return out
    }

    // MARK: - Rust Data & Search Execution

    private func loadReferenceData() {
        DispatchQueue.global(qos: .userInitiated).async {
            let surahs = BayaanStudyDatabaseHost.shared.allSurahs()
            DispatchQueue.main.async {
                self.allSurahs = surahs
            }
        }
        BayaanCoreEngineHost.shared.getQuranRootsAsync { raw in
            let parsed: [RootMatchInfo] = raw.compactMap { r in
                guard let id = r["id"] as? Int, let root = r["root"] as? String else { return nil }
                return RootMatchInfo(
                    id: id,
                    root: root,
                    words: (r["words"] as? Int) ?? 0,
                    ayahs: (r["ayahs"] as? Int) ?? 0
                )
            }
            DispatchQueue.main.async {
                self.allRoots = parsed
            }
        }
    }

    private func runSearch(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        searchGen &+= 1
        let gen = searchGen
        visibleArabicLimit = 25
        activeRootQuery = nil

        guard !q.isEmpty else {
            commandRows = []
            rootSuggestion = nil
            arabicHits = []
            isSearchingQuran = false
            return
        }

        // 1. Instant command rows (matching MushafSearchView parseSearchQuery)
        var cmds: [CommandRowItem] = []
        let lower = q.lowercased()

        // Explicit "root ..." query
        if lower.hasPrefix("root ") || q.hasPrefix("جذر ") {
            let rootPart = String(q.dropFirst(lower.hasPrefix("root ") ? 5 : 4)).trimmingCharacters(in: .whitespacesAndNewlines)
            let compact = rootPart.filter { !$0.isWhitespace }
            let spaced = compact.map(String.init).joined(separator: " ")
            if let match = allRoots.first(where: { $0.root == rootPart || $0.root == spaced || $0.root.replacingOccurrences(of: " ", with: "") == compact }) {
                activeRootQuery = match
                commandRows = []
                rootSuggestion = nil
                arabicHits = []
                isSearchingQuran = false
                return
            }
        }

        // Plain integer -> Surah, Juz, Page (matches parseSearchQuery §4)
        if let num = Int(q), q.allSatisfy(\.isNumber) {
            if num >= 1 && num <= 114, let s = allSurahs.first(where: { Int($0.id) == num }) {
                let p = payload.surahStartPages[num] ?? Int(s.startPage)
                cmds.append(CommandRowItem(
                    id: "surah-\(num)",
                    type: "surah",
                    primary: s.name,
                    secondary: "Surah \(num) · \(s.translatedNameEnglish)",
                    surahId: num,
                    page: p,
                    verseKey: nil
                ))
            }
            if num >= 1 && num <= 30 {
                let p = Self.juzStartPages[num - 1]
                cmds.append(CommandRowItem(
                    id: "juz-\(num)",
                    type: "juz",
                    primary: "Juz \(num)",
                    secondary: "Page \(p)",
                    surahId: nil,
                    page: p,
                    verseKey: nil
                ))
            }
            if num >= 1 && num <= 604 {
                cmds.append(CommandRowItem(
                    id: "page-\(num)",
                    type: "page",
                    primary: "Page \(num)",
                    secondary: "",
                    surahId: nil,
                    page: num,
                    verseKey: nil
                ))
            }
            commandRows = cmds
            rootSuggestion = nil
            arabicHits = []
            isSearchingQuran = false
            return
        }

        // Verse key pattern "2:255"
        let colonParts = q.split(separator: ":")
        if colonParts.count == 2,
           let sNum = Int(colonParts[0]),
           let aNum = Int(colonParts[1]),
           sNum >= 1 && sNum <= 114,
           let s = allSurahs.first(where: { Int($0.id) == sNum }),
           aNum >= 1 && aNum <= Int(s.versesCount) {
            let vk = "\(sNum):\(aNum)"
            let p = BayaanStudyDatabaseHost.shared.pageForVerse(vk)
            cmds.append(CommandRowItem(
                id: "verse-\(vk)",
                type: "verse",
                primary: "\(s.name) \(vk)",
                secondary: "Page \(p)",
                surahId: sNum,
                page: p,
                verseKey: vk
            ))
        }

        // Matching Surahs by name / meaning / Arabic name
        let matchingSurahs = allSurahs.filter { s in
            s.name.lowercased().contains(lower)
            || s.translatedNameEnglish.lowercased().contains(lower)
            || s.nameArabic.contains(q)
        }
        for s in matchingSurahs.prefix(10) {
            let p = payload.surahStartPages[Int(s.id)] ?? Int(s.startPage)
            cmds.append(CommandRowItem(
                id: "surah-\(s.id)",
                type: "surah",
                primary: s.name,
                secondary: "Surah \(s.id) · \(s.translatedNameEnglish)",
                surahId: Int(s.id),
                page: p,
                verseKey: nil
            ))
        }

        commandRows = cmds

        // 2. Arabic Quran Text Search (Compiled Rust Engine, 0.11ms!) + Root Suggestion
        if hasArabicQuery {
            let compactQ = q.filter { !$0.isWhitespace }
            let spacedQ = compactQ.map(String.init).joined(separator: " ")
            // Direct spaced root query (e.g. "ر ح م")
            let tokens = q.split(separator: " ")
            if tokens.count >= 3 && tokens.allSatisfy({ $0.count == 1 }),
               let exactRoot = allRoots.first(where: { $0.root == spacedQ }) {
                activeRootQuery = exactRoot
                commandRows = []
                rootSuggestion = nil
                arabicHits = []
                isSearchingQuran = false
                return
            }

            rootSuggestion = allRoots.first(where: {
                $0.root == q || $0.root == spacedQ || $0.root.replacingOccurrences(of: " ", with: "") == compactQ
            })

            isSearchingQuran = true
            BayaanCoreEngineHost.shared.searchQuranTextStructuredAsync(query: q, limit: 200) { res in
                let rawHits = (res["hits"] as? [[String: Any]]) ?? []
                let ayahCount = (res["ayahCount"] as? Int) ?? rawHits.count
                let occCount = (res["occurrenceCount"] as? Int) ?? 0
                let studyHost = BayaanStudyDatabaseHost.shared
                let rows: [QuranTextHitRow] = rawHits.prefix(120).compactMap { h in
                    guard let vk = h["verseKey"] as? String else { return nil }
                    let s = Int(vk.split(separator: ":").first ?? "1") ?? 1
                    var matched: [Int] = []
                    if let matches = h["matches"] as? [[String: Any]] {
                        for m in matches {
                            if let pos = m["position"] as? Int, let len = m["length"] as? Int {
                                for p in pos..<(pos + max(1, len)) {
                                    matched.append(p)
                                }
                            }
                        }
                    }
                    return QuranTextHitRow(
                        verseKey: vk,
                        surahName: studyHost.surahNameEnglish(s),
                        pageNumber: studyHost.pageForVerse(vk),
                        arabicWords: studyHost.getDKWords(verseKey: vk, rewayah: "hafs"),
                        matchedPositions: matched
                    )
                }

                DispatchQueue.main.async {
                    guard self.searchGen == gen else { return }
                    self.arabicHits = rows
                    self.arabicAyahCount = ayahCount
                    self.arabicOccCount = occCount
                    self.isSearchingQuran = false
                }
            }
        } else {
            rootSuggestion = nil
            arabicHits = []
            isSearchingQuran = false
        }
    }

    private static let juzStartPages: [Int] = [
        1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
        201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
        402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
    ]
}
