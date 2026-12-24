import BayaanCoreModels
import SwiftUI

private enum QuickJumpTab: String, CaseIterable, Identifiable {
    case surahs = "Surah"
    case page = "Page"
    case juz = "Juz"
    case hizb = "Hizb / Rub'"
    case ayah = "Ayah"

    var id: String { rawValue }

    var accessibilityId: String {
        switch self {
        case .surahs: return "quick_jump_tab_surah"
        case .page: return "quick_jump_tab_page"
        case .juz: return "quick_jump_tab_juz"
        case .hizb: return "quick_jump_tab_hizb"
        case .ayah: return "quick_jump_tab_ayah"
        }
    }
}

/// Production Bayaan Quick Jump Sheet:
/// - Arabic & English smart search filtering (`2:255`, `page 42` / `صفحة ٤٢`, `juz 30` / `amma`,
///   `hizb 15`, `rub 10`, `kursi`, Surah Arabic/English names via Rust `parseNavigationCommand`,
///   plus live Rust `searchQuranOutcome` verse hits with 3.5s highlight flash)
/// - Verse numbers are those of the rewayah on screen
/// - Bookmark quick-jump chips, and the results opened last
/// - Full browse tabs for Surah (1–114), Page (1–604), Juz (1–30), Hizb (1–60) & Rub' (1–240), and Ayah jump.
public struct QuickJumpSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable public var store: MushafReaderStore

    @State private var query: String = ""
    @State private var quranOutcome: QuranSearchOutcomeModel = .none
    /// The query `quranOutcome` answers.
    @State private var searchedQuery: String = ""
    @State private var selectedLemmaId: UInt32?
    @State private var lemmaHits: [SearchHit]?
    @State private var visibleQuranCount: Int = M5SearchLayoutConstants.quranPageSize
    @State private var verseUnits = SearchVerseUnits()
    /// The search of `searchedQuery` failed.
    @State private var quranSearchFailed: Bool = false
    @State private var selectedTab: QuickJumpTab = .surahs
    /// The order chosen here or in the Surahs tab (`browseSortOption`).
    @State private var sortOption: SurahBrowseSortOption = .asc
    @State private var pageInput: String = ""
    @State private var selectedAyahSurah: UInt16 = 2
    @State private var ayahNumberInput: String = ""
    @State private var expandedHizb: UInt8? = nil
    @State private var searchHistory: [MushafSearchHistoryItem] = []

    public init(store: MushafReaderStore) {
        self.store = store
    }

    private var activeLanguage: LanguageCode {
        store.language
    }

    private var isRTL: Bool {
        store.engine.isLanguageRTL(activeLanguage)
    }

    private var headerTracking: CGFloat {
        CGFloat(store.engine.latinLetterSpacing(language: activeLanguage, value: 1.1))
    }

    private func t(_ key: String, fallbackEn: String, fallbackAr: String) -> String {
        let val = store.engine.translateLocalized(key, localizeDigits: true)
        if !val.isEmpty && val != key {
            return val
        }
        return isRTL ? fallbackAr : fallbackEn
    }

    private func t(
        _ key: String,
        params: [TranslationParam],
        fallbackEn: String,
        fallbackAr: String
    ) -> String {
        let val = store.engine.translateWithLocalized(key: key, params: params, localizeDigits: true)
        if !val.isEmpty && val != key {
            return val
        }
        return isRTL ? fallbackAr : fallbackEn
    }

    private func localizedDigits(_ value: Int) -> String {
        store.engine.localizeDigits(language: activeLanguage, text: String(value))
    }

    private func localizedDigits(_ text: String) -> String {
        store.engine.localizeDigits(language: activeLanguage, text: text)
    }

    private func localizedTabTitle(_ tab: QuickJumpTab) -> String {
        switch tab {
        case .surahs:
            return t("common:terms.surah", fallbackEn: "Surah", fallbackAr: "سورة")
        case .page:
            return t("common:terms.page", fallbackEn: "Page", fallbackAr: "صفحة")
        case .juz:
            return t("common:terms.juz", fallbackEn: "Juz", fallbackAr: "جزء")
        case .hizb:
            let hizb = t("common:terms.hizb", fallbackEn: "Hizb", fallbackAr: "حزب")
            return isRTL ? "\(hizb) / ربع" : "\(hizb) / Rub'"
        case .ayah:
            return t("common:terms.ayah", fallbackEn: "Ayah", fallbackAr: "آية")
        }
    }

    private func localizedSortTitle(_ option: SurahBrowseSortOption) -> String {
        switch option {
        case .asc:
            return t("reader:search.sortAsc", fallbackEn: "Asc", fallbackAr: "تصاعدي")
        case .desc:
            return t("reader:search.sortDesc", fallbackEn: "Desc", fallbackAr: "تنازلي")
        case .revelation:
            return t("reader:search.sortRevelation", fallbackEn: "Rev", fallbackAr: "النزول")
        }
    }

    private func localizedSurahName(_ surah: SurahMeta?) -> String {
        guard let surah else {
            return t("common:terms.quran", fallbackEn: "Quran", fallbackAr: "القرآن")
        }
        if isRTL {
            return surah.nameArabic.isEmpty ? surah.name : surah.nameArabic
        }
        return surah.name
    }

    private func localizedSurahName(forId surahId: UInt16) -> String {
        if let meta = store.surahs.first(where: { $0.id == surahId }) {
            return localizedSurahName(meta)
        }
        return t(
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: "\(surahId)")],
            fallbackEn: "Surah \(surahId)",
            fallbackAr: "سورة \(localizedDigits(Int(surahId)))"
        )
    }

    private func localizedPageLabel(_ page: UInt16) -> String {
        t(
            "common:labels.pageNumber",
            params: [TranslationParam(key: "number", value: "\(page)")],
            fallbackEn: "Page \(page)",
            fallbackAr: "صفحة \(localizedDigits(Int(page)))"
        )
    }

    private func localizedJuzLabel(_ juz: UInt8) -> String {
        t(
            "common:labels.juzNumber",
            params: [TranslationParam(key: "number", value: "\(juz)")],
            fallbackEn: "Juz \(juz)",
            fallbackAr: "الجزء \(localizedDigits(Int(juz)))"
        )
    }

    private func localizedJuzBrowseTitle(_ juz: Int) -> String {
        if juz == 30 {
            let amma = t("reader:search.juzAmma", fallbackEn: "Juz 'Amma", fallbackAr: "جزء عمّ")
            return "\(amma) (\(localizedDigits(30)))"
        }
        if juz == 29 {
            let tabarak = t("reader:search.juzTabarak", fallbackEn: "Juz Tabarak", fallbackAr: "جزء تبارك")
            return "\(tabarak) (\(localizedDigits(29)))"
        }
        return localizedJuzLabel(UInt8(juz))
    }

    private func localizedAyahCount(_ count: Int) -> String {
        let raw = store.engine.translatePlural(
            key: "common:counts.ayahs",
            count: Int64(count),
            params: [TranslationParam(key: "count", value: "\(count)")]
        )
        if !raw.isEmpty && raw != "common:counts.ayahs" {
            return localizedDigits(raw)
        }
        return isRTL ? "\(localizedDigits(count)) آية" : "\(count) verses"
    }

    private func localizedSurahCount(_ count: Int) -> String {
        let raw = store.engine.translatePlural(
            key: "common:counts.surahs",
            count: Int64(count),
            params: [TranslationParam(key: "count", value: "\(count)")]
        )
        if !raw.isEmpty && raw != "common:counts.surahs" {
            return localizedDigits(raw)
        }
        return isRTL ? "\(localizedDigits(count)) سورة" : "\(count) Surahs"
    }

    private func localizedQuarterLabel(_ quarter: Int) -> String {
        if isRTL {
            switch quarter {
            case 0: return "البداية"
            case 1: return "الربع"
            case 2: return "النصف"
            default: return "٣ أرباع"
            }
        }
        return Self.quarterLabel(quarter)
    }

    private func localizedResultLabels(for result: QuickJumpResult) -> (primary: String, secondary: String) {
        guard isRTL else {
            return (result.primaryLabel, result.secondaryLabel)
        }
        switch result {
        case .surah(let surah, let startPage, _, _):
            let primary = "\(localizedDigits(Int(surah.id))). \(localizedSurahName(surah))"
            let revKey = surah.revelationPlace == .makkah ? "common:revelation.Makkah" : "common:revelation.Madinah"
            let rev = t(
                revKey,
                fallbackEn: surah.revelationPlace == .makkah ? "Meccan" : "Medinan",
                fallbackAr: surah.revelationPlace == .makkah ? "مكية" : "مدنية"
            )
            let secondary = "\(rev) · \(localizedAyahCount(Int(surah.versesCount))) · \(localizedPageLabel(startPage))"
            return (primary, secondary)

        case .verse(let vk, _, let rawPrimary, let rawSecondary):
            // Localized by `shownVerseResult`; `vk` is the Hafs verse, not the number to show.
            if store.rewayah != .hafs {
                return (rawPrimary, rawSecondary)
            }
            let primary = "\(localizedSurahName(forId: vk.surah)) \(localizedDigits(vk.keyString))"
            let secondary = t(
                "reader:search.verse",
                params: [TranslationParam(key: "number", value: "\(vk.ayah)")],
                fallbackEn: "Verse \(vk.ayah)",
                fallbackAr: "آية \(localizedDigits(Int(vk.ayah)))"
            )
            return (primary, secondary)

        case .page(let p, let rawPrimary, let rawSecondary):
            if rawPrimary.contains("ربع") {
                return (rawPrimary, rawSecondary)
            }
            let surah = MushafMetadata.surahOnPageFallback(p, surahs: store.surahs, script: store.script)
            let juz = MushafMetadata.juzForPage(p, script: store.script)
            return (localizedPageLabel(p), "\(localizedSurahName(surah)) · \(localizedJuzLabel(juz))")

        case .juz(let j, let startPage, _, _):
            let opening = MushafMetadata.surahOnPageFallback(startPage, surahs: store.surahs, script: store.script)
            return (localizedJuzBrowseTitle(Int(j)), "\(localizedSurahName(opening)) · \(localizedPageLabel(startPage))")

        case .hizb(let h, let startPage, _, _):
            let juz = MushafMetadata.juzForPage(startPage, script: store.script)
            let opening = MushafMetadata.surahOnPageFallback(startPage, surahs: store.surahs, script: store.script)
            let primary = "الحزب \(localizedDigits(Int(h)))"
            let secondary = "\(localizedJuzLabel(juz)) · \(localizedSurahName(opening)) · \(localizedPageLabel(startPage))"
            return (primary, secondary)
        }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Verses in the numbering of the rewayah on screen

    private func units(forSurah surah: UInt16) -> [VerseUnitModel] {
        verseUnits.units(forSurah: surah, rewayah: store.rewayah)
    }

    /// The verse number typed in the search; `nil` for Hafs, where the navigation parser reads it.
    private var typedVerse: (surah: UInt16, ayah: Int)? {
        guard store.rewayah != .hafs, !trimmedQuery.isEmpty else { return nil }
        let engine = store.engine
        let script = store.script
        return MushafSearchVerses.typedVerse(in: trimmedQuery) {
            engine.parseNavigationCommand(input: $0, script: script)
        }
    }

    private var parsedResults: [QuickJumpResult] {
        QuickJumpParser.parse(
            rawQuery: trimmedQuery,
            script: store.script,
            surahs: store.surahs,
            engine: store.engine
        )
    }

    /// The verse the query names, by number or by a name such as Ayat al-Kursi.
    private var navigationVerseTarget: MushafVerseTarget? {
        if let typed = typedVerse {
            return MushafSearchVerses.queryTarget(
                surah: typed.surah,
                ayah: typed.ayah,
                rewayah: store.rewayah,
                units: units(forSurah: typed.surah)
            )
        }
        for case .verse(let vk, _, _, _) in parsedResults {
            return namedVerseTarget(vk)
        }
        return nil
    }

    private func namedVerseTarget(_ verseKey: VerseKey) -> MushafVerseTarget? {
        MushafSearchVerses.hitTarget(
            verseKey: verseKey,
            position: 1,
            rewayah: store.rewayah,
            units: units(forSurah: verseKey.surah)
        )
    }

    private var navigationResults: [QuickJumpResult] {
        if typedVerse != nil {
            return navigationVerseTarget.map { [shownVerseResult($0)] } ?? []
        }
        let parsed = parsedResults
        guard store.rewayah != .hafs else { return parsed }
        return parsed.map { result in
            // A named verse (Ayat al-Kursi) is a Hafs key.
            guard case .verse(let vk, _, _, _) = result else { return result }
            return namedVerseResult(vk)
        }
    }

    private func namedVerseResult(_ verseKey: VerseKey) -> QuickJumpResult {
        if let target = namedVerseTarget(verseKey) { return shownVerseResult(target) }
        return verseResult(verseKey, displayKey: verseKey.keyString, ayah: verseKey.ayah, rewayah: .hafs)
    }

    private func shownVerseResult(_ target: MushafVerseTarget) -> QuickJumpResult {
        verseResult(
            target.pageVerseKey,
            displayKey: target.displayKey,
            ayah: target.ayah,
            rewayah: target.rewayah
        )
    }

    private func verseResult(
        _ pageVerseKey: VerseKey,
        displayKey: String,
        ayah: UInt16,
        rewayah: RewayahId
    ) -> QuickJumpResult {
        let surahName = localizedSurahName(forId: pageVerseKey.surah)
        let verse = t(
            "reader:search.verse",
            params: [TranslationParam(key: "number", value: "\(ayah)")],
            fallbackEn: "Verse \(ayah)",
            fallbackAr: "آية \(localizedDigits(Int(ayah)))"
        )
        return .verse(
            verseKey: pageVerseKey,
            surahName: surahName,
            primaryLabel: "\(surahName) \(localizedDigits(displayKey))",
            secondaryLabel: "\(verse) · \(store.localizedShortRewayahLabel(rewayah))"
        )
    }

    private func hitLabel(_ hit: SearchHit) -> String {
        let reference = MushafSearchVerses.hitReference(
            verseKey: hit.verseKey,
            position: hit.matchedPositions.first ?? 1,
            rewayah: store.rewayah,
            units: units(forSurah: hit.verseKey.surah)
        )
        let verse = "\(localizedSurahName(forId: hit.verseKey.surah)) \(localizedDigits(reference.key))"
        guard let rewayah = reference.rewayah else { return verse }
        return "\(verse) · \(store.localizedShortRewayahLabel(rewayah))"
    }

    /// Surahs whose verses the sheet names now.
    private var unitsRequest: SearchVerseUnits.Request {
        guard store.rewayah != .hafs else { return .init(rewayah: .hafs, surahs: []) }
        var surahs = [selectedAyahSurah]
        if let typed = typedVerse {
            surahs.append(typed.surah)
        } else if !trimmedQuery.isEmpty {
            for case .verse(let vk, _, _, _) in navigationResults { surahs.append(vk.surah) }
        } else {
            surahs += searchHistory.compactMap(\.anchorSurah)
        }
        surahs += quranResults?.visibleHits.map(\.verseKey.surah) ?? []
        return .init(rewayah: store.rewayah, surahs: surahs)
    }

    private func loadVerseUnits(_ request: SearchVerseUnits.Request) async {
        let missing = verseUnits.missing(from: request)
        guard !missing.isEmpty else { return }
        let engine = store.engine
        let rewayah = request.rewayah
        let loaded = await Task.detached(priority: .userInitiated) { () -> [UInt16: [VerseUnitModel]] in
            var bySurah: [UInt16: [VerseUnitModel]] = [:]
            for surah in missing {
                bySurah[surah] = (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
            }
            return bySurah
        }.value
        guard !Task.isCancelled else { return }
        verseUnits.add(loaded, rewayah: rewayah)
    }

    // MARK: - Quran text results

    private var quranResults: MushafQuranResults? {
        MushafQuranResults(
            outcome: quranOutcome,
            lemmaHits: selectedLemmaId == nil ? nil : lemmaHits,
            shown: visibleQuranCount,
            pageSize: M5SearchLayoutConstants.quranPageSize,
            rewayah: store.rewayah
        )
    }

    private func runQuranSearch(_ currentQuery: String) async {
        let engine = store.engine
        guard engine.isQuranQuery(currentQuery) else {
            showQuranOutcome(.none, for: currentQuery)
            return
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard !Task.isCancelled else { return }
        let token = engine.createCancellationToken()
        let search = Task.detached(priority: .userInitiated) { () -> QuranSearchOutcomeModel? in
            do {
                return try engine.searchQuranOutcome(query: currentQuery, cancel: token)
            } catch {
                return nil
            }
        }
        let outcome = await withTaskCancellationHandler {
            await search.value
        } onCancel: {
            token.cancel()
        }
        guard !Task.isCancelled else { return }
        if let outcome {
            showQuranOutcome(outcome, for: currentQuery)
        } else {
            showQuranOutcome(.none, for: currentQuery, failed: true)
        }
    }

    private func showQuranOutcome(_ outcome: QuranSearchOutcomeModel, for searched: String, failed: Bool = false) {
        visibleQuranCount = M5SearchLayoutConstants.quranPageSize
        selectedLemmaId = nil
        lemmaHits = nil
        quranOutcome = outcome
        quranSearchFailed = failed
        searchedQuery = searched
    }

    private func loadLemmaHits(_ lemmaId: UInt32?) async {
        guard let lemmaId, let root = rootResult?.root else {
            lemmaHits = nil
            return
        }
        let engine = store.engine
        let hits = await Task.detached(priority: .userInitiated) {
            (try? engine.searchRootById(rootId: root.id, lemmaId: lemmaId))?.hits
        }.value
        guard !Task.isCancelled else { return }
        visibleQuranCount = M5SearchLayoutConstants.quranPageSize
        lemmaHits = hits
    }

    private var rootResult: QuranRootSearchHitsModel? {
        guard case let .root(_, _, result) = quranOutcome else { return nil }
        return result
    }

    /// Roots offered beside the results; the root on screen is not one of them.
    private var suggestedRoots: [QuranRootModel] {
        switch quranOutcome {
        case .none:
            return []
        case let .text(_, roots):
            return roots
        case let .root(_, candidates, result):
            return candidates.filter { $0.id != result?.root.id }
        }
    }

    private func searchRoot(_ root: QuranRootModel) {
        let keyword = t("reader:quranSearch.rootKeyword", fallbackEn: "root", fallbackAr: "جذر")
        query = store.engine.rootQueryString(root: root.root, keyword: keyword)
    }

    private var showsNavigationResults: Bool {
        let answered = searchedQuery == trimmedQuery
        return Self.allowsNavigationResults(
            outcome: answered ? quranOutcome : nil,
            mayBeRoot: !answered && store.engine.mayBeRootQuery(trimmedQuery)
        )
    }

    /// A root answer lists its words only. A query that may be a root waits for its answer, so the
    /// navigation rows never show only to go (`showsOwnRows`).
    /// - Parameter outcome: the answer to the query on screen; `nil` until it is there.
    nonisolated static func allowsNavigationResults(outcome: QuranSearchOutcomeModel?, mayBeRoot: Bool) -> Bool {
        guard let outcome else { return !mayBeRoot }
        if case .root = outcome { return false }
        return true
    }

    private func quranSummary(_ results: MushafQuranResults) -> String {
        let ayahs = BayaanPlayerStudyL10n.tPlural(
            "reader:quranSearch.ayahCount",
            count: results.ayahCount,
            engine: store.engine,
            language: activeLanguage,
            enOne: "{{count}} ayah",
            enOther: "{{count}} ayahs",
            arOne: "آية واحدة",
            arTwo: "آيتان",
            arFew: "{{count}} آيات",
            arOther: "{{count}} آية"
        )
        let matches = BayaanPlayerStudyL10n.tPlural(
            "reader:quranSearch.matchCount",
            count: results.matchCount,
            engine: store.engine,
            language: activeLanguage,
            enOne: "{{count}} match",
            enOther: "{{count}} matches",
            arOne: "موضع واحد",
            arTwo: "موضعان",
            arFew: "{{count}} مواضع",
            arMany: "{{count}} موضعًا",
            arOther: "{{count}} موضع"
        )
        return "\(ayahs) · \(matches)"
    }

    private func quranNote(_ note: MushafQuranResults.Note) -> String? {
        switch note {
        case .none:
            return nil
        case .hafsText:
            return t(
                "reader:quranSearch.hafsNote",
                fallbackEn: "Searched in the Hafs text",
                fallbackAr: "البحث في نص رواية حفص"
            )
        case .allWords:
            return t(
                "reader:quranSearch.allWordsNote",
                fallbackEn: "No ayah has these words in this order. These ayahs have all of them:",
                fallbackAr: "لا توجد آية فيها هذه الكلمات بهذا الترتيب، وهذه آيات فيها كلها:"
            )
        }
    }

    private func showMoreLabel(_ count: Int) -> String {
        BayaanPlayerStudyL10n.tPlural(
            "reader:quranSearch.showMore",
            count: count,
            engine: store.engine,
            language: activeLanguage,
            enOne: "Show {{count}} more",
            enOther: "Show {{count}} more",
            arOne: "عرض آية أخرى",
            arTwo: "عرض آيتين أخريين",
            arFew: "عرض {{count}} آيات أخرى",
            arOther: "عرض {{count}} آية أخرى"
        )
    }

    private var searchResults: [QuickJumpResult] {
        guard !trimmedQuery.isEmpty else { return [] }
        var results = navigationResults
        // Also support explicit `rub N` / `ربع N` (1–240)
        let norm = QuickJumpParser.normalizeDigits(trimmedQuery).lowercased()
        for prefix in ["rub ", "rub' ", "quarter ", "ربع "] {
            if norm.hasPrefix(prefix) {
                let rest = String(norm.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if let r = Int(rest), (1...240).contains(r) {
                    let targetPage = MushafMetadata.startPageForRub(r, script: store.script)
                    let hizb = UInt8(((r - 1) / 4) + 1)
                    let quarter = (r - 1) % 4
                    let qLabel = localizedQuarterLabel(quarter)
                    let surah = MushafMetadata.surahOnPageFallback(targetPage, surahs: store.surahs, script: store.script)
                    let primary = isRTL
                        ? "ربع \(localizedDigits(r)) · \(qLabel) الحزب \(localizedDigits(Int(hizb)))"
                        : "Rub' \(r) · \(qLabel) Hizb \(hizb)"
                    let secondary = "\(localizedSurahName(surah)) · \(localizedPageLabel(targetPage))"
                    results.insert(
                        .page(
                            pageNumber: targetPage,
                            primaryLabel: primary,
                            secondaryLabel: secondary
                        ),
                        at: 0
                    )
                }
            }
        }
        return results
    }

    private var surahSections: [QuickJumpSurahSection] {
        let mode = sortOption.sortModeKind
        let built = store.engine.buildSurahListItems(
            mode: mode,
            surahIdsOverride: nil,
            isListView: true,
            numColumns: 1,
            juzHeaders: mode.showsJuzHeaders
        )
        return QuickJumpSurahSection.sections(of: built.items)
    }

    /// `nil` while the verses of the rewayah on screen load.
    private var maxAyahForSelectedSurah: UInt16? {
        MushafSearchVerses.lastAyah(
            ofSurah: selectedAyahSurah,
            rewayah: store.rewayah,
            units: units(forSurah: selectedAyahSurah)
        )
    }

    public var body: some View {
        let theme = store.themeSpec
        let searchPlaceholder = t(
            "reader:search.placeholder",
            fallbackEn: "Search surahs, ayahs, pages, or juz…",
            fallbackAr: "ابحث عن سورة أو آية أو صفحة أو جزء…"
        )
        let sheetTitle = isRTL ? "انتقال سريع" : "Quick Jump"
        let closeTitle = t("common:actions.close", fallbackEn: "Close", fallbackAr: "إغلاق")

        NavigationStack {
            VStack(spacing: 12) {
                // Smart Arabic / English search field
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(theme.textSecondary.opacity(0.7))
                    TextField(searchPlaceholder, text: $query)
                        .font(BayaanFont.ui(size: 14.5, weight: .regular, language: activeLanguage))
                        .foregroundStyle(theme.text)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("quick_jump_search_field")
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(theme.textSecondary)
                        }
                        .accessibilityLabel(t("common:actions.clear", fallbackEn: "Clear", fallbackAr: "مسح"))
                        .accessibilityIdentifier("quick_jump_clear_search")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(theme.sheetCardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(theme.sheetCardBorder, lineWidth: 1)
                )
                .padding(.horizontal, 16)

                if trimmedQuery.isEmpty {
                    placesToReturnTo(theme: theme)
                }

                if !trimmedQuery.isEmpty {
                    searchResultsList(theme: theme)
                } else {
                    // Horizontally scrollable pill tabs covering Surah, Page, Juz, Hizb / Rub', Ayah
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(QuickJumpTab.allCases) { tab in
                                let active = selectedTab == tab
                                Button {
                                    selectedTab = tab
                                } label: {
                                    Text(localizedTabTitle(tab))
                                        .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: activeLanguage))
                                        .foregroundStyle(active ? theme.background : theme.text)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 7)
                                        .background(
                                            active ? theme.accent : theme.sheetCardBackground,
                                            in: Capsule()
                                        )
                                        .overlay(
                                            Capsule().stroke(active ? .clear : theme.sheetCardBorder, lineWidth: 1)
                                        )
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier(tab.accessibilityId)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    switch selectedTab {
                    case .surahs:
                        surahsBrowseTab(theme: theme)
                    case .page:
                        pageBrowseTab(theme: theme)
                    case .juz:
                        juzBrowseTab(theme: theme)
                    case .hizb:
                        hizbAndRubBrowseTab(theme: theme)
                    case .ayah:
                        ayahBrowseTab(theme: theme)
                    }
                }
            }
            .padding(.top, 12)
            .background(theme.background)
            .navigationTitle(sheetTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(closeTitle) { dismiss() }
                        .accessibilityIdentifier("quick_jump_close")
                }
            }
            .onAppear {
                searchHistory = MushafSearchHistoryItem.load(from: store.engine)
                sortOption = SurahBrowsePreferences.sortOption(engine: store.engine) ?? .asc
                if let currentSurah = MushafMetadata.surahOnPageFallback(
                    store.currentPage,
                    surahs: store.surahs,
                    script: store.script
                ) {
                    selectedAyahSurah = currentSurah.id
                }
            }
            .task(id: trimmedQuery) {
                await runQuranSearch(trimmedQuery)
            }
            .task(id: selectedLemmaId) {
                await loadLemmaHits(selectedLemmaId)
            }
            .task(id: unitsRequest) {
                await loadVerseUnits(unitsRequest)
            }
        }
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .accessibilityIdentifier("quick_jump_sheet")
    }

    /// Recent reads, bookmarks and the results opened last, in the order of the React Native app.
    @ViewBuilder
    private func placesToReturnTo(theme: MushafReadingThemeSpec) -> some View {
        if !store.recentReads.isEmpty {
            QuickJumpRecentReadChips(
                store: store,
                surahName: { localizedSurahName($0) },
                pageLabel: { localizedPageLabel($0) },
                onOpen: { dismiss() }
            )
        }
        if !store.bookmarks.isEmpty {
            QuickJumpBookmarkChips(
                store: store,
                surahName: { localizedSurahName(forId: $0) },
                onOpen: { dismiss() }
            )
        }
        if !searchHistory.isEmpty {
            recentSearches(theme: theme)
        }
    }

    // MARK: - Search Results (Navigation Commands + Live Rust Verse Search)

    private var quranStatus: MushafQuranStatus {
        MushafQuranStatus(
            hasRows: quranResults != nil || !suggestedRoots.isEmpty,
            isQuranQuery: store.engine.isQuranQuery(trimmedQuery),
            answered: searchedQuery == trimmedQuery,
            failed: quranSearchFailed
        )
    }

    @ViewBuilder
    private func searchResultsList(theme: MushafReadingThemeSpec) -> some View {
        let nav = showsNavigationResults ? searchResults : []
        let quran = quranResults
        let hasQuranRows = quran != nil || !suggestedRoots.isEmpty
        let status = quranStatus
        if nav.isEmpty && !hasQuranRows && status == .idle {
            noSearchResults(theme: theme)
        } else {
            List {
                if !nav.isEmpty {
                    navigationSection(nav, theme: theme)
                }

                if hasQuranRows {
                    quranSection(quran, theme: theme)
                }

                if status != .idle {
                    quranStatusRow(status, theme: theme)
                        .listRowBackground(theme.background)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    /// `common:status.noResults`, with the ayah hint under a Quran query (`MushafSearchView.tsx`).
    private func noSearchResults(theme: MushafReadingThemeSpec) -> some View {
        VStack(spacing: 6) {
            Spacer()
            Text(t("common:status.noResults", fallbackEn: "No results found", fallbackAr: "لا توجد نتائج"))
                .font(BayaanFont.ui(size: 15, weight: .semibold, language: activeLanguage))
                .foregroundStyle(theme.textSecondary.opacity(0.65))
            if store.engine.isQuranQuery(trimmedQuery) {
                Text(QuranResultCopy.noResultsHint(isQuranQuery: true, engine: store.engine, language: activeLanguage))
                    .font(BayaanFont.ui(size: 13.5, weight: .regular, language: activeLanguage))
                    .foregroundStyle(theme.textSecondary.opacity(0.65))
            }
            Spacer()
        }
        .multilineTextAlignment(.center)
        .padding()
        .accessibilityIdentifier("quick_jump_no_results")
    }

    @ViewBuilder
    private func quranStatusRow(_ status: MushafQuranStatus, theme: MushafReadingThemeSpec) -> some View {
        switch status {
        case .idle:
            EmptyView()
        case .searching:
            Text(QuranResultCopy.searching(engine: store.engine, language: activeLanguage))
                .font(BayaanFont.ui(size: 13, weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .accessibilityIdentifier("quick_jump_quran_searching")
        case .failed:
            QuranSearchFailedRowView(engine: store.engine)
        }
    }

    private func navigationSection(_ nav: [QuickJumpResult], theme: MushafReadingThemeSpec) -> some View {
        Section {
            ForEach(nav) { result in
                navigationRow(result, theme: theme)
            }
        } header: {
            Text(isRTL ? "انتقال إلى" : "JUMP TO")
                .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: activeLanguage))
                .tracking(headerTracking)
                .foregroundStyle(theme.sectionLabelColor)
        }
    }

    private func navigationRow(_ result: QuickJumpResult, theme: MushafReadingThemeSpec) -> some View {
        let labels = localizedResultLabels(for: result)
        return Button {
            applyResult(result)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(labels.primary)
                        .font(BayaanFont.ui(size: 15, weight: .semibold, language: activeLanguage))
                        .foregroundStyle(theme.text)
                    Text(labels.secondary)
                        .font(BayaanFont.ui(size: 12, weight: .regular, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                }
                Spacer()
                Image(systemName: "arrow.forward")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
        }
        .listRowBackground(theme.background)
        .accessibilityIdentifier("quick_jump_result_\(result.id)")
    }

    /// The rows read `\.bayaanTheme`, which the reader sets on this sheet to its reading theme.
    private func quranSection(_ results: MushafQuranResults?, theme: MushafReadingThemeSpec) -> some View {
        Section {
            quranRows(results, theme: theme)
                .listRowBackground(theme.background)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
        } header: {
            if let results, rootResult == nil {
                quranSectionHeader(results, theme: theme)
            }
        }
    }

    @ViewBuilder
    private func quranRows(_ results: MushafQuranResults?, theme: MushafReadingThemeSpec) -> some View {
        let engine = store.engine
        if let rootResult {
            QuranRootHeaderView(root: rootResult.root, engine: engine)
        }
        if let note = results.flatMap({ quranNote($0.note) }) {
            Text(note)
                .font(BayaanFont.ui(size: 12.5, weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.text)
                .padding(.horizontal, 18)
                .padding(.vertical, 6)
                .accessibilityIdentifier("quick_jump_quran_note")
        }
        if let rootResult {
            if !rootResult.lemmas.isEmpty {
                QuranRootLemmaChipsView(
                    lemmas: rootResult.lemmas,
                    totalWords: rootResult.root.words,
                    selectedLemmaId: $selectedLemmaId,
                    engine: engine
                )
            }
        } else {
            rootSuggestionRow
        }
        if let results {
            quranHitRows(results)
        }
        if rootResult != nil {
            rootSuggestionRow
        }
    }

    @ViewBuilder
    private var rootSuggestionRow: some View {
        if !suggestedRoots.isEmpty {
            QuranRootSuggestionsView(roots: suggestedRoots, engine: store.engine, onSelectRoot: searchRoot)
        }
    }

    @ViewBuilder
    private func quranHitRows(_ results: MushafQuranResults) -> some View {
        let ellipsis = t("reader:quranSearch.ellipsis", fallbackEn: "…", fallbackAr: "…")
        ForEach(results.visibleHits) { hit in
            QuranVerseHitRowView(
                // The row draws the part around the match; `openHit` keeps the whole hit.
                hit: hit.cutToSnippet(ellipsis: ellipsis),
                engine: store.engine,
                renderer: store.renderer,
                label: hitLabel(hit)
            ) {
                openHit(hit)
                dismiss()
            }
        }
        if results.nextPageCount > 0 {
            showMoreRow(results.nextPageCount)
        }
    }

    private func showMoreRow(_ count: Int) -> some View {
        Button {
            visibleQuranCount += M5SearchLayoutConstants.quranPageSize
        } label: {
            Text(showMoreLabel(count))
                .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: activeLanguage))
                .foregroundStyle(store.themeSpec.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick_jump_quran_show_more")
    }

    private func quranSectionHeader(
        _ results: MushafQuranResults,
        theme: MushafReadingThemeSpec
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(t("common:terms.ayahs", fallbackEn: "Ayahs", fallbackAr: "آيات"))
                .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: activeLanguage))
                .textCase(isRTL ? nil : .uppercase)
                .tracking(headerTracking)
                .foregroundStyle(theme.sectionLabelColor)
            Spacer()
            Text(quranSummary(results))
                .font(BayaanFont.ui(size: 12, weight: .medium, language: activeLanguage))
                .textCase(nil)
                .foregroundStyle(theme.textSecondary)
                .accessibilityIdentifier("quick_jump_quran_summary")
        }
    }

    // MARK: - Recent searches

    private func recentSearches(theme: MushafReadingThemeSpec) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(t("reader:search.recentSearches", fallbackEn: "Recent searches", fallbackAr: "عمليات البحث الأخيرة"))
                    .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: activeLanguage))
                    .foregroundStyle(theme.text)
                Spacer()
                Button(action: clearSearchHistory) {
                    Text(t("common:actions.clear", fallbackEn: "Clear", fallbackAr: "مسح"))
                        .font(BayaanFont.ui(size: 12.5, weight: .medium, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("quick_jump_clear_history")
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(searchHistory.enumerated()), id: \.offset) { index, item in
                        historyChip(item, index: index, theme: theme)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func historyChip(
        _ item: MushafSearchHistoryItem,
        index: Int,
        theme: MushafReadingThemeSpec
    ) -> some View {
        Button {
            openHistoryItem(item)
            dismiss()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "clock")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.textSecondary)
                Text(historyLabel(item))
                    .font(BayaanFont.ui(size: 12, weight: .medium, language: activeLanguage))
                    .foregroundStyle(theme.text)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.sheetCardBackground, in: Capsule())
            .overlay(Capsule().stroke(theme.sheetCardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick_jump_history_\(index)")
    }

    private func historyLabel(_ item: MushafSearchHistoryItem) -> String {
        let label = localizedDigits(item.label)
        guard item.needsHafsLabel(shown: store.rewayah) else { return label }
        return "\(label) · \(store.localizedShortRewayahLabel(.hafs))"
    }

    private func openHistoryItem(_ item: MushafSearchHistoryItem) {
        let anchorUnits = item.anchorSurah.map { self.units(forSurah: $0) } ?? []
        switch item.destination(rewayah: store.rewayah, units: anchorUnits) {
        case .verse(let verseKey):
            openFoundVerse(verseKey, words: item.flashWords(of: verseKey))
        case .pageOfVerse(let verseKey):
            store.jumpToVerse(verseKey)
        case .page(let page):
            store.jumpToPage(page)
        case .surah(let surahId):
            store.jumpToSurah(surahId)
        case nil:
            break
        }
    }

    /// Flashes a verse with the words a search matched in it, as when it was found.
    private func openFoundVerse(_ verseKey: VerseKey, words: [UInt16]) {
        guard let first = words.first else {
            store.highlightSearchResult(verseKey: verseKey)
            return
        }
        store.flashVerse(verseKey, word: first, flashWords: words, units: units(forSurah: verseKey.surah))
    }

    private static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    /// Reads the saved list again: another window may have added to it.
    private func remember(_ item: MushafSearchHistoryItem) {
        let saved = MushafSearchHistoryItem.load(from: store.engine)
        searchHistory = MushafSearchHistoryItem.adding(item, to: saved)
        MushafSearchHistoryItem.save(searchHistory, to: store.engine, now: item.timestamp)
    }

    private func clearSearchHistory() {
        searchHistory = []
        MushafSearchHistoryItem.save([], to: store.engine, now: Self.nowMs())
    }

    private func historyItem(for result: QuickJumpResult) -> MushafSearchHistoryItem? {
        let label = localizedResultLabels(for: result).primary
        let now = Self.nowMs()
        switch result {
        case .surah(let surah, _, _, _):
            let name = localizedSurahName(surah)
            return MushafSearchHistoryItem(type: .surah, label: name, surahId: Int(surah.id), timestamp: now)
        case .verse:
            guard let target = navigationVerseTarget else { return nil }
            let name = target.rewayah == .hafs
                ? label
                : "\(label) · \(store.localizedShortRewayahLabel(target.rewayah))"
            return MushafSearchHistoryItem(target: target, label: name, timestamp: now)
        case .page(let page, _, _):
            return MushafSearchHistoryItem(type: .page, label: label, page: Int(page), timestamp: now)
        case .juz(let juz, let startPage, _, _):
            return MushafSearchHistoryItem(
                type: .juz,
                label: label,
                page: Int(startPage),
                juz: Int(juz),
                timestamp: now
            )
        case .hizb(_, let startPage, _, _):
            return MushafSearchHistoryItem(type: .page, label: label, page: Int(startPage), timestamp: now)
        }
    }

    private func openHit(_ hit: SearchHit) {
        let target = MushafSearchVerses.hitTarget(
            verseKey: hit.verseKey,
            position: hit.matchedPositions.first ?? 1,
            rewayah: store.rewayah,
            units: units(forSurah: hit.verseKey.surah)
        )
        // Without a verse to name (its verses still load) there is nothing to list.
        if let target {
            let flash = MushafSearchHistoryItem.Flash(
                verseKey: hit.verseKey.keyString,
                positions: hit.matchedPositions
            )
            remember(MushafSearchHistoryItem(
                target: target,
                label: hitLabel(hit),
                flash: flash,
                timestamp: Self.nowMs()
            ))
        }
        openFoundVerse(hit.verseKey, words: hit.matchedPositions.compactMap { UInt16(exactly: $0) })
    }

    // MARK: - Tab 1: Surah (1–114)

    @ViewBuilder
    private func surahsBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        surahSortBar(theme: theme)
        surahList(theme: theme)
    }

    private func surahSortBar(theme: MushafReadingThemeSpec) -> some View {
        let totalSurahsCount = store.surahs.isEmpty ? 114 : store.surahs.count
        return HStack(spacing: 8) {
            ForEach(SurahBrowseSortOption.allCases) { option in
                surahSortButton(option, theme: theme)
            }
            Spacer()
            Text(localizedSurahCount(totalSurahsCount))
                .font(BayaanFont.ui(size: 11.5, weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.textSecondary.opacity(0.7))
        }
        .padding(.horizontal, 16)
    }

    private func surahSortButton(_ option: SurahBrowseSortOption, theme: MushafReadingThemeSpec) -> some View {
        let active = sortOption == option
        return Button {
            sortOption = option
            SurahBrowsePreferences.save(option, engine: store.engine)
        } label: {
            Label(localizedSortTitle(option), systemImage: option.systemImage)
                .font(BayaanFont.ui(size: 11.5, weight: .semibold, language: activeLanguage))
                .foregroundStyle(active ? theme.background : theme.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    active ? theme.accent : theme.sheetCardBackground,
                    in: RoundedRectangle(cornerRadius: 8)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quick_jump_sort_\(option.rawValue)")
    }

    private func surahList(theme: MushafReadingThemeSpec) -> some View {
        let surahsById = Dictionary(store.surahs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return List {
            ForEach(surahSections) { section in
                Section {
                    ForEach(section.surahIds, id: \.self) { id in
                        if let surah = surahsById[id] {
                            surahRow(surah, theme: theme)
                        }
                    }
                } header: {
                    if let juz = section.juz {
                        juzHeading(juz, theme: theme)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func juzHeading(_ juz: UInt8, theme: MushafReadingThemeSpec) -> some View {
        let title = juz == 30
            ? t("reader:search.juzAmma", fallbackEn: "Juz 'Amma", fallbackAr: "جزء عمّ")
            : localizedJuzLabel(juz)
        return Text(title)
            .font(BayaanFont.ui(size: 12, weight: .semibold, language: activeLanguage))
            .textCase(nil)
            .foregroundStyle(theme.textSecondary)
    }

    private func surahRow(_ surah: SurahMeta, theme: MushafReadingThemeSpec) -> some View {
        let page = MushafMetadata.fromMadaniPage(surah.startPage, script: store.script)
        let versesText = localizedAyahCount(Int(surah.versesCount))
        let pageText = localizedPageLabel(page)
        let revKey = surah.revelationPlace == .makkah ? "common:revelation.Makkah" : "common:revelation.Madinah"
        let revText = t(
            revKey,
            fallbackEn: surah.revelationPlace == .makkah ? "Meccan" : "Medinan",
            fallbackAr: surah.revelationPlace == .makkah ? "مكية" : "مدنية"
        )
        return Button {
            store.jumpToSurah(surah.id)
            dismiss()
        } label: {
            HStack {
                Text(localizedDigits(Int(surah.id)))
                    .font(BayaanFont.ui(size: 12, weight: .bold, language: activeLanguage))
                    .foregroundStyle(theme.accent)
                    .frame(width: 28, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(localizedSurahName(surah))
                        .font(BayaanFont.ui(size: 14.5, weight: .semibold, language: activeLanguage))
                        .foregroundStyle(theme.text)
                    Text(
                        isRTL
                            ? "\(revText) · \(versesText) · \(pageText)"
                            : "\(surah.translatedNameEnglish) · \(versesText) · \(pageText)"
                    )
                        .font(BayaanFont.ui(size: 11.5, weight: .regular, language: activeLanguage))
                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                }
                Spacer()
                if !isRTL {
                    Text(surah.nameArabic)
                        .font(MushafFontLoader.shared.arabicReadingFont(size: 18))
                        .foregroundStyle(theme.text)
                } else {
                    Text(pageText)
                        .font(BayaanFont.ui(size: 12, weight: .semibold, language: activeLanguage))
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .listRowBackground(theme.background)
        .accessibilityIdentifier("quick_jump_surah_\(surah.id)")
    }

    // MARK: - Tab 2: Page (1–604)

    @ViewBuilder
    private func pageBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        let milestones: [UInt16] = [1, 2, 50, 100, 150, 200, 250, 300, 350, 400, 450, 500, 550, 582, 604]
        let parsedPage = UInt16(QuickJumpParser.normalizeDigits(pageInput))
        let isValidPage = parsedPage.map { (1...store.totalPages).contains($0) } ?? false
        let rangeStr = "\(localizedDigits(1))–\(localizedDigits(Int(store.totalPages)))"
        let currentPageHint = localizedDigits(Int(store.currentPage))
        let pagePlaceholder = isRTL ? "مثلاً \(currentPageHint)" : "e.g. \(currentPageHint)"

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(isRTL ? "الانتقال إلى صفحة (\(rangeStr))" : "GO TO PAGE (1–\(store.totalPages))")
                        .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: activeLanguage))
                        .tracking(headerTracking)
                        .foregroundStyle(theme.sectionLabelColor)
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            TextField(pagePlaceholder, text: $pageInput)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .font(BayaanFont.ui(size: 14.5, weight: .regular, language: activeLanguage))
                                .foregroundStyle(theme.text)
                                .accessibilityIdentifier("quick_jump_page_input")

                            if !pageInput.isEmpty {
                                Button {
                                    pageInput = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(t("common:actions.clear", fallbackEn: "Clear", fallbackAr: "مسح"))
                                .accessibilityIdentifier("quick_jump_page_clear")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(theme.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(theme.sheetCardBorder, lineWidth: 1)
                        )

                        Button(t("common:keyboard.menus.go", fallbackEn: "Go", fallbackAr: "انتقال")) {
                            if let p = parsedPage, isValidPage {
                                store.jumpToPage(p)
                                dismiss()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                        .disabled(!isValidPage)
                        .accessibilityIdentifier("quick_jump_page_go")
                    }

                    if let p = parsedPage, isValidPage {
                        let surah = MushafMetadata.surahOnPageFallback(p, surahs: store.surahs, script: store.script)
                        let juz = MushafMetadata.juzForPage(p, script: store.script)
                        let rub = isRTL
                            ? MushafMetadata.rubArabicLabel(p, script: store.script)
                            : MushafMetadata.rubMarkerLabel(p, script: store.script)
                        Text("\(localizedPageLabel(p)) · \(localizedSurahName(surah)) · \(localizedJuzLabel(juz)) · \(rub)")
                            .font(BayaanFont.ui(size: 12, weight: .medium, language: activeLanguage))
                            .foregroundStyle(theme.accent)
                    }
                }
                .padding(16)
                .background(theme.sheetCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.sheetCardBorder, lineWidth: 1))

                Text(isRTL ? "صفحات سريعة" : "QUICK PAGE JUMPS")
                    .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: activeLanguage))
                    .tracking(headerTracking)
                    .foregroundStyle(theme.sectionLabelColor)
                    .padding(.horizontal, 4)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 8)], spacing: 8) {
                    ForEach(milestones, id: \.self) { p in
                        Button {
                            store.jumpToPage(p)
                            dismiss()
                        } label: {
                            Text(localizedDigits(Int(p)))
                                .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: activeLanguage))
                                .foregroundStyle(store.currentPage == p ? theme.background : theme.text)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    store.currentPage == p ? theme.accent : theme.sheetCardBackground,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(theme.sheetCardBorder, lineWidth: 1)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("quick_jump_milestone_page_\(p)")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("quick_jump_page_scroll")
    }

    // MARK: - Tab 3: Juz (1–30)

    @ViewBuilder
    private func juzBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        List(1...30, id: \.self) { j in
            let juz = UInt8(j)
            let startPage = MushafMetadata.startPageForJuz(juz, script: store.script)
            let opening = MushafMetadata.surahOnPageFallback(startPage, surahs: store.surahs, script: store.script)
            Button {
                store.jumpToJuz(juz)
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(localizedJuzBrowseTitle(j))
                            .font(BayaanFont.ui(size: 14.5, weight: .semibold, language: activeLanguage))
                            .foregroundStyle(theme.text)
                        Text(
                            isRTL
                                ? (opening?.nameArabic ?? "")
                                : "\(opening?.name ?? "") · \(opening?.nameArabic ?? "")"
                        )
                            .font(BayaanFont.ui(size: 12, weight: .regular, language: activeLanguage))
                            .foregroundStyle(theme.textSecondary.opacity(0.75))
                    }
                    Spacer()
                    Text(localizedPageLabel(startPage))
                        .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: activeLanguage))
                        .foregroundStyle(theme.accent)
                }
            }
            .listRowBackground(theme.background)
            .accessibilityIdentifier("quick_jump_juz_\(j)")
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Tab 4: Hizb (1–60) & Rub' Quarters (1–240)

    @ViewBuilder
    private func hizbAndRubBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        List(1...60, id: \.self) { h in
            let hizb = UInt8(h)
            let startPage = MushafMetadata.startPageForHizb(hizb, script: store.script)
            let juz = MushafMetadata.juzForPage(startPage, script: store.script)
            let opening = MushafMetadata.surahOnPageFallback(startPage, surahs: store.surahs, script: store.script)
            let isExpanded = expandedHizb == hizb

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button {
                        store.jumpToHizb(hizb)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(
                                    isRTL
                                        ? "الحزب \(localizedDigits(h))"
                                        : "Hizb \(h) · الحزب \(MushafMetadata.toEasternArabicDigits(h))"
                                )
                                    .font(BayaanFont.ui(size: 14, weight: .semibold, language: activeLanguage))
                                    .foregroundStyle(theme.text)
                                Text("\(localizedJuzLabel(juz)) · \(localizedSurahName(opening))")
                                    .font(BayaanFont.ui(size: 12, weight: .regular, language: activeLanguage))
                                    .foregroundStyle(theme.textSecondary.opacity(0.75))
                            }
                            Spacer()
                            Text(localizedPageLabel(startPage))
                                .font(BayaanFont.ui(size: 12.5, weight: .semibold, language: activeLanguage))
                                .foregroundStyle(theme.accent)
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            expandedHizb = isExpanded ? nil : hizb
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.up.circle" : "chevron.down.circle")
                            .font(.system(size: 16))
                            .foregroundStyle(theme.textSecondary.opacity(0.7))
                            .padding(.leading, 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        isRTL
                            ? "عرض أرباع الحزب \(localizedDigits(h))"
                            : "Show Rub' quarters for Hizb \(h)"
                    )
                }

                if isExpanded {
                    HStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { q in
                            let rubNumber = (h - 1) * 4 + q + 1
                            let rubPage = MushafMetadata.startPageForRub(rubNumber, script: store.script)
                            Button {
                                store.jumpToPage(rubPage)
                                dismiss()
                            } label: {
                                VStack(spacing: 2) {
                                    Text(localizedQuarterLabel(q))
                                        .font(BayaanFont.ui(size: 11.5, weight: .semibold, language: activeLanguage))
                                        .foregroundStyle(theme.text)
                                    Text(isRTL ? "ص \(localizedDigits(Int(rubPage)))" : "p.\(rubPage)")
                                        .font(BayaanFont.ui(size: 10.5, weight: .regular, language: activeLanguage))
                                        .foregroundStyle(theme.accent)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(theme.sheetCardBackground, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.sheetCardBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listRowBackground(theme.background)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Tab 5: Ayah (Surah 1–114 : Ayah)

    @ViewBuilder
    private func ayahBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        let parsedAyah = UInt16(QuickJumpParser.normalizeDigits(ayahNumberInput))
        let target = ayahTabTarget(parsedAyah)
        let ayahRangeStr = maxAyahForSelectedSurah.map { "\(localizedDigits(1))–\(localizedDigits(Int($0)))" } ?? ""

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(isRTL ? "الانتقال إلى سورة وآية" : "GO TO SURAH & AYAH")
                        .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: activeLanguage))
                        .tracking(headerTracking)
                        .foregroundStyle(theme.sectionLabelColor)

                    Picker(
                        t("common:terms.surah", fallbackEn: "Surah", fallbackAr: "سورة"),
                        selection: $selectedAyahSurah
                    ) {
                        ForEach(store.surahs) { surah in
                            Text(
                                isRTL
                                    ? "\(localizedDigits(Int(surah.id))). \(surah.nameArabic)"
                                    : "\(surah.id). \(surah.name) · \(surah.nameArabic)"
                            )
                            .tag(surah.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(theme.accent)

                    HStack(spacing: 10) {
                        Text(ayahFieldLabel(range: ayahRangeStr))
                            .font(BayaanFont.ui(size: 13.5, weight: .medium, language: activeLanguage))
                            .foregroundStyle(theme.textSecondary)
                        HStack(spacing: 6) {
                            TextField(ayahRangeStr, text: $ayahNumberInput)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .font(BayaanFont.ui(size: 14.5, weight: .regular, language: activeLanguage))
                                .foregroundStyle(theme.text)
                                .accessibilityIdentifier("quick_jump_ayah_input")

                            if !ayahNumberInput.isEmpty {
                                Button {
                                    ayahNumberInput = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(theme.textSecondary.opacity(0.75))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(t("common:actions.clear", fallbackEn: "Clear", fallbackAr: "مسح"))
                                .accessibilityIdentifier("quick_jump_ayah_clear")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(theme.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(theme.sheetCardBorder, lineWidth: 1)
                        )
                        Button(isRTL ? "فتح" : "Open") {
                            if let target {
                                store.openSearchTarget(target)
                                dismiss()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                        .disabled(target == nil)
                        .accessibilityIdentifier("quick_jump_ayah_open")
                    }
                }
                .padding(16)
                .background(theme.sheetCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.sheetCardBorder, lineWidth: 1))
            }
            .padding(.horizontal, 16)
        }
        .onChange(of: maxAyahForSelectedSurah) { _, lastAyah in
            if let lastAyah,
               let current = UInt16(QuickJumpParser.normalizeDigits(ayahNumberInput)),
               current > lastAyah {
                ayahNumberInput = "1"
            }
        }
    }

    // MARK: - Helpers

    private func ayahTabTarget(_ ayah: UInt16?) -> MushafVerseTarget? {
        guard let ayah else { return nil }
        return MushafSearchVerses.queryTarget(
            surah: selectedAyahSurah,
            ayah: Int(ayah),
            rewayah: store.rewayah,
            units: units(forSurah: selectedAyahSurah)
        )
    }

    private func ayahFieldLabel(range: String) -> String {
        var label = t("common:terms.ayah", fallbackEn: "Ayah", fallbackAr: "آية")
        if !range.isEmpty { label += " (\(range))" }
        guard store.rewayah != .hafs else { return label }
        return "\(label) · \(store.localizedShortRewayahLabel(store.rewayah))"
    }

    private func applyResult(_ result: QuickJumpResult) {
        if let item = historyItem(for: result) { remember(item) }
        switch result {
        case .surah(let surah, _, _, _):
            store.jumpToSurah(surah.id)
        case .verse(let vk, _, _, _):
            if let target = navigationVerseTarget {
                store.openSearchTarget(target)
            } else {
                store.highlightSearchResult(verseKey: vk)
            }
        case .page(let p, _, _):
            store.jumpToPage(p)
        case .juz(let j, _, _, _):
            store.jumpToJuz(j)
        case .hizb(let h, _, _, _):
            store.jumpToHizb(h)
        }
    }

    private static func quarterLabel(_ quarter: Int) -> String {
        switch quarter {
        case 0: return "Start"
        case 1: return "¼"
        case 2: return "½"
        default: return "¾"
        }
    }
}
