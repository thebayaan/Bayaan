import Foundation
import SwiftUI
import UIKit

// MARK: - Standalone Native Mushaf State Store (100% Swift + Rust, Zero React Native)

struct BayaanNativeRecentRead: Codable, Equatable, Identifiable {
    var id: String { "\(surahId):\(page)" }
    let surahId: Int
    let surahName: String
    let page: Int
}

struct BayaanMushafLayoutMetrics {
    let screenWidth: CGFloat
    let screenHeight: CGFloat
    let pageWidth: CGFloat
    let pageOffsetX: CGFloat
    let facingGap: CGFloat
    let contentWidth: CGFloat
    let contentHeight: CGFloat
    let baseLineHeight: CGFloat
    let paddingHorizontal: CGFloat
    let paddingTop: CGFloat
    let paddingBottom: CGFloat
    let labelTop: CGFloat
    let pageNumberBottom: CGFloat
    let facingPages: Bool
    let centerShortPages: Bool
    let symmetricEdges: Bool

    /// 1:1 port of `Bayaan/components/mushaf/constants.ts` (`getMushafLayout` + `getPageLabelOffsets`).
    static func compute(
        size: CGSize,
        safeAreaInsets: UIEdgeInsets,
        isBookLayout: Bool,
        isVertical: Bool = false
    ) -> BayaanMushafLayoutMetrics {
        let width = max(320, size.width)
        let height = max(480, size.height)
        let insetTop = safeAreaInsets.top
        let insetBottom = safeAreaInsets.bottom
        let isTablet = UIDevice.current.userInterfaceIdiom == .pad
        let landscape = width >= height
        let compact = height < 700
        let linesPerPage: CGFloat = 15

        let basePaddingHorizontal: CGFloat = compact ? 4 : 8
        let basePaddingTop: CGFloat = compact ? 95 : 130
        let basePaddingBottom: CGFloat = compact ? 70 : 100
        let minLabelGutter: CGFloat = 35 + 8

        let paddingTop: CGFloat
        let paddingBottom: CGFloat
        if isTablet {
            paddingTop = max(insetTop, 8) + 28
            paddingBottom = max(max(insetBottom, 8) + 24, minLabelGutter)
        } else if landscape {
            paddingTop = max(insetTop + 72, insetTop + minLabelGutter)
            paddingBottom = max(insetBottom + 68, insetBottom + minLabelGutter)
        } else {
            paddingTop = basePaddingTop
            paddingBottom = basePaddingBottom
        }

        let contentHeight = max(height - paddingTop - paddingBottom, 1)
        let baseLineHeight = contentHeight / linesPerPage

        let labelTop = paddingTop - 30
        let pageNumberBottom = isBookLayout
            ? insetTop + (paddingBottom - insetTop) / 2.0 - 8.0
            : paddingBottom - 35.0

        if !isTablet {
            let insetLeft = landscape ? safeAreaInsets.left : 0
            let insetRight = landscape ? safeAreaInsets.right : 0
            let pageW = landscape ? max(width - insetLeft - insetRight, 1) : width
            let contentW = max(pageW - basePaddingHorizontal * 2, 1)
            let verticalLineH = isVertical ? max(28, contentW * 0.053 * 2.15) : baseLineHeight
            return BayaanMushafLayoutMetrics(
                screenWidth: width,
                screenHeight: height,
                pageWidth: pageW,
                pageOffsetX: insetLeft,
                facingGap: 0,
                contentWidth: contentW,
                contentHeight: isVertical ? verticalLineH * linesPerPage : contentHeight,
                baseLineHeight: verticalLineH,
                paddingHorizontal: basePaddingHorizontal,
                paddingTop: paddingTop,
                paddingBottom: paddingBottom,
                labelTop: labelTop,
                pageNumberBottom: pageNumberBottom,
                facingPages: false,
                centerShortPages: !landscape,
                symmetricEdges: false
            )
        }

        // iPad portrait (single centered page) vs iPad landscape (2-page facing spread)
        if landscape && !isVertical {
            let gap: CGFloat = 12
            let maxSingleW: CGFloat = 640
            let availPerPage = floor((width - gap - 24) / 2.0)
            let pageW = min(maxSingleW, max(300, availPerPage))
            let totalSpreadW = pageW * 2 + gap
            let offsetX = max(0, floor((width - totalSpreadW) / 2.0))
            let contentW = max(pageW - basePaddingHorizontal * 2, 1)
            return BayaanMushafLayoutMetrics(
                screenWidth: width,
                screenHeight: height,
                pageWidth: pageW,
                pageOffsetX: offsetX,
                facingGap: gap,
                contentWidth: contentW,
                contentHeight: contentHeight,
                baseLineHeight: baseLineHeight,
                paddingHorizontal: basePaddingHorizontal,
                paddingTop: paddingTop,
                paddingBottom: paddingBottom,
                labelTop: labelTop,
                pageNumberBottom: pageNumberBottom,
                facingPages: true,
                centerShortPages: true,
                symmetricEdges: false
            )
        } else {
            let maxSingleW: CGFloat = landscape ? 640 : 720
            let pageW = min(maxSingleW, width)
            let offsetX = max(0, floor((width - pageW) / 2.0))
            let contentW = max(pageW - basePaddingHorizontal * 2, 1)
            return BayaanMushafLayoutMetrics(
                screenWidth: width,
                screenHeight: height,
                pageWidth: pageW,
                pageOffsetX: offsetX,
                facingGap: 0,
                contentWidth: contentW,
                contentHeight: contentHeight,
                baseLineHeight: baseLineHeight,
                paddingHorizontal: basePaddingHorizontal,
                paddingTop: paddingTop,
                paddingBottom: paddingBottom,
                labelTop: labelTop,
                pageNumberBottom: pageNumberBottom,
                facingPages: false,
                centerShortPages: true,
                symmetricEdges: pageW < width - 2
            )
        }
    }
}

