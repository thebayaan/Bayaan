import BayaanCoreModels

/// One place of Recent reads (`RecentRead`, `store/mushafSettingsStore.ts`). Rust keeps the list and saves
/// it as the RN app saves it (`listRecentReads` and the calls beside it).
public typealias MushafRecentRead = RecentReadModel

extension RecentReadModel {
    /// The RN app names the time `timestamp`.
    public init(surahId: UInt16?, page: UInt16, timestamp: Int64) {
        self.init(surahId: surahId, page: page, timestampMs: timestamp)
    }
}
