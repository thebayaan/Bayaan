import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanCoreModels.LocalTimeContext {
    func toFfi() -> BayaanFFI.FfiLocalTimeContext {
        BayaanFFI.FfiLocalTimeContext(
            nowUnixMs: nowUnixMs,
            localYmd: localYmd,
            localHour: localHour,
            localWeekday: localWeekday,
            tzOffsetMinutes: tzOffsetMinutes
        )
    }
}

extension BayaanFFI.AdhkarTimeWindow {
    func toCoreModel() -> BayaanCoreModels.AdhkarTimeWindowKind {
        switch self {
        case .morning: return .morning
        case .evening: return .evening
        }
    }
}

extension BayaanFFI.AdhkarDailyEntry {
    func toCoreModel() -> BayaanCoreModels.AdhkarDailyEntryModel {
        BayaanCoreModels.AdhkarDailyEntryModel(
            dhikrKey: dhikrKey,
            dateYmd: dateYmd,
            count: count,
            targetCount: targetCount,
            completed: completed,
            updatedAtMs: updatedAtMs
        )
    }
}

extension BayaanFFI.AdhkarDailySummary {
    func toCoreModel() -> BayaanCoreModels.AdhkarDailySummaryModel {
        BayaanCoreModels.AdhkarDailySummaryModel(
            dateYmd: dateYmd,
            todayTotalTaps: todayTotalTaps,
            todayCompletedItems: todayCompletedItems,
            currentStreakDays: currentStreakDays,
            longestStreakDays: longestStreakDays,
            lifetimeTotalTaps: lifetimeTotalTaps,
            activeDaysCount: activeDaysCount,
            entries: entries.map { $0.toCoreModel() }
        )
    }
}

extension BayaanCoreModels.SuperCategorySectionModel {
    func toFfi() -> BayaanFFI.FfiSuperCategorySection {
        self == .main ? .main : .other
    }
}

extension BayaanFFI.FfiSuperCategorySection {
    func toCoreModel() -> BayaanCoreModels.SuperCategorySectionModel {
        self == .main ? .main : .other
    }
}

extension BayaanFFI.FfiAdhkarSuperCategory {
    func toCoreModel() -> BayaanCoreModels.AdhkarSuperCategoryModel {
        BayaanCoreModels.AdhkarSuperCategoryModel(
            id: id,
            title: title,
            arabicTitle: arabicTitle,
            color: color,
            heightMultiplier: heightMultiplier,
            column: column.toCoreModel(),
            sortOrder: sortOrder,
            section: section.toCoreModel(),
            categoryIds: categoryIds,
            dhikrIds: dhikrIds,
            audioOverrides: audioOverrides,
            itemCount: itemCount
        )
    }
}

extension BayaanCoreModels.AdhkarTimeWindowKind {
    func toFfi() -> BayaanFFI.AdhkarTimeWindow {
        self == .morning ? .morning : .evening
    }
}

extension BayaanFFI.FfiAdhkarIllustrationSet {
    func toCoreModel() -> BayaanCoreModels.AdhkarIllustrationSetModel {
        BayaanCoreModels.AdhkarIllustrationSetModel(
            superCategoryId: superCategoryId,
            darkKey: darkKey,
            lightKey: lightKey,
            darkAssetPath: darkAssetPath,
            lightAssetPath: lightAssetPath
        )
    }
}

extension BayaanFFI.FfiAdhkarPeriodSpec {
    func toCoreModel() -> BayaanCoreModels.AdhkarPeriodSpecModel {
        BayaanCoreModels.AdhkarPeriodSpecModel(
            period: period.toCoreModel(),
            superCategoryId: superCategoryId,
            title: title,
            arabicTitle: arabicTitle,
            featuredDhikrIds: featuredDhikrIds
        )
    }
}

extension BayaanCoreModels.AdhkarTextRangeModel {
    func toFfi() -> BayaanFFI.FfiAdhkarTextRange {
        BayaanFFI.FfiAdhkarTextRange(start: start, end: end)
    }
}