/// Juz start pages for standard 604-page Madani Mushaf (1:1 with `constants.ts`).
enum BayaanJuzLookup {
    static let startPages: [Int] = [
        1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
        201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
        402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
    ]

    static func juz(forPage page: Int) -> Int {
        var juz = 1
        for (idx, startPage) in startPages.enumerated() {
            if page >= startPage {
                juz = idx + 1
            } else {
                break
            }
        }
        return juz
    }
}

@MainActor
final class BayaanMushafNativeStore: ObservableObject {
    static let shared = BayaanMushafNativeStore()

    // MARK: - Navigation & Chrome State
    @Published var currentPage: Int = 1
    @Published var currentSurahId: Int = 1
    @Published var isImmersive: Bool = false
    @Published var recentReads: [BayaanNativeRecentRead] = []

    // MARK: - Persisted Reading Preferences (Backed by Rust `UserDb`)
    @Published var viewMode: String = "mushaf"                 // "mushaf" | "list"
    @Published var scrollDirection: String = "horizontal"      // "horizontal" | "vertical"
    @Published var pageLayout: String = "book"                 // "book" | "fullscreen"
    @Published var themeMode: String = "light"                 // "light" | "dark" | "system"
    @Published var systemIsDark: Bool = false
    @Published var lightThemeId: String = "default"
    @Published var darkThemeId: String = "dark-default"
    @Published var arabicTextWeight: String = "normal"         // "normal" | "medium" | "bold"
    @Published var arabicFontSize: Double = 26
    @Published var translationFontSize: Double = 18
    @Published var transliterationFontSize: Double = 18
    @Published var showTranslation: Bool = true
    @Published var showTransliteration: Bool = false
    @Published var showWBW: Bool = false
    @Published var wbwShowTranslation: Bool = true
    @Published var wbwShowTransliteration: Bool = false
    @Published var showTajweed: Bool = false
    @Published var showAllahNameHighlight: Bool = false
    @Published var allahNameHighlightColor: String = "gold"    // "gold" | "emerald" | "blue" | "rose"
    @Published var showThemes: Bool = false
    @Published var mushafRenderer: String = "dk_v2"            // "dk_v2" | "dk_v1" | "dk_indopak" | "qcf_v2"
    @Published var rewayah: String = "hafs"
    @Published var showRewayahDiffs: Bool = true
    @Published var selectedTranslationId: String = "saheeh"
    @Published var selectedTafseerId: String? = nil
    @Published var recitationHideText: Bool = false
    @Published var accentHex: String = "#2B6CB0"
    @Published var hasSeenTilawaIntro: Bool = false

    // MARK: - Selection & Word Flash
    @Published var selectedVerseKeys: [String] = []
    @Published var selectedPageNumber: Int? = nil

    // MARK: - Live Rust Annotations Cache
    @Published var bookmarksList: [BayaanBookmarkRecord] = []
    @Published var bookmarkedVerseKeys: Set<String> = []
    @Published var highlightsByVerseKey: [String: String] = [:] // verseKey -> colorName

    // MARK: - Live Rust Audio Player State
    @Published var playbackState: String = "idle" // "idle" | "loading" | "playing" | "paused"
    @Published var playingSurah: Int = 0
    @Published var playingAyah: Int = 0
    @Published var playingVerseKey: String? = nil
    @Published var basmalaIntroSurah: Int? = nil
    @Published var selectedRewayatId: String? = nil
    @Published var selectedReciterName: String = ""
    @Published var recentRewayatIds: [String] = []
    @Published var verseRepeat: Int = 1
    @Published var rangeRepeat: Int = 1
    @Published var audioRate: Double = 1.0

    // MARK: - Live Rust Tilawa Follow-Along State
    @Published var tilawaStatus: String = "idle" // "idle" | "downloading" | "preparing" | "listening" | "paused" | "error"
    @Published var tilawaDownloadProgress: Double = 0
    @Published var recitationWordStatuses: [String: String] = [:]

    // MARK: - Internal Caches
    private var hasLoadedPrefs = false
    private var cachedReciters: [[String: Any]]?
    private var cachedSurahStartPages: [String: Int]?
    private var cachedPageLabels604: (surahs: [String], juzs: [String], pages: [String])?
    private var cachedPageLabels610: (surahs: [String], juzs: [String], pages: [String])?
    private var annotationsObserver: NSObjectProtocol?
    private var askedSurahOverride: (page: Int, surahId: Int)?

