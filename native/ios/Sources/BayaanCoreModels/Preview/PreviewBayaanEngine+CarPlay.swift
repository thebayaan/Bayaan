import Foundation

#if DEBUG
extension PreviewBayaanEngine {
    public func carBuildSnapshot(time: LocalTimeContext) throws -> CarSnapshotModel {
        CarSnapshotModel(
            generatedAtMs: time.nowUnixMs,
            localYmd: time.localYmd,
            tabs: [.home, .library, .reciters, .surahs],
            searchTabEnabled: true,
            surahOfTheDay: 1,
            situationalSurah: nil,
            adhkarTimeWindow: .morning,
            situationalAdhkarSuperId: "morning-adhkar",
            recents: [],
            favoriteReciters: [],
            favoriteSurahs: [],
            userPlaylists: [],
            systemPlaylists: [],
            featuredReciters: [],
            surahsCount: 114,
            surahArtworkBase: "https://cdn.thebayaan.com/assets/car/surah/",
            topReciterId: nil,
            homeSections: [],
            libraryItems: [],
            lists: [],
            reciters: [],
            totalRecitersBeforeCap: 0,
            surahs: [],
            juzGroups: [],
            juz30Groups: [],
            downloadedKeys: [],
            searchRecents: [],
            voiceSearch: nil,
            snapshotJson: "{}"
        )
    }

    public func carVoiceSearch(
        query _: String?,
        artistHint _: String?,
        wantsPlaylist _: Bool,
        shuffle _: Bool,
        maxResults _: UInt32,
        time _: LocalTimeContext
    ) throws -> [CarVoiceMatchModel] { [] }

    public func carResolveTabBar(siriEnabled: Bool, maxTabCount: UInt32) -> CarPlayTabBarPlanModel {
        CarPlayTabBarPlanModel(
            titledTabs: Array([.home, .library, .reciters, .surahs].prefix(Int(maxTabCount))),
            detachedSearchTabEnabled: siriEnabled && maxTabCount > 0
        )
    }

    public func carNextPlaybackRate(_ current: Double) -> Double {
        current < 1.0 ? 1.0 : (current < 1.25 ? 1.25 : (current < 1.5 ? 1.5 : 0.75))
    }

    public func carBuildSurahArtworkUrl(baseOverride: String?, surahId: UInt16) -> String? {
        carBuildSurahArtworkUrlForStyle(baseOverride: baseOverride, surahId: surahId, isLight: false)
    }

    public func carBuildSurahArtworkUrlForStyle(
        baseOverride: String?,
        surahId: UInt16,
        isLight: Bool
    ) -> String? {
        guard (1 ... 114).contains(surahId) else { return nil }
        let base = baseOverride ?? "https://cdn.thebayaan.com/assets/car/surah/"
        return "\(base)\(surahId)\(isLight ? "-light" : "").png"
    }

    public func carDownloadKey(reciterId: String, rewayatId: String, surahId: UInt16) -> String {
        "\(reciterId):\(rewayatId):\(surahId)"
    }

    public func carValidateSnapshotCoverage(time _: LocalTimeContext) throws -> CarCoverageReportModel {
        CarCoverageReportModel(
            rootTabs: [.home, .library, .reciters, .surahs],
            recitersCount: 0,
            surahsCount: 114,
            juzSpanComplete: true,
            juz30Count: 30,
            searchRecentsCount: 0,
            surahArtworkBase: "https://cdn.thebayaan.com/assets/car/surah/",
            voiceAliasesPresent: true,
            errors: [],
            isValid: true
        )
    }
}
#endif
