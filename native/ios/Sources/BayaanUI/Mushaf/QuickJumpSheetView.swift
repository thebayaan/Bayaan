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

private enum SurahSortOrder: String, CaseIterable, Identifiable {
    case ascending = "1–114"
    case descending = "114–1"

    var id: String { rawValue }
}

/// Production Bayaan Quick Jump Sheet:
/// - Arabic & English smart search filtering (`2:255`, `page 42` / `صفحة ٤٢`, `juz 30` / `amma`,
///   `hizb 15`, `rub 10`, `kursi`, Surah Arabic/English names via Rust `parseNavigationCommand`,
///   plus live Rust `searchQuran` verse hits with 3.5s highlight flash)
/// - Bookmark quick-jump chips
/// - Full browse tabs for Surah (1–114), Page (1–604), Juz (1–30), Hizb (1–60) & Rub' (1–240), and Ayah jump.
public struct QuickJumpSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable public var store: MushafReaderStore

    @State private var query: String = ""
    @State private var quranTextHits: [SearchHit] = []
    @State private var isSearchingQuranText: Bool = false
    @State private var selectedTab: QuickJumpTab = .surahs
    @State private var sortOrder: SurahSortOrder = .ascending
    @State private var pageInput: String = ""
    @State private var selectedAyahSurah: UInt16 = 2
    @State private var ayahNumberInput: String = ""
    @State private var expandedHizb: UInt8? = nil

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

    private func localizedSortTitle(_ order: SurahSortOrder) -> String {
        switch order {
        case .ascending:
            return "\(localizedDigits(1))–\(localizedDigits(114))"
        case .descending:
            return "\(localizedDigits(114))–\(localizedDigits(1))"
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

        case .verse(let vk, _, _, _):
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

    private var searchResults: [QuickJumpResult] {
        guard !trimmedQuery.isEmpty else { return [] }
        var results = QuickJumpParser.parse(
            rawQuery: trimmedQuery,
            script: store.script,
            surahs: store.surahs,
            engine: store.engine
        )
        // Also support explicit `rub N` / `ربع N` (1–240)
        let norm = QuickJumpParser.normalizeDigits(trimmedQuery).lowercased()
        for prefix in ["rub ", "rub' ", "quarter ", "ربع "] {
            if norm.hasPrefix(prefix) {
                let rest = String(norm.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if let r = Int(rest), (1...240).contains(r) {
                    let targetPage = Self.startPageForRub(r, script: store.script)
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

    /// Determines whether `rawQuery` should trigger an asynchronous full-text FTS5 ayah search
    /// (requires at least 2 characters and at least one non-digit/non-separator character).
    nonisolated public static func shouldRunFullTextSearch(for rawQuery: String) -> Bool {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return false }
        return trimmed.contains(where: { !$0.isNumber && $0 != ":" && $0 != "-" })
    }

    private var sortedSurahs: [SurahMeta] {
        sortOrder == .ascending ? store.surahs : store.surahs.reversed()
    }

    private var maxAyahForSelectedSurah: UInt16 {
        let count = store.surahs.first { $0.id == selectedAyahSurah }?.versesCount
            ?? QuranCatalog.verseCount(forSurah: selectedAyahSurah)
        return max(1, count)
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

                // Bookmark quick-jump chips
                if !store.bookmarks.isEmpty && trimmedQuery.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.bookmarks.prefix(10)) { bm in
                                Button {
                                    store.highlightSearchResult(verseKey: bm.verseKey)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "bookmark.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(theme.bookmarkRibbon)
                                        let surahName = localizedSurahName(forId: bm.verseKey.surah)
                                        let chipTitle = (bm.label?.isEmpty == false && !isRTL)
                                            ? bm.label!
                                            : surahName
                                        Text("\(chipTitle) \(localizedDigits(bm.verseKey.keyString))")
                                            .font(BayaanFont.ui(size: 12, weight: .medium, language: activeLanguage))
                                            .foregroundStyle(theme.text)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(theme.sheetCardBackground, in: Capsule())
                                    .overlay(Capsule().stroke(theme.sheetCardBorder, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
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
                if let currentSurah = MushafMetadata.surahOnPageFallback(
                    store.currentPage,
                    surahs: store.surahs,
                    script: store.script
                ) {
                    selectedAyahSurah = currentSurah.id
                }
            }
            .task(id: trimmedQuery) {
                let currentQuery = trimmedQuery
                guard Self.shouldRunFullTextSearch(for: currentQuery) else {
                    quranTextHits = []
                    isSearchingQuranText = false
                    return
                }
                isSearchingQuranText = true
                try? await Task.sleep(nanoseconds: 160_000_000)
                guard !Task.isCancelled else { return }
                let eng = store.engine
                let hits = await Task.detached(priority: .userInitiated) {
                    eng.searchQuran(query: currentQuery, limit: 15, offset: 0)
                }.value
                guard !Task.isCancelled else { return }
                quranTextHits = hits
                isSearchingQuranText = false
            }
        }
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .accessibilityIdentifier("quick_jump_sheet")
    }

    // MARK: - Search Results (Navigation Commands + Live Rust Verse Search)

    @ViewBuilder
    private func searchResultsList(theme: MushafReadingThemeSpec) -> some View {
        let nav = searchResults
        let textHits = quranTextHits
        if nav.isEmpty && textHits.isEmpty {
            Spacer()
            Text(
                isSearchingQuranText
                    ? t("reader:quranSearch.searching", fallbackEn: "Searching the Quran…", fallbackAr: "جارٍ البحث في القرآن…")
                    : t(
                        "reader:quranSearch.noAyahs",
                        params: [TranslationParam(key: "query", value: trimmedQuery)],
                        fallbackEn: "No ayah contains “\(trimmedQuery)”",
                        fallbackAr: "لا توجد آية فيها «\(trimmedQuery)»"
                    )
            )
                .font(BayaanFont.ui(size: 13.5, weight: .regular, language: activeLanguage))
                .foregroundStyle(theme.textSecondary.opacity(0.65))
                .multilineTextAlignment(.center)
                .padding()
            Spacer()
        } else {
            List {
                if !nav.isEmpty {
                    Section {
                        ForEach(nav) { result in
                            let labels = localizedResultLabels(for: result)
                            Button {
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
                    } header: {
                        Text(isRTL ? "انتقال إلى" : "JUMP TO")
                            .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: activeLanguage))
                            .tracking(headerTracking)
                            .foregroundStyle(theme.sectionLabelColor)
                    }
                }

                if !textHits.isEmpty {
                    Section {
                        ForEach(textHits) { hit in
                            let surahName = localizedSurahName(forId: hit.verseKey.surah)
                            Button {
                                store.highlightSearchResult(verseKey: hit.verseKey)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("\(surahName) \(localizedDigits(hit.verseKey.keyString))")
                                            .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: activeLanguage))
                                            .foregroundStyle(theme.accent)
                                        Spacer()
                                        Image(systemName: "arrow.forward")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(theme.textSecondary)
                                    }
                                    if !hit.arabicSnippet.isEmpty {
                                        Text(hit.arabicSnippet)
                                            .font(MushafFontLoader.shared.arabicReadingFont(size: 17))
                                            .foregroundStyle(theme.text)
                                            .frame(maxWidth: .infinity, alignment: .trailing)
                                            .lineLimit(2)
                                            .environment(\.layoutDirection, .rightToLeft)
                                    }
                                    if !hit.translationSnippet.isEmpty {
                                        Text(hit.translationSnippet)
                                            .font(BayaanFont.ui(size: 12, weight: .regular, language: activeLanguage))
                                            .foregroundStyle(theme.textSecondary)
                                            .lineLimit(2)
                                    }
                                }
                            }
                            .listRowBackground(theme.background)
                        }
                    } header: {
                        Text(t("common:terms.ayahs", fallbackEn: "Ayahs", fallbackAr: "آيات"))
                            .font(BayaanFont.ui(size: 10.5, weight: .semibold, language: activeLanguage))
                            .textCase(isRTL ? nil : .uppercase)
                            .tracking(headerTracking)
                            .foregroundStyle(theme.sectionLabelColor)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - Tab 1: Surah (1–114)

    @ViewBuilder
    private func surahsBrowseTab(theme: MushafReadingThemeSpec) -> some View {
        let totalSurahsCount = store.surahs.isEmpty ? 114 : store.surahs.count
        HStack(spacing: 8) {
            ForEach(SurahSortOrder.allCases) { order in
                let active = sortOrder == order
                Button {
                    sortOrder = order
                } label: {
                    Text(localizedSortTitle(order))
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
            }
            Spacer()
            Text(localizedSurahCount(totalSurahsCount))
                .font(BayaanFont.ui(size: 11.5, weight: .medium, language: activeLanguage))
                .foregroundStyle(theme.textSecondary.opacity(0.7))
        }
        .padding(.horizontal, 16)

        List(sortedSurahs) { surah in
            let page = MushafMetadata.fromMadaniPage(surah.startPage, script: store.script)
            let versesText = localizedAyahCount(Int(surah.versesCount))
            let pageText = localizedPageLabel(page)
            let revKey = surah.revelationPlace == .makkah ? "common:revelation.Makkah" : "common:revelation.Madinah"
            let revText = t(
                revKey,
                fallbackEn: surah.revelationPlace == .makkah ? "Meccan" : "Medinan",
                fallbackAr: surah.revelationPlace == .makkah ? "مكية" : "مدنية"
            )
            Button {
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
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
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
                            let rubPage = Self.startPageForRub(rubNumber, script: store.script)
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
        let isValidAyah = parsedAyah.map { (1...maxAyahForSelectedSurah).contains($0) } ?? false
        let ayahRangeStr = "\(localizedDigits(1))–\(localizedDigits(Int(maxAyahForSelectedSurah)))"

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
                        Text("\(t("common:terms.ayah", fallbackEn: "Ayah", fallbackAr: "آية")) (\(ayahRangeStr))")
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
                            if let ayah = parsedAyah, isValidAyah {
                                let vk = VerseKey(surah: selectedAyahSurah, ayah: ayah)
                                store.highlightSearchResult(verseKey: vk)
                                dismiss()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                        .disabled(!isValidAyah)
                        .accessibilityIdentifier("quick_jump_ayah_open")
                    }
                }
                .padding(16)
                .background(theme.sheetCardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.sheetCardBorder, lineWidth: 1))
            }
            .padding(.horizontal, 16)
        }
        .onChange(of: selectedAyahSurah) { _, _ in
            if let current = UInt16(QuickJumpParser.normalizeDigits(ayahNumberInput)),
               current > maxAyahForSelectedSurah {
                ayahNumberInput = "1"
            }
        }
    }

    // MARK: - Helpers

    private func applyResult(_ result: QuickJumpResult) {
        switch result {
        case .surah(let surah, _, _, _):
            store.jumpToSurah(surah.id)
        case .verse(let vk, _, _, _):
            store.highlightSearchResult(verseKey: vk)
        case .page(let p, _, _):
            store.jumpToPage(p)
        case .juz(let j, _, _, _):
            store.jumpToJuz(j)
        case .hizb(let h, _, _, _):
            store.jumpToHizb(h)
        }
    }

    private static func startPageForRub(_ rub: Int, script: MushafScript) -> UInt16 {
        let clampedRub = min(max(1, rub), 240)
        let hizb = UInt8(((clampedRub - 1) / 4) + 1)
        let quarter = (clampedRub - 1) % 4
        let hizbStart = Int(MushafMetadata.startPageForHizb(hizb, script: script))
        let hizbEnd = hizb < 60
            ? Int(MushafMetadata.startPageForHizb(hizb + 1, script: script))
            : Int(MushafRenderer.totalPagesAllRenderers) + 1
        let span = max(1, hizbEnd - hizbStart)
        let offset = (span * quarter) / 4
        return UInt16(min(Int(MushafRenderer.totalPagesAllRenderers), hizbStart + offset))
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