    private init() {
        annotationsObserver = NotificationCenter.default.addObserver(
            forName: BayaanAnnotationsStore.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reloadAnnotationsForCurrentPage()
            }
        }
    }

    // MARK: - Bootstrap & Rust WAL Preference Persistence

    func loadPersistedPreferencesIfNeeded() {
        guard !hasLoadedPrefs else { return }
        hasLoadedPrefs = true

        guard let engine = BayaanCoreEngineHost.shared.ensureEngine() else { return }
        func pref(_ key: String) -> String? {
            try? engine.getPreference(key: "mushaf.\(key)")
        }

        if let v = pref("lastPage"), let p = Int(v), p >= 1, p <= 610 { currentPage = p }
        if let v = pref("lastSurahId"), let s = Int(v), s >= 1, s <= 114 { currentSurahId = s }
        if let v = pref("viewMode") { viewMode = v }
        if let v = pref("scrollDirection") { scrollDirection = v }
        if let v = pref("pageLayout") { pageLayout = v }
        if let v = pref("themeMode") { themeMode = v }
        if let v = pref("lightThemeId") { lightThemeId = v }
        if let v = pref("darkThemeId") { darkThemeId = v }
        if let v = pref("arabicTextWeight") { arabicTextWeight = v }
        if let v = pref("arabicFontSize"), let d = Double(v) { arabicFontSize = d }
        if let v = pref("translationFontSize"), let d = Double(v) { translationFontSize = d }
        if let v = pref("transliterationFontSize"), let d = Double(v) { transliterationFontSize = d }
        if let v = pref("showTranslation") { showTranslation = (v == "1") }
        if let v = pref("showTransliteration") { showTransliteration = (v == "1") }
        if let v = pref("showWBW") { showWBW = (v == "1") }
        if let v = pref("wbwShowTranslation") { wbwShowTranslation = (v == "1") }
        if let v = pref("wbwShowTransliteration") { wbwShowTransliteration = (v == "1") }
        if let v = pref("showTajweed") { showTajweed = (v == "1") }
        if let v = pref("showAllahNameHighlight") { showAllahNameHighlight = (v == "1") }
        if let v = pref("allahNameHighlightColor") { allahNameHighlightColor = v }
        if let v = pref("showThemes") { showThemes = (v == "1") }
        if let v = pref("mushafRenderer") { mushafRenderer = v }
        if let v = pref("rewayah") { rewayah = v }
        if let v = pref("showRewayahDiffs") { showRewayahDiffs = (v == "1") }
        if let v = pref("selectedTranslationId") { selectedTranslationId = v }
        if let v = pref("selectedTafseerId"), !v.isEmpty { selectedTafseerId = v }
        if let v = pref("recitationHideText") { recitationHideText = (v == "1") }
        if let v = pref("hasSeenTilawaIntro") { hasSeenTilawaIntro = (v == "1") }
        if let v = pref("selectedRewayatId"), !v.isEmpty { selectedRewayatId = v }
        if let v = pref("selectedReciterName") { selectedReciterName = v }
        if let v = pref("verseRepeat"), let i = Int(v) { verseRepeat = i }
        if let v = pref("rangeRepeat"), let i = Int(v) { rangeRepeat = i }
        if let v = pref("audioRate"), let d = Double(v) { audioRate = d }
        if let v = pref("recentRewayatIds"),
           let data = v.data(using: .utf8),
           let arr = try? JSONDecoder().decode([String].self, from: data) {
            recentRewayatIds = arr
        }
        if let v = pref("recentReads"),
           let data = v.data(using: .utf8),
           let arr = try? JSONDecoder().decode([BayaanNativeRecentRead].self, from: data) {
            recentReads = arr
        }
    }

    /// Merges one-time launch arguments from the host app's single entry point (`presentNativeMushaf`).
    func applyLaunchPayload(_ raw: [String: Any], systemIsDark: Bool) {
        loadPersistedPreferencesIfNeeded()
        self.systemIsDark = systemIsDark

        // Sync initial settings snapshot ONLY on first launch if no native override exists yet,
        // OR always honor explicit theme/display sync passed from the host app settings.
        if let v = raw["themeMode"] as? String, !v.isEmpty { themeMode = v }
        if let v = raw["lightThemeId"] as? String, !v.isEmpty { lightThemeId = v }
        if let v = raw["darkThemeId"] as? String, !v.isEmpty { darkThemeId = v }
        if let v = raw["accentColor"] as? String, !v.isEmpty { accentHex = v }
        if let v = raw["viewMode"] as? String, !v.isEmpty { viewMode = v }
        if let v = raw["scrollDirection"] as? String, !v.isEmpty { scrollDirection = v }
        if let v = raw["pageLayout"] as? String, !v.isEmpty { pageLayout = v }
        if let v = raw["mushafRenderer"] as? String, !v.isEmpty { mushafRenderer = v }
        if let v = raw["rewayah"] as? String, !v.isEmpty { rewayah = v }
        if let v = raw["arabicTextWeight"] as? String, !v.isEmpty { arabicTextWeight = v }
        if let v = raw["showTajweed"] as? Bool { showTajweed = v }
        if let v = raw["showAllahNameHighlight"] as? Bool { showAllahNameHighlight = v }
        if let v = raw["allahNameHighlightColor"] as? String, !v.isEmpty { allahNameHighlightColor = v }
        if let v = raw["showThemes"] as? Bool { showThemes = v }
        if let v = raw["showRewayahDiffs"] as? Bool { showRewayahDiffs = v }
        if let v = raw["selectedTranslationId"] as? String, !v.isEmpty { selectedTranslationId = v }
        if let v = raw["selectedTafseerId"] as? String, !v.isEmpty { selectedTafseerId = v }
        if let v = raw["selectedRewayatId"] as? String, !v.isEmpty { selectedRewayatId = v }
        if let v = raw["selectedReciterName"] as? String, !v.isEmpty { selectedReciterName = v }
        if let arr = raw["reciters"] as? [[String: Any]], !arr.isEmpty {
            cachedReciters = arr
        }

        // Resolve target page / surah / verse
        if let vk = raw["verseKey"] as? String, !vk.isEmpty {
            let p = BayaanStudyDatabaseHost.shared.pageForVerse(vk)
            let s = Int(vk.split(separator: ":").first ?? "1") ?? 1
            currentPage = max(1, min(totalPages, p))
            currentSurahId = s
            askedSurahOverride = (currentPage, s)
            selectedVerseKeys = [vk]
            selectedPageNumber = currentPage
        } else if let p = raw["page"] as? Int, p >= 1 {
            currentPage = max(1, min(totalPages, p))
            if let s = raw["surahId"] as? Int, s >= 1, s <= 114 {
                currentSurahId = s
                askedSurahOverride = (currentPage, s)
            } else {
                currentSurahId = BayaanStudyDatabaseHost.shared.firstSurahOnPage(currentPage)
                askedSurahOverride = nil
            }
            selectedVerseKeys = []
            selectedPageNumber = nil
        } else if let s = raw["surahId"] as? Int, s >= 1, s <= 114 {
            let p = BayaanStudyDatabaseHost.shared.startPageForSurah(s)
            currentPage = max(1, min(totalPages, p))
            currentSurahId = s
            askedSurahOverride = (currentPage, s)
            selectedVerseKeys = []
            selectedPageNumber = nil
        }

        isImmersive = false
        recordRecentRead(surahId: currentSurahId, page: currentPage)
        persistPref("lastPage", "\(currentPage)")
        persistPref("lastSurahId", "\(currentSurahId)")
        reloadAnnotationsForCurrentPage()
    }

    func persistPref(_ key: String, _ value: String) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        DispatchQueue.global(qos: .utility).async {
            guard let engine = BayaanCoreEngineHost.shared.ensureEngine() else { return }
            try? engine.setPreference(key: "mushaf.\(key)", value: value, updatedAtMs: nowMs)
        }
    }

    // MARK: - Computed Theme & Derived Properties (1:1 Parity with RN)

    var effectiveIsDark: Bool {
        if themeMode == "dark" { return true }
        if themeMode == "light" { return false }
        return systemIsDark
    }

    var activeReadingTheme: BayaanReadingThemeOption {
        BayaanReadingThemeOption.theme(
            forId: effectiveIsDark ? darkThemeId : lightThemeId,
            isDark: effectiveIsDark
        )
    }

    /// Exact match to `main.tsx`:
    /// `edgeBg = isDarkMode ? '#000' : readingColors.card`
    /// `pageBg = isDarkMode ? readingColors.card : readingColors.background`
    var edgeBgHex: String { effectiveIsDark ? "#000000" : activeReadingTheme.cardHex }
    var pageBgHex: String { effectiveIsDark ? activeReadingTheme.cardHex : activeReadingTheme.backgroundHex }
    var textHex: String { activeReadingTheme.textHex }
    var textSecondaryHex: String { activeReadingTheme.textSecondaryHex }
    var textTertiaryHex: String { effectiveIsDark ? "#888888" : "#48646B" }
    var borderHex: String { effectiveIsDark ? "#332F38" : "#A3A3A3" }

    var edgeBorderUIColor: UIColor {
        let base = BayaanColorParser.parse(borderHex) ?? (effectiveIsDark ? .darkGray : .lightGray)
        return effectiveIsDark ? base.bayaanDarkened(by: 0.30) : base.bayaanLightened(by: 0.30)
    }

    var edgeStripOuterUIColor: UIColor {
        let pageColor = BayaanColorParser.parse(pageBgHex) ?? .systemBackground
        return pageColor.bayaanDarkened(by: 0.08)
    }

    var edgeStripInnerUIColor: UIColor {
        let pageColor = BayaanColorParser.parse(pageBgHex) ?? .systemBackground
        return pageColor.bayaanDarkened(by: 0.04)
    }

    var activeScriptRaw: String {
        switch mushafRenderer {
        case "dk_v1": return "madani_1405"
        case "dk_indopak": return "indopak"
        case "qcf_v2": return "qcf_v2"
        default: return "madani_1421"
        }
    }

    var isQCF: Bool {
        mushafRenderer == "qcf_v2" && rewayah == "hafs"
    }

    var isVertical: Bool {
        scrollDirection == "vertical"
    }

    var isBookLayout: Bool {
        pageLayout == "book"
    }

    var totalPages: Int {
        mushafRenderer == "dk_indopak" ? 610 : 604
    }

    var currentSurahName: String {
        BayaanStudyDatabaseHost.shared.surahNameEnglish(currentSurahId)
    }

    var currentHeaderSubtitle: String {
        let juz = BayaanJuzLookup.juz(forPage: currentPage)
        let rew = BayaanRewayahLabels.shortLabel(rewayah)
        return "Page \(currentPage) · Juz \(juz) · \(rew)"
    }

    var allahNameCGColor: CGColor? {
        guard showAllahNameHighlight else { return nil }
        let hex: String
        switch allahNameHighlightColor {
        case "emerald": hex = effectiveIsDark ? "#68D391" : "#1F7A52"
        case "blue": hex = effectiveIsDark ? "#63B3ED" : "#2B6CB0"
        case "rose": hex = effectiveIsDark ? "#FC8181" : "#C05669"
        default: hex = effectiveIsDark ? "#F6C453" : "#A86A00" // gold (exact mushafAllahHighlight.ts)
        }
        return BayaanColorParser.parse(hex)?.cgColor
    }

    // MARK: - Page Updates & Recent Reads

    func updateCurrentPage(_ page: Int, explicitSurahId: Int? = nil) {
        let clamped = max(1, min(totalPages, page))
        let surahId: Int
        if let s = explicitSurahId, s >= 1, s <= 114 {
            surahId = s
            askedSurahOverride = (clamped, s)
        } else if let ov = askedSurahOverride, ov.page == clamped {
            surahId = ov.surahId
        } else {
            surahId = BayaanStudyDatabaseHost.shared.firstSurahOnPage(clamped)
            askedSurahOverride = nil
        }

        if currentPage != clamped { currentPage = clamped }
        if currentSurahId != surahId { currentSurahId = surahId }
        recordRecentRead(surahId: surahId, page: clamped)
        persistPref("lastPage", "\(clamped)")
        persistPref("lastSurahId", "\(surahId)")
        reloadAnnotationsForCurrentPage()
    }

    func recordRecentRead(surahId: Int, page: Int) {
        let name = BayaanStudyDatabaseHost.shared.surahNameEnglish(surahId)
        let entry = BayaanNativeRecentRead(surahId: surahId, surahName: name, page: page)
        var list = recentReads.filter { $0.surahId != surahId }
        list.insert(entry, at: 0)
        if list.count > 6 { list = Array(list.prefix(6)) }
        if list != recentReads {
            recentReads = list
            if let data = try? JSONEncoder().encode(list), let str = String(data: data, encoding: .utf8) {
                persistPref("recentReads", str)
            }
        }
    }

    func clearRecentReads() {
        recentReads = []
        persistPref("recentReads", "[]")
    }

    // MARK: - Rust Annotations & Verse Highlights

    func reloadAnnotationsForCurrentPage() {
        let page = currentPage
        DispatchQueue.global(qos: .userInitiated).async {
            let store = BayaanAnnotationsStore.shared
            let bookmarks = store.getAllBookmarks()
            let bmSet = Set(bookmarks.map(\.verseKey))

            // Load highlights for surahs around current page (±2 pages covers spreads + neighbors)
            var surahs = Set<Int>()
            for p in max(1, page - 2)...min(604, page + 2) {
                surahs.insert(BayaanStudyDatabaseHost.shared.firstSurahOnPage(p))
            }
            var hlMap: [String: String] = [:]
            for s in surahs {
                for (vk, color) in store.getHighlights(forSurah: s) {
                    hlMap[vk] = color
                }
            }
            DispatchQueue.main.async {
                self.bookmarksList = bookmarks
                self.bookmarkedVerseKeys = bmSet
                self.highlightsByVerseKey = hlMap
            }
        }
    }

    func highlightsUIColorMap() -> [String: UIColor] {
        var map: [String: UIColor] = [:]
        // Subtle amber tint for bookmarked verses (matches BOOKMARK_HIGHLIGHT_COLOR in RN)
        let bookmarkBg = UIColor(red: 245/255, green: 158/255, blue: 11/255, alpha: effectiveIsDark ? 0.16 : 0.14)
        for vk in bookmarkedVerseKeys {
            map[vk] = bookmarkBg
        }
        // User 5-color highlights override bookmark tint
        let alpha: CGFloat = effectiveIsDark ? 0.28 : 0.34
        for (vk, name) in highlightsByVerseKey {
            switch name {
            case "yellow": map[vk] = UIColor(red: 1.0, green: 243/255, blue: 176/255, alpha: alpha)
            case "green": map[vk] = UIColor(red: 184/255, green: 240/255, blue: 192/255, alpha: alpha)
            case "blue": map[vk] = UIColor(red: 176/255, green: 212/255, blue: 1.0, alpha: alpha)
            case "orange": map[vk] = UIColor(red: 1.0, green: 212/255, blue: 176/255, alpha: alpha)
            case "purple": map[vk] = UIColor(red: 212/255, green: 176/255, blue: 1.0, alpha: alpha)
            default: break
            }
        }
        return map
    }

    // MARK: - Page Labels (All 604 / 610 Pages from Rust)

    func pageLabelsArrays() -> (surahs: [String], juzs: [String], pages: [String]) {
        let count = totalPages
        if count == 610, let cached = cachedPageLabels610 { return cached }
        if count == 604, let cached = cachedPageLabels604 { return cached }

        var surahs: [String] = []
        var juzs: [String] = []
        var pages: [String] = []
        surahs.reserveCapacity(count)
        juzs.reserveCapacity(count)
        pages.reserveCapacity(count)

        let study = BayaanStudyDatabaseHost.shared
        for p in 1...count {
            let clamped = min(604, p)
            let sId = study.firstSurahOnPage(clamped)
            surahs.append(study.surahNameEnglish(sId))
            juzs.append("Juz \(BayaanJuzLookup.juz(forPage: clamped))")
            pages.append("\(p)")
        }

        let res = (surahs, juzs, pages)
        if count == 610 { cachedPageLabels610 = res } else { cachedPageLabels604 = res }
        return res
    }

    func surahStartPagesMap() -> [String: Int] {
        if let cached = cachedSurahStartPages { return cached }
        var map: [String: Int] = [:]
        for s in 1...114 {
            map["\(s)"] = BayaanStudyDatabaseHost.shared.startPageForSurah(s)
        }
        cachedSurahStartPages = map
        return map
    }

    func pageBoundsVerses(for page: Int) -> (startSurah: Int, startAyah: Int, endSurah: Int, endAyah: Int) {
        let clamped = max(1, min(604, page))
        let study = BayaanStudyDatabaseHost.shared
        let firstVK = study.firstVerseOnPage(clamped) ?? "1:1"
        let firstParts = firstVK.split(separator: ":")
        let startS = Int(firstParts.first ?? "1") ?? 1
        let startA = Int(firstParts.last ?? "1") ?? 1

        if clamped >= 604 {
            return (startS, startA, 114, 6)
        }
        if let nextVK = study.firstVerseOnPage(clamped + 1) {
            let nextParts = nextVK.split(separator: ":")
            let nextS = Int(nextParts.first ?? "1") ?? startS
            let nextA = Int(nextParts.last ?? "1") ?? startA
            if nextA > 1 {
                return (startS, startA, nextS, nextA - 1)
            } else if nextS > 1 {
                let prevS = nextS - 1
                return (startS, startA, prevS, study.surahAyahCount(prevS))
            }
        }
        return (startS, startA, startS, study.surahAyahCount(startS))
    }

    // MARK: - Reciters Catalog (Bundled `reciters-fallback.json` — 100% Offline, Zero RN)

    func loadRecitersList() -> [[String: Any]] {
        if let cached = cachedReciters, !cached.isEmpty { return cached }

        var candidates: [URL?] = []
        if let coreDir = BayaanCoreEngineHost.shared.assetsDirectoryURL() {
            candidates.append(coreDir.appendingPathComponent("data/reciters-fallback.json"))
        }
        if let mainRes = Bundle.main.resourceURL {
            candidates.append(mainRes.appendingPathComponent("data/reciters-fallback.json"))
            candidates.append(mainRes.appendingPathComponent("assets/data/reciters-fallback.json"))
        }
        candidates.append(Bundle.main.url(forResource: "reciters-fallback", withExtension: "json"))

        var flat: [[String: Any]] = []
        for url in candidates {
            guard let u = url,
                  FileManager.default.fileExists(atPath: u.path),
                  let data = try? Data(contentsOf: u),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
            else { continue }

            for reciter in arr {
                let recId = (reciter["id"] as? String) ?? ""
                let recName = (reciter["name"] as? String) ?? "Reciter"
                let arName = (reciter["arabic_name"] as? String) ?? ""
                let imgUrl = (reciter["image_url"] as? String) ?? ""
                let rewayat = (reciter["rewayat"] as? [[String: Any]]) ?? []
                for rw in rewayat {
                    guard let rid = rw["id"] as? String, !rid.isEmpty,
                          let server = rw["server"] as? String, !server.isEmpty
                    else { continue }
                    let rwName = (rw["name"] as? String) ?? "Hafs"
                    let style = (rw["style"] as? String) ?? "Murattal"
                    flat.append([
                        "rewayatId": rid,
                        "reciterId": recId,
                        "reciterName": recName,
                        "arabicName": arName,
                        "imageUrl": imgUrl,
                        "rewayahName": rwName,
                        "style": style,
                        "serverUrl": server,
                        "isFavorite": false,
                    ])
                }
            }
            if !flat.isEmpty { break }
        }

        // Default to Mishary Rashid Alafasy (Hafs) if no reciter selected yet
        if selectedRewayatId == nil, let first = flat.first(where: {
            (($0["reciterName"] as? String)?.lowercased().contains("alafasy") == true)
                || (($0["reciterName"] as? String)?.lowercased().contains("husary") == true)
        }) ?? flat.first {
            selectedRewayatId = first["rewayatId"] as? String
            selectedReciterName = (first["reciterName"] as? String) ?? ""
        }

        cachedReciters = flat
        return flat
    }

    func findServerUrl(forRewayatId rewayatId: String) -> (serverUrl: String, reciterName: String)? {
        let list = loadRecitersList()
        if let hit = list.first(where: { ($0["rewayatId"] as? String) == rewayatId }) {
            return (
                (hit["serverUrl"] as? String) ?? "",
                (hit["reciterName"] as? String) ?? selectedReciterName
            )
        }
        return nil
    }

    // MARK: - Sheet Payload Builders (Shared Across All 6 Native Sheets)

    func baseThemeDict() -> [String: Any] {
        [
            "isDarkMode": effectiveIsDark,
            "textColor": textHex,
            "textSecondary": textSecondaryHex,
            "textTertiary": textTertiaryHex,
            "borderColor": borderHex,
            "backgroundColor": activeReadingTheme.backgroundHex,
            "cardColor": activeReadingTheme.cardHex,
            "accentColor": accentHex,
            "script": activeScriptRaw,
            "rewayah": rewayah,
            "arabicFontSize": arabicFontSize,
            "wbwShowTranslation": wbwShowTranslation,
            "wbwShowTransliteration": wbwShowTransliteration,
            "selectedTranslationId": selectedTranslationId,
        ]
    }

    func readingOptionsPayload() -> [String: Any] {
        let transName = BayaanStudyDatabaseHost.shared
            .availableTranslations()
            .first(where: { $0.identifier == selectedTranslationId })?.name ?? "Saheeh International"
        return [
            "context": "mushaf",
            "viewMode": viewMode,
            "scrollDirection": scrollDirection,
            "pageLayout": pageLayout,
            "themeMode": themeMode,
            "lightThemeId": lightThemeId,
            "darkThemeId": darkThemeId,
            "arabicTextWeight": arabicTextWeight,
            "arabicFontSize": arabicFontSize,
            "translationFontSize": translationFontSize,
            "transliterationFontSize": transliterationFontSize,
            "showTranslation": showTranslation,
            "showTransliteration": showTransliteration,
            "showWBW": showWBW,
            "showTajweed": showTajweed,
            "showAllahNameHighlight": showAllahNameHighlight,
            "allahNameHighlightColor": allahNameHighlightColor,
            "showThemes": showThemes,
            "wbwShowTranslation": wbwShowTranslation,
            "wbwShowTransliteration": wbwShowTransliteration,
            "mushafRenderer": mushafRenderer,
            "rewayah": rewayah,
            "showRewayahDiffs": showRewayahDiffs,
            "accentColor": accentHex,
            "translationLabel": transName,
        ]
    }

    func searchPayload(autoFocus: Bool) -> [String: Any] {
        var dict = baseThemeDict()
        dict["autoFocus"] = autoFocus
        dict["recentReads"] = recentReads.map {
            ["surahId": $0.surahId, "surahName": $0.surahName, "page": $0.page]
        }
        dict["bookmarks"] = bookmarksList.prefix(12).map { row -> [String: Any] in
            let s = Int(row.verseKey.split(separator: ":").first ?? "1") ?? 1
            return [
                "verseKey": row.verseKey,
                "page": BayaanStudyDatabaseHost.shared.pageForVerse(row.verseKey),
                "surahName": BayaanStudyDatabaseHost.shared.surahNameEnglish(s),
            ]
        }
        dict["surahStartPages"] = surahStartPagesMap()
        return dict
    }

    func verseActionsPayload(
        verseKeys: [String],
        initialScreen: String? = nil,
        initialWordKey: String? = nil
    ) -> [String: Any] {
        let primaryVK = verseKeys.first ?? "1:1"
        let parts = primaryVK.split(separator: ":")
        let s = parts.count == 2 ? (Int(parts[0]) ?? 1) : 1
        let a = parts.count == 2 ? (Int(parts[1]) ?? 1) : 1
        let isBm = bookmarkedVerseKeys.contains(primaryVK)
        let hlColor = highlightsByVerseKey[primaryVK] ?? BayaanAnnotationsStore.shared.getHighlights(forSurah: s)[primaryVK]
        let existingNote = BayaanAnnotationsStore.shared.getNote(forVerse: primaryVK)?.content ?? ""

        var dict = baseThemeDict()
        dict["surahNumber"] = s
        dict["ayahNumber"] = a
        dict["verseKey"] = primaryVK
        dict["verseKeys"] = verseKeys
        dict["surahName"] = BayaanStudyDatabaseHost.shared.surahNameEnglish(s)
        dict["isBookmarked"] = isBm
        dict["highlightColor"] = hlColor ?? ""
        dict["existingNote"] = existingNote
        if let initialScreen { dict["initialScreen"] = initialScreen }
        if let initialWordKey { dict["initialWordKey"] = initialWordKey }
        return dict
    }

    func playerOptionsPayload(
        overrideStartSurah: Int? = nil,
        overrideStartAyah: Int? = nil
    ) -> [String: Any] {
        let bounds = pageBoundsVerses(for: currentPage)
        let startS = overrideStartSurah ?? bounds.startSurah
        let startA = overrideStartAyah ?? bounds.startAyah
        let reciters = loadRecitersList()
        var dict = baseThemeDict()
        dict["currentPage"] = currentPage
        dict["pageStartSurah"] = bounds.startSurah
        dict["pageStartAyah"] = bounds.startAyah
        dict["pageEndSurah"] = bounds.endSurah
        dict["pageEndAyah"] = bounds.endAyah
        dict["rangeStartSurah"] = startS
        dict["rangeStartAyah"] = startA
        dict["rangeEndSurah"] = bounds.endSurah
        dict["rangeEndAyah"] = bounds.endAyah
        dict["isActive"] = playbackState != "idle"
        if playbackState != "idle", playingSurah > 0, playingAyah > 0 {
            let sName = BayaanStudyDatabaseHost.shared.surahNameEnglish(playingSurah)
            dict["currentVerseLabel"] = "\(sName) \(playingSurah):\(playingAyah)"
        }
        dict["reciters"] = reciters
        dict["recentRewayatIds"] = recentRewayatIds
        if let rid = selectedRewayatId { dict["selectedRewayatId"] = rid }
        dict["verseRepeat"] = verseRepeat
        dict["rangeRepeat"] = rangeRepeat
        dict["rate"] = audioRate
        return dict
    }

    func translationsSettingsPayload(initialTab: String = "translations") -> [String: Any] {
        var dict = baseThemeDict()
        dict["initialTab"] = initialTab
        dict["selectedTranslationId"] = selectedTranslationId
        if let tid = selectedTafseerId { dict["selectedTafseerId"] = tid }

        if let engine = BayaanCoreEngineHost.shared.ensureEngine() {
            let transCatalog = (try? engine.listTranslationCatalog(lang: nil)) ?? []
            if !transCatalog.isEmpty {
                dict["availableTranslations"] = transCatalog.map { entry -> [String: Any] in
                    [
                        "identifier": entry.identifier,
                        "name": entry.name,
                        "englishName": entry.englishName,
                        "language": entry.language,
                        "direction": entry.direction == .rtl ? "rtl" : "ltr",
                        "isDownloaded": entry.installState == .installed,
                    ]
                }
            }
            let tafCatalog = (try? engine.listTafseerCatalog(lang: nil)) ?? []
            if !tafCatalog.isEmpty {
                dict["availableTafaseer"] = tafCatalog.map { entry -> [String: Any] in
                    [
                        "identifier": entry.identifier,
                        "name": entry.name,
                        "englishName": entry.englishName,
                        "language": entry.language,
                        "direction": entry.direction == .rtl ? "rtl" : "ltr",
                        "isDownloaded": entry.installState == .installed,
                    ]
                }
            }
        }
        return dict
    }

    // MARK: - Reading Options Mutator (Direct Swift, Zero JS)

    func applyReadingOptionEvent(_ evt: [String: Any]) {
        guard let type = evt["type"] as? String else { return }
        switch type {
        case "setViewMode":
            if let v = evt["value"] as? String {
                viewMode = v
                persistPref("viewMode", v)
            }
        case "setLayout":
            if let sd = evt["scrollDirection"] as? String {
                scrollDirection = sd
                persistPref("scrollDirection", sd)
            }
            if let pl = evt["pageLayout"] as? String {
                pageLayout = pl
                persistPref("pageLayout", pl)
            }
        case "setReadingTheme":
            if let v = evt["value"] as? String {
                if effectiveIsDark {
                    darkThemeId = v
                    persistPref("darkThemeId", v)
                } else {
                    lightThemeId = v
                    persistPref("lightThemeId", v)
                }
            }
        case "setThemeMode":
            if let v = evt["value"] as? String {
                themeMode = v
                persistPref("themeMode", v)
            }
        case "setArabicTextWeight":
            if let v = evt["value"] as? String {
                arabicTextWeight = v
                persistPref("arabicTextWeight", v)
            }
        case "setArabicFontSize":
            if let v = evt["value"] as? Double {
                arabicFontSize = v
                persistPref("arabicFontSize", "\(v)")
            }
        case "setTranslationFontSize":
            if let v = evt["value"] as? Double {
                translationFontSize = v
                persistPref("translationFontSize", "\(v)")
            }
        case "setTransliterationFontSize":
            if let v = evt["value"] as? Double {
                transliterationFontSize = v
                persistPref("transliterationFontSize", "\(v)")
            }
        case "toggleTranslation":
            if let v = evt["value"] as? Bool {
                showTranslation = v
                persistPref("showTranslation", v ? "1" : "0")
            }
        case "toggleTransliteration":
            if let v = evt["value"] as? Bool {
                showTransliteration = v
                persistPref("showTransliteration", v ? "1" : "0")
            }
        case "toggleWBW":
            if let v = evt["value"] as? Bool {
                showWBW = v
                persistPref("showWBW", v ? "1" : "0")
            }
        case "setWBWTranslation":
            if let v = evt["value"] as? Bool {
                wbwShowTranslation = v
                persistPref("wbwShowTranslation", v ? "1" : "0")
            }
        case "setWBWTransliteration":
            if let v = evt["value"] as? Bool {
                wbwShowTransliteration = v
                persistPref("wbwShowTransliteration", v ? "1" : "0")
            }
        case "setTajweed":
            if let v = evt["value"] as? Bool {
                showTajweed = v
                persistPref("showTajweed", v ? "1" : "0")
            }
        case "setAllahHighlight":
            if let v = evt["value"] as? Bool {
                showAllahNameHighlight = v
                persistPref("showAllahNameHighlight", v ? "1" : "0")
            }
        case "setAllahHighlightColor":
            if let v = evt["value"] as? String {
                allahNameHighlightColor = v
                persistPref("allahNameHighlightColor", v)
            }
        case "setShowThemes":
            if let v = evt["value"] as? Bool {
                showThemes = v
                persistPref("showThemes", v ? "1" : "0")
            }
        case "setMushafRenderer":
            if let v = evt["value"] as? String {
                mushafRenderer = v
                persistPref("mushafRenderer", v)
                if currentPage > totalPages { currentPage = totalPages }
            }
        case "setRewayah":
            if let v = evt["value"] as? String {
                rewayah = v
                persistPref("rewayah", v)
            }
        case "setShowRewayahDiffs":
            if let v = evt["value"] as? Bool {
                showRewayahDiffs = v
                persistPref("showRewayahDiffs", v ? "1" : "0")
            }
        default:
            break
        }
    }

    // MARK: - Audio Playback Helpers (Direct Rust `MushafPlaybackController`)

    func selectReciter(rewayatId: String, reciterName: String) {
        selectedRewayatId = rewayatId
        selectedReciterName = reciterName
        var recents = recentRewayatIds.filter { $0 != rewayatId }
        recents.insert(rewayatId, at: 0)
        if recents.count > 8 { recents = Array(recents.prefix(8)) }
        recentRewayatIds = recents
        persistPref("selectedRewayatId", rewayatId)
        persistPref("selectedReciterName", reciterName)
        if let data = try? JSONEncoder().encode(recents), let str = String(data: data, encoding: .utf8) {
            persistPref("recentRewayatIds", str)
        }
    }

    func startAudioPlayback(
        rewayatId: String? = nil,
        reciterName: String? = nil,
        serverUrl: String? = nil,
        startSurah: Int,
        startAyah: Int,
        endSurah: Int? = nil,
        endAyah: Int? = nil,
        verseRepeat: Int? = nil,
        rangeRepeat: Int? = nil,
        rate: Double? = nil
    ) {
        let rid = rewayatId ?? selectedRewayatId ?? (loadRecitersList().first?["rewayatId"] as? String) ?? ""
        guard !rid.isEmpty else { return }

        let resolved = findServerUrl(forRewayatId: rid)
        let url = (serverUrl?.isEmpty == false ? serverUrl! : resolved?.serverUrl) ?? ""
        let name = (reciterName?.isEmpty == false ? reciterName! : resolved?.reciterName) ?? selectedReciterName
        guard !url.isEmpty else { return }

        selectReciter(rewayatId: rid, reciterName: name)
        if let vr = verseRepeat { self.verseRepeat = vr; persistPref("verseRepeat", "\(vr)") }
        if let rr = rangeRepeat { self.rangeRepeat = rr; persistPref("rangeRepeat", "\(rr)") }
        if let r = rate { self.audioRate = r; persistPref("audioRate", "\(r)") }

        let endEndpoint: BayaanVerseEndpoint? = {
            if let es = endSurah, let ea = endAyah {
                return BayaanVerseEndpoint(surah: es, ayah: ea)
            }
            return nil
        }()
        BayaanMushafAudioEngine.shared.startPlayback(
            rewayatId: rid,
            reciterName: name,
            serverUrl: url,
            surah: startSurah,
            startAyah: startAyah,
            rangeStart: BayaanVerseEndpoint(surah: startSurah, ayah: startAyah),
            rangeEnd: endEndpoint,
            verseRepeat: self.verseRepeat,
            rangeRepeat: self.rangeRepeat,
            rate: Float(self.audioRate)
        )
    }

    func toggleRecitationHideText() {
        recitationHideText.toggle()
        persistPref("recitationHideText", recitationHideText ? "1" : "0")
    }
}

