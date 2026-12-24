import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func adhkarCategories() -> [AdhkarCategory] { categories }

    public func dhikrItems(categoryId: String) -> [DhikrItem] { adhkarByCategory[categoryId] ?? [] }

    public func incrementAdhkarProgress(
        dhikrKey: String,
        time: LocalTimeContext,
        targetCount: UInt32,
        wrapAtTarget: Bool
    ) throws -> AdhkarDailyEntryModel {
        lock.withLock {
            let key = "\(time.localYmd):\(dhikrKey)"
            let prev = adhkarEntries[key]?.count ?? 0
            let next = (wrapAtTarget && targetCount > 0 && prev >= targetCount) ? 1 : prev + 1
            let entry = AdhkarDailyEntryModel(
                dhikrKey: dhikrKey,
                dateYmd: time.localYmd,
                count: next,
                targetCount: targetCount,
                completed: targetCount > 0 && next >= targetCount,
                updatedAtMs: time.nowUnixMs
            )
            adhkarEntries[key] = entry
            return entry
        }
    }

    public func getAdhkarDailySummary(time: LocalTimeContext) throws -> AdhkarDailySummaryModel {
        lock.withLock {
            let entries = adhkarEntries.values.filter { $0.dateYmd == time.localYmd }
            let taps = entries.reduce(UInt32(0)) { $0 + $1.count }
            let completed = UInt32(entries.filter(\.completed).count)
            return AdhkarDailySummaryModel(
                dateYmd: time.localYmd,
                todayTotalTaps: taps,
                todayCompletedItems: completed,
                currentStreakDays: taps > 0 ? 1 : 0,
                longestStreakDays: taps > 0 ? 1 : 0,
                lifetimeTotalTaps: UInt64(taps),
                activeDaysCount: taps > 0 ? 1 : 0,
                entries: Array(entries)
            )
        }
    }

    @discardableResult
    public func resetAllAdhkarForDate(_ dateYmd: String) throws -> UInt32 {
        lock.withLock {
            let matching = adhkarEntries.keys.filter { $0.hasPrefix("\(dateYmd):") }
            for k in matching { adhkarEntries.removeValue(forKey: k) }
            return UInt32(matching.count)
        }
    }

    public func getAdhkarTimeWindow(time: LocalTimeContext) throws -> AdhkarTimeWindowKind {
        (time.localHour >= 4 && time.localHour < 15) ? .morning : .evening
    }

    public func getSituationalAdhkarSuperCategory(time: LocalTimeContext) throws -> String? {
        if time.localHour >= 4 && time.localHour < 11 { return "morning-adhkar" }
        if time.localHour >= 17 && time.localHour < 21 { return "evening-adhkar" }
        if time.localHour >= 21 || time.localHour < 4 { return "before-sleep" }
        return nil
    }

    public func resolveAdhkarAudio(superId: String?, dhikrId: String) throws -> AdhkarAudioRefModel? { nil }

    @discardableResult
    public func toggleFavoriteDhikr(dhikrId: String, nowMs: Int64) throws -> Bool {
        lock.withLock {
            if favoriteAdhkar.contains(dhikrId) {
                favoriteAdhkar.remove(dhikrId)
                return false
            }
            favoriteAdhkar.insert(dhikrId)
            return true
        }
    }

    public func listFavoriteAdhkarIds() throws -> [String] {
        lock.withLock { Array(favoriteAdhkar) }
    }
}
#endif
