import BayaanCoreModels
import SwiftUI

extension QuickJumpSheetView {
    // MARK: - Quran text results

    var quranResults: MushafQuranResults? {
        MushafQuranResults(
            outcome: quranOutcome,
            lemmaHits: selectedLemmaId == nil ? nil : lemmaHits,
            shown: visibleQuranCount,
            pageSize: M5SearchLayoutConstants.quranPageSize,
            rewayah: store.rewayah
        )
    }

    func runQuranSearch(_ currentQuery: String) async {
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

    func loadLemmaHits(_ lemmaId: UInt32?) async {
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

    var rootResult: QuranRootSearchHitsModel? {
        guard case let .root(_, _, result) = quranOutcome else { return nil }
        return result
    }

    /// Roots offered beside the results; the root on screen is not one of them.
    var suggestedRoots: [QuranRootModel] {
        switch quranOutcome {
        case .none:
            return []
        case let .text(_, roots):
            return roots
        case let .root(_, candidates, result):
            return candidates.filter { $0.id != result?.root.id }
        }
    }

    func searchRoot(_ root: QuranRootModel) {
        let keyword = t("reader:quranSearch.rootKeyword", fallbackEn: "root", fallbackAr: "جذر")
        query = store.engine.rootQueryString(root: root.root, keyword: keyword)
    }

    var showsNavigationResults: Bool {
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

    func quranSummary(_ results: MushafQuranResults) -> String {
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

    func quranNote(_ note: MushafQuranResults.Note) -> String? {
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

    func showMoreLabel(_ count: Int) -> String {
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

    var searchResults: [QuickJumpResult] {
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

    var surahSections: [QuickJumpSurahSection] {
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
    var maxAyahForSelectedSurah: UInt16? {
        MushafSearchVerses.lastAyah(
            ofSurah: selectedAyahSurah,
            rewayah: store.rewayah,
            units: units(forSurah: selectedAyahSurah)
        )
    }
}
