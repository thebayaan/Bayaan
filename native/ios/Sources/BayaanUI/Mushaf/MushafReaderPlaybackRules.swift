import BayaanCoreModels
import Foundation

/// Decisions of the reader's audio: which recording plays, at what speed, and why a start failed.
enum MushafReaderPlaybackRules {
    /// One row of the reader's reciter list.
    struct ReciterRow {
        /// The reciter's id, or the recording's id when the reciter is listed more than once.
        let id: String
        let reciter: CatalogReciter
        let stream: CatalogRewayatStream
    }

    /// Every recording with verse timings has its own row (`rewayatWithSource`).
    static func timedRows(_ catalog: [CatalogReciter]) -> [ReciterRow] {
        catalog.flatMap { reciter in
            let timed = reciter.rewayat.filter(\.hasTimestamps)
            return timed.map { stream in
                ReciterRow(id: timed.count > 1 ? stream.id : reciter.id, reciter: reciter, stream: stream)
            }
        }
    }

    /// The recording of `reciter` the reader plays. The one chosen in the reader plays as it is; otherwise
    /// one with verse timings, the app's default recording first.
    static func stream(
        of reciter: CatalogReciter,
        chosen: String?,
        defaultId: String?,
        surah: UInt16?
    ) -> CatalogRewayatStream? {
        if let exact = reciter.rewayat.first(where: { $0.id == chosen }) { return exact }
        func covers(_ stream: CatalogRewayatStream) -> Bool {
            guard let surah else { return true }
            return stream.surahList.contains(surah) || stream.surahTotal >= 114 || stream.surahList.isEmpty
        }
        let timed = reciter.rewayat.filter { $0.hasTimestamps && covers($0) }
        if let match = timed.first(where: { $0.id == defaultId }) ?? timed.first { return match }
        if let match = reciter.rewayat.first(where: \.hasTimestamps) { return match }
        let audible = reciter.rewayat.filter(covers)
        return audible.first(where: { $0.id == defaultId }) ?? audible.first ?? reciter.rewayat.first
    }

    static func clampedRate(_ rate: Float) -> Float {
        BayaanPlaybackConstants.clampedRate(rate)
    }

    /// The reader's saved speed, else the one the RN app kept (`mushaf-player-store`), else 1.
    static func savedRate(preference: String?, migratedStore: String?) -> Float {
        if let rate = preference.flatMap({ Float($0) }) { return clampedRate(rate) }
        guard let rate = upgradedState(migratedStore)?["rate"] as? NSNumber else { return 1.0 }
        return clampedRate(rate.floatValue)
    }

    /// The recording the RN reader was set to (`rewayatId` in `mushaf-player-store`).
    static func upgradedRewayatId(_ migratedStore: String?) -> String? {
        guard let id = upgradedState(migratedStore)?["rewayatId"] as? String, !id.isEmpty else { return nil }
        return id
    }

    /// Whether a reciter was ever chosen for the reader (`rewayatId` in `mushafPlayerStore.ts`), here or in
    /// the RN app. Without one, playing an ayah asks for the reciter first.
    /// - Parameter read: the stored preference of a key.
    static func hasChosenReciter(read: (String) -> String?) -> Bool {
        let chosen = read(MushafReaderStore.reciterPrefKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !chosen.isEmpty || upgradedRewayatId(read(SavedRepeatCounts.upgradedStoreKey)) != nil
    }

    static func hasChosenReciter(in engine: any BayaanEngineProtocol) -> Bool {
        hasChosenReciter { (try? engine.getPreference(key: $0)) ?? nil }
    }

    private static func upgradedState(_ migratedStore: String?) -> [String: Any]? {
        guard let data = migratedStore?.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }
        return (root["state"] as? [String: Any]) ?? root
    }

    /// Why a reader start ended without playing (`timingsErrorFor` in `mushafPlayerStore.ts`).
    static func startError(
        reported: String?,
        timingsOnDevice: Bool,
        reciterHasTimings: Bool
    ) -> MushafPlaybackErrorCode? {
        // The player's own code, when it sends one.
        if let code = reported.flatMap({ MushafPlaybackErrorCode(rawValue: $0) }) { return code }
        guard timingsOnDevice else { return reciterHasTimings ? .timestampsLoadFailed : .timestampsUnavailable }
        // With the timings there, only a refusal the player worded is left.
        return MushafPlaybackErrorCode.allCases.first { $0.message == reported }
    }
}