// MARK: - UIColor Lighten / Darken Helpers (1:1 with `color` npm package)

extension UIColor {
    func bayaanDarkened(by ratio: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, l: CGFloat = 0, a: CGFloat = 1
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return self }
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        l = (maxC + minC) * 0.5
        if maxC != minC {
            let d = maxC - minC
            s = l > 0.5 ? d / (2 - maxC - minC) : d / (maxC + minC)
            if maxC == r { h = (g - b) / d + (g < b ? 6 : 0) }
            else if maxC == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6
        }
        let newL = max(0, min(1, l * (1 - ratio)))
        return UIColor.fromHSL(h: h, s: s, l: newL, a: a)
    }

    func bayaanLightened(by ratio: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, l: CGFloat = 0, a: CGFloat = 1
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return self }
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        l = (maxC + minC) * 0.5
        if maxC != minC {
            let d = maxC - minC
            s = l > 0.5 ? d / (2 - maxC - minC) : d / (maxC + minC)
            if maxC == r { h = (g - b) / d + (g < b ? 6 : 0) }
            else if maxC == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6
        }
        let newL = max(0, min(1, l + l * ratio))
        return UIColor.fromHSL(h: h, s: s, l: newL, a: a)
    }

    private static func fromHSL(h: CGFloat, s: CGFloat, l: CGFloat, a: CGFloat) -> UIColor {
        if s == 0 { return UIColor(red: l, green: l, blue: l, alpha: a) }
        func hue2rgb(_ p: CGFloat, _ q: CGFloat, _ tIn: CGFloat) -> CGFloat {
            var t = tIn
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1/6 { return p + (q - p) * 6 * t }
            if t < 1/2 { return q }
            if t < 2/3 { return p + (q - p) * (2/3 - t) * 6 }
            return p
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        return UIColor(
            red: hue2rgb(p, q, h + 1/3),
            green: hue2rgb(p, q, h),
            blue: hue2rgb(p, q, h - 1/3),
            alpha: a
        )
    }

    var bayaanHexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }
}
