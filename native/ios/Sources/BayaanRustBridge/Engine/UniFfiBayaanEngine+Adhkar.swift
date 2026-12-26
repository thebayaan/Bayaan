import BayaanCoreModels
import BayaanFFI
import Foundation

extension UniFfiBayaanEngine {
    public func adhkarCategories() -> [BayaanCoreModels.AdhkarCategory] {
        guard let supers = try? engine.listAdhkarSuperCategories() else {
            return []
        }
        return supers.map { sc in
            BayaanCoreModels.AdhkarCategory(
                id: sc.id,
                title: sc.title,
                subtitle: sc.arabicTitle,
                dhikrCount: sc.itemCount
            )
        }
    }

    public func dhikrItems(categoryId: String) -> [BayaanCoreModels.DhikrItem] {
        guard let resolved = try? engine.getAdhkarForSuperCategory(superId: categoryId) else {
            return []
        }
        return resolved.categoryGroups.flatMap(\.adhkar).map { item in
            BayaanCoreModels.DhikrItem(
                id: item.id,
                categoryId: item.categoryId,
                categoryName: item.categoryName,
                arabic: item.arabic,
                translation: item.translation,
                transliteration: item.transliteration,
                instruction: item.reference,
                repeatCount: item.repeatCount,
                audioUrl: item.audioUrl,
                audioFile: item.audioFile
            )
        }
    }

    public func incrementAdhkarProgress(
        dhikrKey: String,
        time: BayaanCoreModels.LocalTimeContext,
        targetCount: UInt32,
        wrapAtTarget: Bool
    ) throws -> BayaanCoreModels.AdhkarDailyEntryModel {
        try mapError {
            try engine.incrementAdhkarProgress(
                dhikrKey: dhikrKey,
                time: time.toFfi(),
                targetCount: targetCount,
                wrapAtTarget: wrapAtTarget
            ).toCoreModel()
        }
    }

    public func getAdhkarDailySummary(time: BayaanCoreModels.LocalTimeContext) throws -> BayaanCoreModels.AdhkarDailySummaryModel {
        try mapError {
            try engine.getAdhkarDailySummary(time: time.toFfi()).toCoreModel()
        }
    }

    @discardableResult
    public func resetAllAdhkarForDate(_ dateYmd: String) throws -> UInt32 {
        try mapError {
            try engine.resetAllAdhkarForDate(dateYmd: dateYmd)
        }
    }

    public func getAdhkarTimeWindow(time: BayaanCoreModels.LocalTimeContext) throws -> BayaanCoreModels.AdhkarTimeWindowKind {
        try mapError {
            try engine.getAdhkarTimeWindow(time: time.toFfi()).toCoreModel()
        }
    }

    public func getSituationalAdhkarSuperCategory(time: BayaanCoreModels.LocalTimeContext) throws -> String? {
        try mapError {
            try engine.getSituationalAdhkarSuperCategory(time: time.toFfi())
        }
    }

    public func resolveAdhkarAudio(superId: String?, dhikrId: String) throws -> BayaanCoreModels.AdhkarAudioRefModel? {
        try mapError {
            try engine.resolveAdhkarAudio(superId: superId, dhikrId: dhikrId)?.toCoreModel()
        }
    }

    @discardableResult
    public func toggleFavoriteDhikr(dhikrId: String, nowMs: Int64) throws -> Bool {
        try mapError {
            try engine.toggleFavoriteDhikr(dhikrId: dhikrId, nowMs: nowMs)
        }
    }

    public func listFavoriteAdhkarIds() throws -> [String] {
        try mapError {
            try engine.listFavoriteAdhkar().map(\.dhikrId)
        }
    }

    public func loadAdhkarJson(_ json: String) throws -> UInt32 {
        try mapError { try engine.loadAdhkarJson(json: json) }
    }

    public func listAdhkarSuperCategories() throws -> [BayaanFFI.FfiAdhkarSuperCategory] {
        try mapError { try engine.listAdhkarSuperCategories() }
    }

    public func getAdhkarForSuperCategory(superId: String) throws -> BayaanFFI.FfiSuperCategoryAdhkar {
        try mapError { try engine.getAdhkarForSuperCategory(superId: superId) }
    }

    public func searchAdhkar(query: String) throws -> BayaanFFI.FfiAdhkarSearchResults {
        try mapError { try engine.searchAdhkar(query: query) }
    }

    public func incrementTasbih(
        dhikrId: String,
        superCategoryId: String?,
        dateYmd: String,
        nowMs: Int64
    ) throws -> BayaanFFI.FfiTasbihProgress {
        try mapError {
            try engine.incrementTasbih(
                dhikrId: dhikrId,
                superCategoryId: superCategoryId,
                dateYmd: dateYmd,
                nowMs: nowMs
            )
        }
    }

    public func getTasbihStats(todayYmd: String) throws -> BayaanFFI.FfiTasbihStats {
        try mapError { try engine.getTasbihStats(todayYmd: todayYmd) }
    }
}