extension BayaanFFI.FfiAdhkarArabicSegment {
    func toCoreModel() -> BayaanCoreModels.AdhkarArabicSegmentModel {
        let mappedKind: BayaanCoreModels.AdhkarSegmentKindModel
        switch kind {
        case .dhikr: mappedKind = .dhikr
        case .narration: mappedKind = .narration
        case .addition: mappedKind = .addition
        }
        return BayaanCoreModels.AdhkarArabicSegmentModel(
            kind: mappedKind,
            text: text,
            quranIndex: quranIndex
        )
    }
}

extension BayaanFFI.FfiAdhkarQuranPassages {
    func toCoreModel() -> BayaanCoreModels.AdhkarQuranPassagesModel {
        BayaanCoreModels.AdhkarQuranPassagesModel(
            dhikrId: dhikrId,
            ranges: ranges.map { BayaanCoreModels.AdhkarTextRangeModel(start: $0.start, end: $0.end) },
            spans: spans.map {
                BayaanCoreModels.AdhkarQuranSpanModel(
                    surah: $0.surah,
                    ayahFrom: $0.ayahFrom,
                    ayahTo: $0.ayahTo,
                    wordFrom: $0.wordFrom,
                    wordTo: $0.wordTo
                )
            }
        )
    }
}

extension BayaanFFI.FfiDhikrEntry {
    func toCoreModel() -> BayaanCoreModels.DhikrItem {
        BayaanCoreModels.DhikrItem(
            id: id,
            categoryId: categoryId,
            categoryName: categoryName,
            arabic: arabic,
            translation: translation,
            transliteration: transliteration,
            instruction: reference,
            repeatCount: repeatCount,
            audioUrl: audioUrl,
            audioFile: audioFile
        )
    }
}

extension BayaanFFI.FfiAdhkarCategoryGroup {
    func toCoreModel() -> BayaanCoreModels.AdhkarCategoryGroupModel {
        BayaanCoreModels.AdhkarCategoryGroupModel(
            categoryId: categoryId,
            categoryTitle: categoryTitle,
            shortTitle: shortTitle,
            adhkar: adhkar.map { $0.toCoreModel() }
        )
    }
}

extension BayaanFFI.FfiSuperCategoryAdhkar {
    func toCoreModel() -> BayaanCoreModels.SuperCategoryAdhkarModel {
        BayaanCoreModels.SuperCategoryAdhkarModel(
            superCategory: superCategory.toCoreModel(),
            categoryGroups: categoryGroups.map { $0.toCoreModel() },
            totalItems: totalItems,
            skipSubcategoryScreen: skipSubcategoryScreen
        )
    }
}

extension BayaanCoreModels.AdhkarQuranSpanModel {
    func toFfi() -> BayaanFFI.FfiAdhkarQuranSpan {
        BayaanFFI.FfiAdhkarQuranSpan(
            surah: surah,
            ayahFrom: ayahFrom,
            ayahTo: ayahTo,
            wordFrom: wordFrom,
            wordTo: wordTo
        )
    }
}

extension BayaanFFI.FfiResolvedAdhkarQuranPassages {
    func toCoreModel() -> BayaanCoreModels.ResolvedAdhkarQuranPassagesModel {
        BayaanCoreModels.ResolvedAdhkarQuranPassagesModel(
            dhikrId: dhikrId,
            ranges: ranges.map { BayaanCoreModels.AdhkarTextRangeModel(start: $0.start, end: $0.end) },
            spans: spans.map {
                BayaanCoreModels.AdhkarQuranSpanModel(
                    surah: $0.surah,
                    ayahFrom: $0.ayahFrom,
                    ayahTo: $0.ayahTo,
                    wordFrom: $0.wordFrom,
                    wordTo: $0.wordTo
                )
            },
            resolvedTexts: resolvedTexts
        )
    }
}

extension BayaanFFI.FfiAdhkarTranslationSegment {
    func toCoreModel() -> BayaanCoreModels.AdhkarTranslationSegmentModel {
        let mappedKind: BayaanCoreModels.AdhkarTranslationSegmentKindModel
        switch kind {
        case .dhikr: mappedKind = .dhikr
        case .narration: mappedKind = .narration
        case .reference: mappedKind = .reference
        }
        return BayaanCoreModels.AdhkarTranslationSegmentModel(kind: mappedKind, text: text)
    }
}
