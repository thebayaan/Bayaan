import BayaanCoreModels
import SwiftUI

extension FullPlayerView {
    var activeMushafScript: MushafScript {
        mushafScript ?? cachedMushafScript
    }

    var activeTranslationIdsForDisplay: [String] {
        let nonEmpty = cachedActiveTranslationIds.filter { !$0.isEmpty }
        return nonEmpty.isEmpty ? [BayaanTranslationDefaults.editionId] : nonEmpty
    }

    @MainActor
    func refreshCachedMushafScript() {
        let settings = try? engine.getAppSettings()
        cachedMushafScript = mushafScript ?? Self.readerScript(settings)
        if let settings {
            let ids = settings.activeTranslationIds.filter { !$0.isEmpty }
            cachedActiveTranslationIds = ids.isEmpty ? [BayaanTranslationDefaults.editionId] : ids
            cachedTajweedEnabled = settings.tajweedEnabled
        }
        FullPlayerSessionCache.storeSettings(
            script: cachedMushafScript,
            translationIds: cachedActiveTranslationIds,
            tajweedEnabled: cachedTajweedEnabled,
            for: engine
        )
    }

    /// A new install reads the Madani 1405 mushaf although the stored default names 1421.
    static func readerScript(_ settings: AppSettingsSnapshotModel?) -> MushafScript {
        guard let settings else { return .madani1405 }
        let isUntouched = settings.updatedAtMs == 0 && settings.mushafScript == .madani1421
        return isUntouched ? .madani1405 : settings.mushafScript
    }

    @MainActor
    func refreshPersistedDisplayOptions() {
        let loaded = Self.loadPersistedDisplayOptions(from: engine)
        FullPlayerSessionCache.storeDisplayOptions(loaded, for: engine)
        isHydratingDisplayOptions = true
        defer { isHydratingDisplayOptions = false }
        if showTranslation != loaded.showTranslation {
            showTranslation = loaded.showTranslation
        }
        if showWordByWord != loaded.showWordByWord {
            showWordByWord = loaded.showWordByWord
        }
        if abs(arabicFontSize - loaded.arabicFontSize) > 0.05 {
            arabicFontSize = loaded.arabicFontSize
        }
        if translationFontSize != loaded.translationFontSize {
            translationFontSize = loaded.translationFontSize
        }
    }

    @MainActor
    func persistCurrentDisplayOptions() {
        guard !isHydratingDisplayOptions else { return }
        let snapshot = DisplayOptionsSnapshot(
            showTranslation: showTranslation,
            showWordByWord: showWordByWord,
            arabicFontSize: arabicFontSize
        )
        Self.savePersistedDisplayOptions(snapshot, to: engine)
    }

    @MainActor
    func refreshCachedSurahMeta() {
        guard currentTrack?.source != .adhkar, let surahNum = currentTrack?.surah else {
            cachedSurahMeta = nil
            return
        }
        cachedSurahMeta = try? engine.surah(number: surahNum)
    }

    @MainActor
    func refreshCachedResolvedRewayah() {
        cachedResolvedRewayah = player.resolvedRewayah(for: currentTrack)
        catalogueFollowAlong = Self.hasFollowAlongTimings(track: currentTrack, engine: engine)
    }

    /// The catalogue's flag, known before this surah's timings are in and offline (`useFollowAlong.ts`).
    static func hasFollowAlongTimings(track: AudioTrack?, engine: any BayaanEngineProtocol) -> Bool {
        guard let track,
              let reciterId = track.reciterId,
              let rewayatId = track.rewayahId,
              let reciter = try? engine.reciter(id: reciterId)
        else { return false }
        return reciter.rewayat.contains { $0.id == rewayatId && $0.hasTimestamps }
    }

    /// Follow Along is on and the reciter has verse timings, but this surah's verses cannot be followed:
    /// none arrived, or their numbering is unknown (`selectVerseTrackingUnavailable`, `timestampStore.ts`).
    @MainActor
    static func isVerseTrackingUnavailable(player: BayaanAudioPlayer) -> Bool {
        guard player.followAlongEnabled,
              !player.readerOwnsPlayback,
              let track = player.currentTrackSummary,
              let surah = track.surah
        else { return false }
        if let mapping = player.currentSurahMapping, mapping.mode == .disabled {
            return !mapping.needsSetClass && hasFollowAlongTimings(track: track, engine: player.engine)
        }
        // The load for this surah was asked for and has ended with nothing.
        return player.currentSurahTimestamps.isEmpty
            && player.timestampsTask == nil
            && player.lastRequestedTimestampsKey?.surah == surah
            && player.lastRequestedTimestampsKey?.rewayahId == track.rewayahId
            && hasFollowAlongTimings(track: track, engine: player.engine)
    }

