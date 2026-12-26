import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.VerseKey {
    func toFfi() -> BayaanFFI.VerseKey { BayaanFFI.VerseKey(surah: surah, ayah: ayah) }
}

extension BayaanFFI.VerseKey {
    func toCoreModel() -> BayaanCoreModels.VerseKey { BayaanCoreModels.VerseKey(surah: surah, ayah: ayah) }
}

extension BayaanFFI.FfiTajweedRuleGroup {
    func toCoreModel() -> BayaanCoreModels.TajweedRuleGroup {
        switch self {
        case .necessaryProlongation: return .necessaryProlongation
        case .obligatoryProlongation: return .obligatoryProlongation
        case .permissibleProlongation: return .permissibleProlongation
        case .normalProlongation: return .normalProlongation
        case .ghunnah: return .ghunnah
        case .qalqalah: return .qalqalah
        case .tafkhim: return .tafkhim
        case .silent: return .silent
        case .silah: return .silah
        }
    }
}

extension BayaanFFI.FfiTajweedRuleMeta {
    func toCoreModel() -> BayaanCoreModels.TajweedRuleMeta {
        BayaanCoreModels.TajweedRuleMeta(
            ruleId: ruleId,
            key: key,
            colorHex: colorHex,
            colorArgb: colorArgb,
            group: group.toCoreModel(),
            hafsOnly: hafsOnly,
            nameEn: nameEn,
            nameArabic: nameArabic
        )
    }
}

extension BayaanFFI.SurahMeta {
    func toCoreModel() -> BayaanCoreModels.SurahMeta {
        let place: BayaanCoreModels.RevelationPlace = revelationPlace == .makkah ? .makkah : .madinah
        let juz = CanonicalMadaniPageLookup.juzForPage(startPage)
        return BayaanCoreModels.SurahMeta(
            id: id,
            name: name,
            nameArabic: nameArabic,
            translatedNameEnglish: translatedNameEnglish,
            revelationPlace: place,
            revelationOrder: revelationOrder,
            versesCount: versesCount,
            startPage: startPage,
            endPage: endPage,
            juzStart: juz
        )
    }
}

extension BayaanCoreModels.SurahSortModeKind {
    func toFfi() -> BayaanFFI.FfiSurahSortMode {
        switch self {
        case .asc: return .asc
        case .desc: return .desc
        case .revelation: return .revelation
        }
    }
}

extension BayaanFFI.FfiJuzHeaderSection {
    func toCoreModel() -> BayaanCoreModels.JuzHeaderSectionModel {
        BayaanCoreModels.JuzHeaderSectionModel(
            juz: juz,
            startPage: startPage,
            labelEn: labelEn,
            labelAr: labelAr,
            surahIds: surahIds
        )
    }
}

extension BayaanFFI.FfiSurahListRow {
    func toCoreModel() -> BayaanCoreModels.SurahListRowModel {
        switch self {
        case let .juzHeader(juz, startPage, labelEn, labelAr, key):
            return .juzHeader(
                juz: juz,
                startPage: startPage,
                labelEn: labelEn,
                labelAr: labelAr,
                key: key
            )
        case let .surahRow(surahIds, cells, hasJuzStarts, key):
            return .surahRow(
                surahIds: surahIds,
                cells: cells.map {
                    BayaanCoreModels.SurahRowCellModel(surahId: $0.surahId, juzStart: $0.juzStart)
                },
                hasJuzStarts: hasJuzStarts,
                key: key
            )
        }
    }
}

extension BayaanFFI.FfiBuiltSurahList {
    func toCoreModel() -> BayaanCoreModels.BuiltSurahListModel {
        BayaanCoreModels.BuiltSurahListModel(
            items: items.map { $0.toCoreModel() },
            stickyIndices: stickyIndices
        )
    }
}

extension BayaanFFI.FfiRootSearchHits {
    func toCoreModel(
        pageResolver: (BayaanCoreModels.VerseKey) -> UInt16
    ) -> BayaanCoreModels.QuranRootSearchHitsModel {
        BayaanCoreModels.QuranRootSearchHitsModel(
            root: root.toCoreModel(),
            lemmas: lemmas.map { $0.toCoreModel() },
            hits: hits.map { h in
                let vk = h.verseKey.toCoreModel()
                return h.toCoreModel(pageNumber: pageResolver(vk))
            }
        )
    }
}

extension BayaanFFI.FfiQuranSearchOutcome {
    func toCoreModel(
        pageResolver: (BayaanCoreModels.VerseKey) -> UInt16
    ) -> BayaanCoreModels.QuranSearchOutcomeModel {
        switch self {
        case .none:
            return .none
        case let .text(result, rootSuggestions):
            let kind: BayaanCoreModels.QuranTextMatchKindModel = result.kind == .phrase ? .phrase : .allWords
            let hits = result.hits.map { h -> BayaanCoreModels.SearchHit in
                let vk = h.verseKey.toCoreModel()
                return h.toCoreModel(pageNumber: pageResolver(vk))
            }
            return .text(
                result: BayaanCoreModels.QuranTextSearchResultModel(
                    kind: kind,
                    hits: hits,
                    ayahCount: result.ayahCount,
                    occurrenceCount: result.occurrenceCount
                ),
                rootSuggestions: rootSuggestions.map { $0.toCoreModel() }
            )
        case let .root(letters, candidates, result):
            let mappedResult: BayaanCoreModels.QuranRootSearchHitsModel? = result.map { r in
                BayaanCoreModels.QuranRootSearchHitsModel(
                    root: r.root.toCoreModel(),
                    lemmas: r.lemmas.map { $0.toCoreModel() },
                    hits: r.hits.map { h in
                        let vk = h.verseKey.toCoreModel()
                        return h.toCoreModel(pageNumber: pageResolver(vk))
                    }
                )
            }
            return .root(
                letters: letters,
                candidates: candidates.map { $0.toCoreModel() },
                result: mappedResult
            )
        }
    }
}

enum CanonicalMadaniPageLookup {
    private static let juzStartPages: [UInt16] = [
        1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
        201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
        402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
    ]

    private static let hizbStartPages: [UInt16] = [
        1, 11, 22, 32, 42, 51, 62, 72, 82, 92,
        102, 112, 121, 132, 142, 151, 162, 173, 182, 192,
        201, 212, 222, 231, 242, 252, 262, 272, 282, 292,
        302, 312, 322, 332, 342, 352, 362, 371, 382, 392,
        402, 413, 422, 431, 442, 451, 462, 472, 482, 491,
        502, 513, 522, 531, 542, 553, 562, 572, 582, 591,
    ]

    static func juzForPage(_ pageNumber: UInt16) -> UInt8 {
        let clamped = min(max(1, pageNumber), 604)
        var juz: UInt8 = 1
        for (idx, start) in juzStartPages.enumerated() {
            if clamped >= start { juz = UInt8(idx + 1) } else { break }
        }
        return juz
    }

    static func hizbForPage(_ pageNumber: UInt16) -> UInt8 {
        let clamped = min(max(1, pageNumber), 604)
        var hizb: UInt8 = 1
        for (idx, start) in hizbStartPages.enumerated() {
            if clamped >= start { hizb = UInt8(idx + 1) } else { break }
        }
        return hizb
    }
}