    /// Scrolling away stops the following; nothing to stop while Follow Along is off.
    var followAlongScrollAction: (() -> Void)? {
        guard player.followAlongEnabled else { return nil }
        return { followAlongUserScrolled = true }
    }

    var followAlongRecenterAction: (() -> Void)? {
        guard player.followAlongEnabled, followAlongUserScrolled else { return nil }
        return { followAlongUserScrolled = false }
    }

    var isFollowAlongSupported: Bool {
        guard player.currentSurahMapping?.mode != .disabled else { return false }
        return catalogueFollowAlong || player.isFollowAlongAvailable
    }

    func closePlayer() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    var currentTrack: AudioTrack? {
        Self.shownTrack(of: player, uploads: uploadStore)
    }

    /// The loaded track, an own recording with the tags it has now.
    static func shownTrack(of player: BayaanAudioPlayer, uploads: UserCollectionStore?) -> AudioTrack? {
        player.currentTrackSummary.map { uploads?.shownTrack($0) ?? $0 }
    }

    /// False after an own recording got another surah or rewayah: the player still has the verse times of the
    /// one it was queued with, and they say nothing about the text on screen.
    static func verseTimesFit(_ shown: AudioTrack?, player: BayaanAudioPlayer) -> Bool {
        guard let shown, let loaded = player.currentTrackSummary, loaded.id == shown.id else { return true }
        guard loaded.surah == shown.surah else { return false }
        return loaded.rewayahId == shown.rewayahId
            || player.resolvedRewayah(for: loaded).rewayah == player.resolvedRewayah(for: shown).rewayah
    }

    var verseTimesFit: Bool { Self.verseTimesFit(currentTrack, player: player) }

    var currentSurahMeta: SurahMeta? {
        guard currentTrack?.source != .adhkar, let surahNum = currentTrack?.surah else {
            return nil
        }
        return cachedSurahMeta?.id == surahNum ? cachedSurahMeta : nil
    }

    var isUntaggedUpload: Bool {
        guard let track = currentTrack else { return false }
        return track.localPath != nil
            && track.surah == nil
            && track.id.hasPrefix("upload-")
            && track.source != .adhkar
    }

    var isAdhkarOrNonSurahTrack: Bool {
        guard let track = currentTrack else { return false }
        return track.source == .adhkar || (track.surah == nil && !isUntaggedUpload)
    }

    var supportsSurahControls: Bool { Self.supportsSurahControls(currentTrack) }

    static func supportsSurahControls(_ track: AudioTrack?) -> Bool {
        guard let track else { return false }
        return track.source != .adhkar && track.surah != nil
    }

    /// `nil` when there is no page to open: an upload can carry a custom reciter's id.
    var openableReciterId: String? { openableReciterId(of: currentTrack) }

    func openableReciterId(of track: AudioTrack?) -> String? {
        guard Self.supportsSurahControls(track),
              let reciterId = track?.reciterId,
              (try? engine.reciter(id: reciterId)) != nil
        else { return nil }
        return reciterId
    }

    var resolvedTrackRewayah: ResolvedTrackRewayahModel {
        cachedResolvedRewayah ?? ResolvedTrackRewayahModel(
            rewayah: .hafs,
            canonicalSlug: "hafs",
            shortLabel: "Hafs",
            isFallback: false
        )
    }

    var activeVerseKeySet: Set<String> {
        guard verseTimesFit else { return [] }
        if let mapped = player.currentMappedAyah, !mapped.hafsKeys.isEmpty {
            return Set(mapped.hafsKeys)
        }
        if let key = player.activeVerseKey {
            return [key.keyString]
        }
        return []
    }

    var activeUnitKeySet: Set<String> {
        verseTimesFit ? Set(player.currentMappedAyah?.unitKeys ?? []) : []
    }

    public static func formatDuration(ms: UInt64) -> String {
        ListeningFormatting.formatDuration(ms: ms, language: .en)
    }
}
