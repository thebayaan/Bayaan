import BayaanCoreModels
import CoreText
import SwiftUI

#if os(iOS)
import UIKit
#endif

private struct PlayerStudyServiceKey: EnvironmentKey {
    static let defaultValue: (any MushafStudyDataSource)? = nil
}

private struct PlayerTranslationFontSizeKey: EnvironmentKey {
    static let defaultValue: CGFloat = 18
}

private struct PlayerVerseTrackingUnavailableKey: EnvironmentKey {
    static let defaultValue = false
}

/// Moves and releases the player surface; both take the drag's distance, the end also its velocity in pt/s.
@MainActor
struct PlayerPullDownAction {
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void
}

private struct PlayerPullDownActionKey: EnvironmentKey {
    static let defaultValue: PlayerPullDownAction? = nil
}

extension EnvironmentValues {
    /// Set for the lists of the phone player, nil elsewhere.
    var playerPullDownAction: PlayerPullDownAction? {
        get { self[PlayerPullDownActionKey.self] }
        set { self[PlayerPullDownActionKey.self] = newValue }
    }
}

/// Pulled down from its top, a list closes the player instead of bouncing; any other drag scrolls
/// it (`SurfaceScrollable.tsx`).
struct PlayerPullDownToClose: ViewModifier {
    private enum Phase {
        case undecided, following, rejected
    }

    private let isAtTop: Bool
    private let onScroll: (() -> Void)?

    @Environment(\.playerPullDownAction) private var action
    @State private var phase: Phase = .undecided
    @GestureState private var isDragging = false

    init(isAtTop: Bool, onScroll: (() -> Void)? = nil) {
        self.isAtTop = isAtTop
        self.onScroll = onScroll
    }

    func body(content: Content) -> some View {
        content
            .scrollDisabled(phase == .following)
            .simultaneousGesture(drag, including: action == nil && onScroll == nil ? .subviews : .all)
            .onChange(of: isDragging) { _, dragging in
                // A drag the system cancels never reaches `onEnded`.
                if !dragging { end(translationY: 0, velocityY: 0) }
            }
    }

    /// Global coordinates, because the player moves with the finger. The first movement decides.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($isDragging) { _, state, _ in
                state = true
            }
            .onChanged { value in
                var current = phase
                if current == .undecided {
                    let closes = action != nil && isAtTop && TabletPlayerLayout.isDismissDrag(value.translation)
                    current = closes ? .following : .rejected
                    phase = current
                }
                if current == .following {
                    action?.onChanged(value.translation.height)
                } else {
                    onScroll?()
                }
            }
            .onEnded { value in
                end(translationY: value.translation.height, velocityY: value.velocity.height)
            }
    }

    private func end(translationY: CGFloat, velocityY: CGFloat) {
        let wasFollowing = phase == .following
        phase = .undecided
        if wasFollowing { action?.onEnded(translationY, velocityY) }
    }
}

/// Set by `FullPlayerView` for the `PlayerQuranView` of both the phone and the tablet layout.
private extension EnvironmentValues {
    var playerStudyService: (any MushafStudyDataSource)? {
        get { self[PlayerStudyServiceKey.self] }
        set { self[PlayerStudyServiceKey.self] = newValue }
    }

    var playerTranslationFontSize: CGFloat {
        get { self[PlayerTranslationFontSizeKey.self] }
        set { self[PlayerTranslationFontSizeKey.self] = newValue }
    }

    var playerVerseTrackingUnavailable: Bool {
        get { self[PlayerVerseTrackingUnavailableKey.self] }
        set { self[PlayerVerseTrackingUnavailableKey.self] = newValue }
    }
}

/// Full 1:1 Production Bayaan Audio Player (`PlayerContent/index.tsx` + `TabletPlayerLayout.tsx` +
/// `audio_contract_reference.json:766-855`):
///
/// - **Phone**:
///   - Edge-to-edge follow-along `PlayerQuranView` (or `PlayerUploadPlaceholderView` or inline `PlayerQueueListView`)
///     with word-level & verse-level active sync + word tap/long-press opening Word Study (`initialScreen: .words`,
///     and `wordStudyOnly: true` for unnumbered Fatiha Basmala `1:0` in Medinan/Basran rewayat).
///   - Tapping any verse card background toggles **300ms Immersive Mode** hiding Top Header & Bottom Controls.
///   - Floating `38pt` continuous frosted Top Header (`44pt` close | Surah calligraphy | `44pt` options).
///   - Floating `38pt` continuous frosted Bottom Controls: `TrackInfo` (50pt reciter avatar, title, reciter,
///     tappable rewayah switcher chip, 50pt Love button), forced-LTR Scrubber, forced-LTR 5-button Transport
///     (`-15s | Prev | Play/Pause | Next | +15s`), and exact **7 `ControlButtons`** using native `PlaybackSpeedMenu`
///     & `SleepTimerMenu` (`ListeningMenus.swift`).
/// - **iPad, or a short side of 600pt (`useResponsive.ts` `isTablet`)**:
///   - Adaptive `TabletPlayerLayout` (`< 900pt` stacked + floating `TransportCard`; `>= 900pt` split
///     `NowPlayingColumn` + switchable `Text | Queue | Reciters` panes with single-tree preservation).
/// - **Notices & Toasts**:
///   - Mounted `PlayerNoticesOverlayHost` rendering `PlaybackFailureNotice` (with Retry CTA), rewayah fallback,
///     playing-rewayah switch toasts, and untracked-surah notices.
@MainActor
private enum FullPlayerSessionCache {
    struct Entry {
        var displayOptions: FullPlayerView.DisplayOptionsSnapshot?
        var mushafScript: MushafScript?
        var activeTranslationIds: [String]?
        var tajweedEnabled: Bool?
    }

    private static var entries: [ObjectIdentifier: Entry] = [:]

    private static func key(for engine: any BayaanEngineProtocol) -> ObjectIdentifier {
        ObjectIdentifier(engine as AnyObject)
    }

    static func entry(for engine: any BayaanEngineProtocol) -> Entry? {
        entries[key(for: engine)]
    }

    static func storeDisplayOptions(_ options: FullPlayerView.DisplayOptionsSnapshot, for engine: any BayaanEngineProtocol) {
        let k = key(for: engine)
        var e = entries[k] ?? Entry()
        e.displayOptions = options
        entries[k] = e
    }

    static func storeSettings(
        script: MushafScript,
        translationIds: [String],
        tajweedEnabled: Bool,
        for engine: any BayaanEngineProtocol
    ) {
        let k = key(for: engine)
        var e = entries[k] ?? Entry()
        e.mushafScript = script
        e.activeTranslationIds = translationIds
        e.tajweedEnabled = tajweedEnabled
        entries[k] = e
    }
}

@MainActor
private final class PlayerQuranContentCache {
    static let shared = PlayerQuranContentCache()

    private struct WbwKey: Hashable {
        let engineId: ObjectIdentifier
        let surah: UInt16
        let ayah: UInt16
        let language: LanguageCode
    }

    private var wbwByKey: [WbwKey: [WbwWord]] = [:]

    func wbwForVerse(
        engine: any BayaanEngineProtocol,
        verseKey: VerseKey,
        language: LanguageCode
    ) -> [WbwWord] {
        let key = WbwKey(
            engineId: ObjectIdentifier(engine as AnyObject),
            surah: verseKey.surah,
            ayah: verseKey.ayah,
            language: language
        )
        if let cached = wbwByKey[key] {
            return cached
        }
        let fetched = engine.wbwForVerse(verseKey: verseKey, language: language)
        if wbwByKey.count >= 500 {
            wbwByKey.removeAll(keepingCapacity: true)
        }
        wbwByKey[key] = fetched
        return fetched
    }
}

public struct FullPlayerView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.bayaanPlayerIsParked) private var isParked

    public struct DisplayOptionsSnapshot: Equatable, Sendable {
        /// The Arabic size at `arabicFontScale == 1`.
        static let baseArabicFontSize: CGFloat = 26
        /// The mushaf verse list's scale range, 0.75...1.8.
        static let arabicFontSizeRange: ClosedRange<CGFloat> = 19.5...46.8

        public var showTranslation: Bool
        public var showWordByWord: Bool
        public var arabicFontSize: CGFloat
        public var translationFontSize: CGFloat

        public init(
            showTranslation: Bool = true,
            showWordByWord: Bool = false,
            arabicFontSize: CGFloat = 26,
            translationFontSize: CGFloat = 18
        ) {
            self.showTranslation = showTranslation
            self.showWordByWord = showWordByWord
            let range = Self.arabicFontSizeRange
            self.arabicFontSize = min(range.upperBound, max(range.lowerBound, arabicFontSize))
            self.translationFontSize = translationFontSize
        }
    }

    /// The player follows the mushaf's reading settings (`PlayerContent/index.tsx:86`).
    @MainActor
    public static func loadPersistedDisplayOptions(from engine: any BayaanEngineProtocol) -> DisplayOptionsSnapshot {
        let language = engine.currentLanguage()
        let aids = (try? engine.getReadingAidsForLanguage(language))
            ?? engine.defaultReadingAidsForLanguage(language)
        guard let settings = try? engine.getAppSettings() else {
            return DisplayOptionsSnapshot(showTranslation: aids.showTranslation)
        }
        let arabicSize = DisplayOptionsSnapshot.baseArabicFontSize * CGFloat(settings.arabicFontScale)
        let savedLevel = (try? engine.getPreference(key: MushafReaderStore.translationFontSizePrefKey))
            .flatMap { Int($0) }
        let level = savedLevel
            ?? MushafReaderStore.displayLevel(forTranslationFontScale: settings.translationFontScale)
        return DisplayOptionsSnapshot(
            showTranslation: aids.showTranslation,
            showWordByWord: settings.showWbw,
            // The scale is stored as a Float: round so that 32 pt reads back as 32.
            arabicFontSize: (arabicSize * 10).rounded() / 10,
            translationFontSize: MushafReaderStore.actualFontSize(forDisplayLevel: level)
        )
    }

    @MainActor
    public static func savePersistedDisplayOptions(
        _ options: DisplayOptionsSnapshot,
        to engine: any BayaanEngineProtocol
    ) {
        let saved = loadPersistedDisplayOptions(from: engine)
        if options.showTranslation != saved.showTranslation {
            _ = try? engine.updateReadingAidsForLanguage(
                engine.currentLanguage(),
                patch: ReadingAidsPatchModel(showTranslation: options.showTranslation)
            )
        }
        if options.showWordByWord != saved.showWordByWord {
            _ = try? engine.updateAppSettings(AppSettingsPatchModel(showWbw: options.showWordByWord))
        }
        if abs(options.arabicFontSize - saved.arabicFontSize) > 0.05 {
            let scale = Float(options.arabicFontSize / DisplayOptionsSnapshot.baseArabicFontSize)
            _ = try? engine.updateAppSettings(AppSettingsPatchModel(arabicFontScale: scale))
        }
        var current = options
        current.translationFontSize = saved.translationFontSize
        FullPlayerSessionCache.storeDisplayOptions(current, for: engine)
    }

    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let mushafScript: MushafScript?
    public let studyService: (any MushafStudyDataSource)?
    /// Counts the presses of the Follow Along key command; each runs the button's action.
    public let followAlongKeyPresses: Int
    /// Repeat on a verse, as RN does it: the host opens the Mushaf at the verse with the playback
    /// options. `unitKey` names the verse of a non-Hafs rewayah. Without it the player shows its own.
    private let onOpenMushafPlayerOptions: ((_ start: VerseKey, _ end: VerseKey, _ unitKey: String?) -> Void)?
    public let onJumpToVerse: (VerseKey) -> Void
    public let onOpenMushafLayout: (() -> Void)?
    public let onGoToReciter: ((String) -> Void)?
    public let onDownloadTrack: ((AudioTrack) -> Void)?
    public let onAddToCollection: ((AudioTrack) -> Void)?
    public let onEditUploadTrack: ((AudioTrack) -> Void)?
    public let onDismiss: (() -> Void)?
    public let safeAreaTopInset: CGFloat?
    public let onInteractiveDragChanged: ((CGFloat) -> Void)?
    public let onInteractiveDragEnded: ((CGFloat, CGFloat) -> Void)?

    @State private var isImmersive: Bool = false
    @State private var showQueueInline: Bool = false
    @State private var showTranslation: Bool
    @State private var showWordByWord: Bool
    @State private var arabicFontSize: CGFloat
    @State private var translationFontSize: CGFloat
    @State private var isHydratingDisplayOptions: Bool = false
    @State private var followAlongUserScrolled: Bool = false
    @State private var didLongPressRepeat = false
    @State private var catalogueFollowAlong = false

    @State private var activeSheet: ActivePlayerSheet?
    /// The verses the repeat options open on; nil starts at the verse being recited.
    @State private var repeatStudioVerses: (start: VerseKey, end: VerseKey)?
    @State private var selectedVerseStudyPayload: VerseSelectionPayload?
    @State private var shareActivityURL: URL?
    @State private var cachedMushafScript: MushafScript
    @State private var cachedActiveTranslationIds: [String]
    @State private var cachedTajweedEnabled: Bool
    @State private var cachedSurahMeta: SurahMeta?
    @State private var cachedResolvedRewayah: ResolvedTrackRewayahModel?

    public enum ActivePlayerSheet: String, Identifiable {
        case speed
        case sleepTimer
        case repeatStudio
        case ambient
        case queue
        case options
        case surahInfo
        case reciterSwitcher
        case displayOptions
        case followAlongExplainer

        public var id: String { rawValue }
    }

    public init(
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        mushafScript: MushafScript? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        startWithQueue: Bool = false,
        followAlongKeyPresses: Int = 0,
        onOpenMushafLayout: (() -> Void)? = nil,
        onGoToReciter: ((String) -> Void)? = nil,
        onDownloadTrack: ((AudioTrack) -> Void)? = nil,
        onAddToCollection: ((AudioTrack) -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        safeAreaTopInset: CGFloat? = nil,
        onInteractiveDragChanged: ((CGFloat) -> Void)? = nil,
        onInteractiveDragEnded: ((CGFloat, CGFloat) -> Void)? = nil,
        onEditUploadTrack: ((AudioTrack) -> Void)? = nil,
        onOpenMushafPlayerOptions: ((_ start: VerseKey, _ end: VerseKey, _ unitKey: String?) -> Void)? = nil,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.player = player
        self.engine = engine
        self.mushafScript = mushafScript
        self.studyService = studyService
        self.followAlongKeyPresses = followAlongKeyPresses
        self._showQueueInline = State(initialValue: startWithQueue)
        self.onOpenMushafLayout = onOpenMushafLayout
        self.onGoToReciter = onGoToReciter
        self.onDownloadTrack = onDownloadTrack
        self.onAddToCollection = onAddToCollection
        self.onEditUploadTrack = onEditUploadTrack
        self.onDismiss = onDismiss
        self.safeAreaTopInset = safeAreaTopInset
        self.onInteractiveDragChanged = onInteractiveDragChanged
        self.onInteractiveDragEnded = onInteractiveDragEnded
        self.onOpenMushafPlayerOptions = onOpenMushafPlayerOptions
        self.onJumpToVerse = onJumpToVerse

        let cached = MainActor.assumeIsolated { FullPlayerSessionCache.entry(for: engine) }
        let initialDisplay = cached?.displayOptions
            ?? MainActor.assumeIsolated { Self.loadPersistedDisplayOptions(from: engine) }
        self._showTranslation = State(initialValue: initialDisplay.showTranslation)
        self._showWordByWord = State(initialValue: initialDisplay.showWordByWord)
        self._arabicFontSize = State(initialValue: initialDisplay.arabicFontSize)
        self._translationFontSize = State(initialValue: initialDisplay.translationFontSize)

        let initialScript = mushafScript ?? cached?.mushafScript ?? .madani1405
        let initialTranslations = cached?.activeTranslationIds ?? ["saheeh"]
        self._cachedMushafScript = State(initialValue: initialScript)
        self._cachedActiveTranslationIds = State(initialValue: initialTranslations.isEmpty ? ["saheeh"] : initialTranslations)
        self._cachedTajweedEnabled = State(initialValue: cached?.tajweedEnabled ?? false)
        self._cachedSurahMeta = State(initialValue: nil)
        self._cachedResolvedRewayah = State(initialValue: nil)
    }

    private var activeMushafScript: MushafScript {
        mushafScript ?? cachedMushafScript
    }

    private var activeTranslationIdsForDisplay: [String] {
        let nonEmpty = cachedActiveTranslationIds.filter { !$0.isEmpty }
        return nonEmpty.isEmpty ? ["saheeh"] : nonEmpty
    }

    @MainActor
    private func refreshCachedMushafScript() {
        let settings = try? engine.getAppSettings()
        cachedMushafScript = mushafScript ?? Self.readerScript(settings)
        if let settings {
            let ids = settings.activeTranslationIds.filter { !$0.isEmpty }
            cachedActiveTranslationIds = ids.isEmpty ? ["saheeh"] : ids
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
    private func refreshPersistedDisplayOptions() {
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
    private func persistCurrentDisplayOptions() {
        guard !isHydratingDisplayOptions else { return }
        let snapshot = DisplayOptionsSnapshot(
            showTranslation: showTranslation,
            showWordByWord: showWordByWord,
            arabicFontSize: arabicFontSize
        )
        Self.savePersistedDisplayOptions(snapshot, to: engine)
    }

    @MainActor
    private func refreshCachedSurahMeta() {
        guard currentTrack?.source != .adhkar, let surahNum = currentTrack?.surah else {
            cachedSurahMeta = nil
            return
        }
        cachedSurahMeta = try? engine.surah(number: surahNum)
    }

    @MainActor
    private func refreshCachedResolvedRewayah() {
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

    private var isFollowAlongSupported: Bool {
        guard player.currentSurahMapping?.mode != .disabled else { return false }
        return catalogueFollowAlong || player.isFollowAlongAvailable
    }

    private func closePlayer() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }

    private var currentTrack: AudioTrack? {
        player.currentTrackSummary
    }

    private var currentSurahMeta: SurahMeta? {
        guard currentTrack?.source != .adhkar, let surahNum = currentTrack?.surah else {
            return nil
        }
        return cachedSurahMeta?.id == surahNum ? cachedSurahMeta : nil
    }

    private var isUntaggedUpload: Bool {
        guard let track = currentTrack else { return false }
        return track.localPath != nil
            && track.surah == nil
            && track.id.hasPrefix("upload-")
            && track.source != .adhkar
    }

    private var isAdhkarOrNonSurahTrack: Bool {
        guard let track = currentTrack else { return false }
        return track.source == .adhkar || (track.surah == nil && !isUntaggedUpload)
    }

    private var supportsSurahControls: Bool {
        guard let track = currentTrack else { return false }
        return track.source != .adhkar && track.surah != nil
    }

    /// `nil` when there is no page to open: an upload can carry a custom reciter's id.
    private var openableReciterId: String? {
        guard supportsSurahControls,
              let reciterId = currentTrack?.reciterId,
              (try? engine.reciter(id: reciterId)) != nil
        else { return nil }
        return reciterId
    }

    private var resolvedTrackRewayah: ResolvedTrackRewayahModel {
        cachedResolvedRewayah ?? ResolvedTrackRewayahModel(
            rewayah: .hafs,
            canonicalSlug: "hafs",
            shortLabel: "Hafs",
            isFallback: false
        )
    }

    private var activeVerseKeySet: Set<String> {
        if let mapped = player.currentMappedAyah, !mapped.hafsKeys.isEmpty {
            return Set(mapped.hafsKeys)
        }
        if let key = player.activeVerseKey {
            return [key.keyString]
        }
        return []
    }

    private var activeUnitKeySet: Set<String> {
        Set(player.currentMappedAyah?.unitKeys ?? [])
    }

    private var playerOptionsPayload: PlayerOptionsPayload {
        let track = currentTrack
        let surah = currentSurahMeta
        let isUpload = (track?.localPath != nil && track?.id.hasPrefix("upload-") == true && track?.source != .adhkar)
        let isLoved = track.map { player.isTrackLoved($0.id) } ?? false
        let isDownloaded: Bool = {
            guard let track, !isUpload, track.source != .adhkar else { return false }
            // The queue keeps the path after the download is removed.
            if let local = track.localPath, FileManager.default.fileExists(atPath: local) { return true }
            if let s = track.surah, let rid = track.reciterId, !rid.isEmpty {
                if let executor = player.downloadExecutor,
                   executor.localSurahAudioURLIfDownloaded(reciterId: rid, rewayatId: track.rewayahId, surah: s) != nil {
                    return true
                }
                return BayaanAudioURLResolver.resolveOfflineSurahURL(
                    surah: s,
                    reciterId: rid,
                    rewayatId: track.rewayahId,
                    unkeyedRewayatId: (try? player.engine.reciter(id: rid))?.rewayat.first?.id
                ) != nil
            }
            return false
        }()

        let activeDownloadTask: DownloadStatusModel? = {
            guard let track, !isUpload, track.source != .adhkar,
                  let surahNum = track.surah,
                  let rid = track.reciterId, !rid.isEmpty,
                  let executor = player.downloadExecutor
            else { return nil }
            return executor.tasks.values.first {
                BayaanDownloadExecutor.matchesSurahTask($0, reciterId: rid, rewayatId: track.rewayahId, surah: surahNum)
                    && ($0.state == .downloading || $0.state == .pending || $0.state == .verifying)
            }
        }()

        let addToCollectionHandler: (() -> Void)? = if surah == nil {
            nil
        } else if let cb = onAddToCollection {
            {
                if let track { cb(track) }
            }
        } else if let sheetCoordinator {
            {
                if let track, let surahNum = track.surah {
                    let item = PlaylistTrackItem(
                        surahId: surahNum,
                        surahName: track.title,
                        reciterId: track.reciterId ?? "",
                        reciterName: track.artist,
                        rewayahId: track.rewayahId ?? "",
                        audioUrl: track.url,
                        userRecitationId: isUpload ? track.id.replacingOccurrences(of: "upload-", with: "") : nil
                    )
                    sheetCoordinator.present(.selectPlaylist(track: item), replaceActive: true)
                }
            }
        } else {
            nil
        }

        let goToReciterHandler: (() -> Void)? = if openableReciterId != nil {
            {
                if let rid = track?.reciterId, let onGoToReciter {
                    closePlayer()
                    onGoToReciter(rid)
                } else {
                    presentPlayerSheet(.reciterSwitcher, replaceActive: true)
                }
            }
        } else {
            nil
        }

        let editDetailsHandler: (() -> Void)? = if isUpload, let track {
            {
                dismissActiveSheet()
                if let onEditUploadTrack {
                    onEditUploadTrack(track)
                } else {
                    presentOrganizeSheetForUploadTrack(track)
                }
            }
        } else {
            nil
        }
        let learnAboutSurahHandler: (() -> Void)? = surah != nil ? { transitionSheet(to: .surahInfo) } : nil
        let canDownloadSurah = track != nil
            && track?.source != .adhkar
            && !isUpload
            && track?.surah != nil
            && !(track?.reciterId ?? "").isEmpty
            && (onDownloadTrack != nil || player.downloadExecutor != nil)
        let downloadHandler: (() -> Void)? = !canDownloadSurah ? nil : {
            guard let track else { return }
            if let onDownloadTrack {
                onDownloadTrack(track)
                return
            }
            guard let executor = player.downloadExecutor,
                  let surahNum = track.surah,
                  let rid = track.reciterId,
                  !rid.isEmpty
            else { return }
            if let activeDownloadTask {
                executor.cancel(taskId: activeDownloadTask.taskId)
                return
            }
            guard !isDownloaded else { return }
            let serverUrl = (try? engine.reciter(id: rid))?.rewayat
                .first(where: { track.rewayahId == nil || $0.id == track.rewayahId })?.serverUrl
            ReciterDownloadTracker.shared.startSurah(
                executor: executor,
                onFailure: { [player, engine, language] isOffline in
                    guard let meta = try? engine.surah(number: surahNum) else { return }
                    player.postNotice(
                        ReciterDownloadText.failureNotice(
                            surah: meta,
                            isOffline: isOffline,
                            engine: engine,
                            language: language
                        )
                    )
                },
                download: {
                    if let serverUrl, !serverUrl.isEmpty {
                        return try executor.downloadSurah(
                            serverUrl: serverUrl,
                            reciterId: rid,
                            rewayatId: track.rewayahId,
                            surah: surahNum
                        )
                    }
                    return try executor.downloadSurah(
                        reciterId: rid,
                        rewayatId: track.rewayahId,
                        surah: surahNum
                    )
                }
            )
        }

        return PlayerOptionsPayload(
            surah: surah,
            track: track,
            reciterId: supportsSurahControls ? track?.reciterId : nil,
            rewayatId: supportsSurahControls ? track?.rewayahId : nil,
            isUserUpload: isUpload,
            isLoved: isLoved,
            isDownloaded: isDownloaded,
            isDownloading: activeDownloadTask != nil,
            downloadProgress: activeDownloadTask?.progress ?? 0,
            activeVerseKey: nil,
            onEditDetails: editDetailsHandler,
            onDownload: downloadHandler,
            onAddToCollection: addToCollectionHandler,
            onToggleLove: {
                player.toggleLoveCurrentTrack()
            },
            onShare: canShareCurrentTrack ? { presentShareForCurrentTrack() } : nil,
            onGoToReciter: goToReciterHandler,
            onLearnAboutSurah: learnAboutSurahHandler,
            onOpenRepeatStudio: nil,
            onOpenQueueSheet: nil,
            onJumpToVerse: nil,
            engine: engine,
            language: language
        )
    }

    @MainActor
    private func presentOrganizeSheetForUploadTrack(_ track: AudioTrack) {
        guard let sheetCoordinator else { return }
        let uploadId = track.id.hasPrefix("upload-")
            ? String(track.id.dropFirst("upload-".count))
            : track.id
        let record = (try? engine.listUserUploads())?.first(where: { $0.id == uploadId })
        let upload = Self.uploadToOrganize(track: track, uploadId: uploadId, record: record)
        sheetCoordinator.present(
            .organizeRecitation(
                upload: upload,
                onSaved: nil,
                onDeleted: {
                    player.purgeDeletedUploads(
                        uploadIds: [upload.id],
                        filePaths: track.localPath.map { [$0] } ?? []
                    )
                }
            ),
            replaceActive: true
        )
    }

    /// The stored record as it is: the track shows a display title, a custom reciter as its reciter
    /// and sometimes a catalogue stream id as its rewayah, which the sheet would save.
    static func uploadToOrganize(
        track: AudioTrack,
        uploadId: String,
        record: UserUploadRecord?
    ) -> UserAudioUpload {
        guard let record else {
            let localFilename = track.localPath.map { URL(fileURLWithPath: $0).lastPathComponent }
                ?? "\(uploadId).mp3"
            return UserAudioUpload(
                id: uploadId,
                title: track.title,
                reciterName: track.artist,
                surahId: track.surah,
                startAyah: track.ayah,
                localFilename: localFilename,
                fileSizeBytes: 0,
                originalFilename: localFilename,
                reciterId: track.reciterId,
                durationMs: track.durationMs
            )
        }
        return UserAudioUpload(
            id: record.id,
            title: record.title ?? record.originalFilename,
            reciterName: track.artist,
            surahId: record.surahNumber,
            startAyah: record.startVerse,
            endAyah: record.endVerse,
            rewayahId: record.rewayah ?? "hafs",
            localFilename: record.localPath,
            fileSizeBytes: 0,
            createdAtMs: record.createdAtMs,
            originalFilename: record.originalFilename,
            reciterId: record.reciterId,
            customReciterId: record.customReciterId,
            style: record.style,
            uploadType: record.uploadType,
            category: record.category,
            recordingType: record.recordingType,
            durationMs: record.durationMs ?? track.durationMs,
            isPersonal: record.isPersonal
        )
    }

    @MainActor
    private var isPhoneIdiom: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom != .pad
        #else
        false
        #endif
    }

    @MainActor
    private func dismissActiveSheet() {
        sheetCoordinator?.clearInlineOverlay()
        activeSheet = nil
    }

    @MainActor
    private func registeredSheetId(for sheet: ActivePlayerSheet) -> BayaanRegisteredSheetId {
        switch sheet {
        case .speed: return .playbackSpeed
        case .sleepTimer: return .sleepTimer
        case .repeatStudio: return .mushafRepeatOptions
        case .ambient: return .ambientSounds
        case .queue, .options, .surahInfo: return .playerOptions
        case .reciterSwitcher: return .selectReciter
        case .displayOptions: return .mushafLayout
        case .followAlongExplainer: return .followAlong
        }
    }

    @MainActor
    private func presentPlayerSheet(
        _ sheet: ActivePlayerSheet,
        replaceActive: Bool = false,
        repeatVerses: (start: VerseKey, end: VerseKey)? = nil
    ) {
        if (sheet == .reciterSwitcher || sheet == .repeatStudio) && !supportsSurahControls {
            return
        }
        if sheet == .surahInfo && currentSurahMeta == nil {
            return
        }
        repeatStudioVerses = repeatVerses
        if !isPhoneIdiom, let sheetCoordinator {
            let request: BayaanRegisteredSheetRequest?
            switch sheet {
            case .speed:
                request = .playbackSpeed
            case .sleepTimer:
                request = .sleepTimer
            case .repeatStudio:
                guard let surahNum = currentTrack?.surah, currentTrack?.source != .adhkar else { return }
                request = .mushafRepeatOptions(
                    surahNumber: repeatVerses?.start.surah ?? surahNum,
                    fromAyah: repeatVerses?.start.ayah,
                    toAyah: repeatVerses?.end.ayah
                )
            case .ambient:
                request = .ambientSounds(
                    mixer: player.ambientMixer,
                    isMainActivelyPlaying: {
                        player.isActivelyPlaying || player.playbackState.status == .loading
                    }
                )
            case .options:
                request = .playerOptions(
                    surah: currentSurahMeta,
                    payload: playerOptionsPayload,
                    initialShowInfo: false,
                    onShare: shareAction(closingSheet: { sheetCoordinator.dismissActive() }),
                    onSwitchReciter: {
                        presentPlayerSheet(.reciterSwitcher, replaceActive: true)
                    },
                    onJumpToVerse: { key in
                        sheetCoordinator.dismissActive()
                        closePlayer()
                        onJumpToVerse(key)
                    }
                )
            case .surahInfo:
                request = .playerOptions(
                    surah: currentSurahMeta,
                    payload: playerOptionsPayload,
                    initialShowInfo: true,
                    onShare: shareAction(closingSheet: { sheetCoordinator.dismissActive() }),
                    onSwitchReciter: {
                        presentPlayerSheet(.reciterSwitcher, replaceActive: true)
                    },
                    onJumpToVerse: { key in
                        sheetCoordinator.dismissActive()
                        closePlayer()
                        onJumpToVerse(key)
                    }
                )
            case .reciterSwitcher:
                guard let surahNum = currentTrack?.surah, currentTrack?.source != .adhkar else { return }
                request = .selectReciter(surahNumber: surahNum)
            case .displayOptions:
                request = nil
            case .followAlongExplainer:
                // The player's own sheet: a reciter tapped in it also closes the player.
                request = nil
            case .queue:
                request = nil
            }
            if let request {
                if activeSheet != nil {
                    activeSheet = nil
                }
                sheetCoordinator.present(request, replaceActive: replaceActive)
                return
            }
        }

        if isPhoneIdiom || activeSheet == nil || !replaceActive {
            showOwnSheet(sheet)
        } else {
            activeSheet = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                showOwnSheet(sheet)
            }
        }
    }

    /// Shows a sheet the coordinator does not host, registered so that Escape closes it before the player.
    @MainActor
    private func showOwnSheet(_ sheet: ActivePlayerSheet) {
        activeSheet = sheet
        sheetCoordinator?.registerInlineOverlay(sheetId: registeredSheetId(for: sheet)) {
            dismissActiveSheet()
        }
    }

    /// Repeat on a verse pauses, leaves the player and opens the Mushaf's playback options for it, or
    /// offers Follow Along when the reciter has no timings (`VerseActionsSheet.tsx`
    /// `handlePlayerRepeat`, `handleShowFollowAlong`).
    @MainActor
    private func openRepeatOptions(from start: VerseKey, to end: VerseKey, payload: VerseSelectionPayload) {
        let canRepeat = VerseRepeatStudioSheet.canRepeat(surah: start.surah, player: player, engine: engine)
        sheetCoordinator?.dismissActive()
        selectedVerseStudyPayload = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if !canRepeat {
                presentPlayerSheet(.followAlongExplainer)
            } else if let onOpenMushafPlayerOptions {
                let status = player.playbackState.status
                if status == .playing || status == .loading {
                    player.dispatch(.pause)
                }
                closePlayer()
                onOpenMushafPlayerOptions(start, end, payload.rewayah == .hafs ? nil : payload.unitKeys.first)
            } else {
                presentPlayerSheet(.repeatStudio, repeatVerses: (start: start, end: end))
            }
        }
    }

    /// Play from Here moves the playing recitation to the verse and never starts another one
    /// (`VerseActionsSheet.tsx` `handlePlayerPlayFromHere`). False when the reciter has no verse
    /// timings, so Follow Along is to be offered. Timings still loading or unusable for this surah
    /// are not that: the player says why it cannot start there.
    @MainActor
    static func playFromHere(
        _ start: VerseKey,
        payload: VerseSelectionPayload,
        player: BayaanAudioPlayer
    ) -> Bool {
        let track = player.playbackState.currentTrack
        guard player.isFollowAlongAvailable
            || hasFollowAlongTimings(track: track, engine: player.engine)
        else {
            // RN retries a failed timing load when asked to play from a verse; a refused seek does too.
            player.retryFailedTimestampsIfNeeded()
            return false
        }
        // The queue can move on while the sheet is open.
        guard track?.surah == start.surah else {
            postOtherSurahNotice(player)
            return true
        }
        // A refused seek posts a notice and nothing may play from the old position.
        let notice = player.activeNotice?.id
        if payload.rewayah != .hafs, payload.hafsKeys.contains(start), let unit = payload.unitKeys.first {
            player.seekToRewayahUnit(unit, rewayah: payload.rewayah, fallbackHafsAyah: start.ayah)
        } else {
            player.seekToAyah(start.ayah)
        }
        guard player.activeNotice?.id == notice else { return true }
        if player.playbackState.status != .playing {
            player.dispatch(.play)
        }
        return true
    }

    @MainActor
    private static func postOtherSurahNotice(_ player: BayaanAudioPlayer) {
        let engine = player.engine
        let language = engine.currentLanguage()
        player.postNotice(AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: .error,
            title: BayaanLocalizedText.t(
                engine,
                "native:playFromHere.unavailable",
                language: language,
                en: "Can't start at this verse",
                ar: "تعذّر البدء من هذه الآية"
            ),
            message: BayaanLocalizedText.t(
                engine,
                "native:playFromHere.otherSurah",
                language: language,
                en: "The player is now on another surah.",
                ar: "المشغّل الآن على سورة أخرى."
            ),
            dedupeKey: "play-from-here|\(UUID().uuidString)"
        ))
    }

    @MainActor
    private func playFromVerseSheet(_ start: VerseKey, payload: VerseSelectionPayload) {
        guard !Self.playFromHere(start, payload: payload, player: player) else { return }
        sheetCoordinator?.dismissActive()
        selectedVerseStudyPayload = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            presentPlayerSheet(.followAlongExplainer)
        }
    }

    /// The rule of the verse sheet's own list (`VerseStudyStore`): the last edition stays selected.
    static func togglingTranslation(_ id: String, in ids: [String]) -> [String] {
        guard ids.contains(id) else { return ids + [id] }
        return ids.count > 1 ? ids.filter { $0 != id } : ids
    }

    static func movingTranslation(from: Int, to: Int, in ids: [String]) -> [String] {
        guard from != to, ids.indices.contains(from), ids.indices.contains(to) else { return ids }
        var moved = ids
        let id = moved.remove(at: from)
        moved.insert(id, at: to)
        return moved
    }

    @MainActor
    private func saveTranslations(_ ids: [String]) {
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(activeTranslationIds: ids))
        refreshCachedMushafScript()
    }

    @MainActor
    private func toggleTranslation(_ id: String) {
        saveTranslations(Self.togglingTranslation(id, in: activeTranslationIdsForDisplay))
    }

    @MainActor
    private func moveTranslation(from: Int, to: Int) {
        saveTranslations(Self.movingTranslation(from: from, to: to, in: activeTranslationIdsForDisplay))
    }

    @MainActor
    private func presentVerseStudy(_ payload: VerseSelectionPayload) {
        let themeSpec = MushafReadingThemeSpec.spec(
            for: ReadingThemeId(rawValue: theme.readingThemeID.rawValue) ?? .cream
        )
        if let sheetCoordinator {
            sheetCoordinator.present(
                .verseActions(
                    verseKey: payload.verseKey,
                    tappedWordPosition: payload.wordPosition,
                    pageNumber: nil,
                    studyService: studyService,
                    themeSpec: themeSpec,
                    selectedTranslationIds: activeTranslationIdsForDisplay,
                    tajweedEnabled: cachedTajweedEnabled,
                    rewayah: payload.rewayah,
                    mushafScript: activeMushafScript,
                    initialScreen: payload.initialScreen,
                    wordStudyOnly: payload.wordStudyOnly,
                    unitKeys: payload.unitKeys,
                    hafsKeys: payload.hafsKeys,
                    rangeLabel: payload.rangeLabel,
                    onJumpToVerse: { key in
                        sheetCoordinator.dismissActive()
                        closePlayer()
                        onJumpToVerse(key)
                    },
                    onPlaySelection: { start, _ in
                        playFromVerseSheet(start, payload: payload)
                    },
                    onRepeatRange: { start, end in
                        openRepeatOptions(from: start, to: end, payload: payload)
                    },
                    onToggleTranslationEdition: { toggleTranslation($0) },
                    onReorderTranslationEdition: { moveTranslation(from: $0, to: $1) }
                )
            )
            return
        }
        selectedVerseStudyPayload = payload
    }

    public var body: some View {
        playerSurface
            .environment(\.playerStudyService, studyService)
            .environment(\.playerTranslationFontSize, translationFontSize)
            .environment(\.playerVerseTrackingUnavailable, Self.isVerseTrackingUnavailable(player: player))
            .onChange(of: sheetCoordinator?.activeSheet == nil) { _, isNil in
                if isNil {
                    refreshCachedMushafScript()
                    refreshPersistedDisplayOptions()
                }
            }
            .onChange(of: followAlongKeyPresses) { _, _ in
                handleFollowAlongTap()
            }
    }

    private var playerSurface: some View {
        ZStack {
            GeometryReader { proxy in
                let insets = proxy.safeAreaInsets
                // `proxy.size` leaves out the safe area, which includes the keyboard.
                let isTabletLayout = BayaanTabletSidebarMetrics.isTabletShell(
                    windowSize: CGSize(
                        width: proxy.size.width + insets.leading + insets.trailing,
                        height: proxy.size.height + insets.top + insets.bottom
                    )
                )

                Group {
                    if isTabletLayout {
                        ZStack {
                            theme.readingSurface.background
                                .ignoresSafeArea()
                            TabletPlayerLayout(
                                player: player,
                                engine: engine,
                                windowSize: proxy.size,
                                startWithQueue: showQueueInline,
                                showTranslation: $showTranslation,
                                showWordByWord: $showWordByWord,
                                arabicFontSize: $arabicFontSize,
                                followAlongUserScrolled: $followAlongUserScrolled,
                                optionsPayload: playerOptionsPayload,
                                onOpenSpeedSheet: { presentPlayerSheet(.speed) },
                                onOpenSleepTimerSheet: { presentPlayerSheet(.sleepTimer) },
                                onOpenRepeatStudio: { presentPlayerSheet(.repeatStudio) },
                                onOpenAmbientSheet: { presentPlayerSheet(.ambient) },
                                onOpenReciterSwitcher: { presentPlayerSheet(.reciterSwitcher) },
                                onOpenFollowAlongExplainer: { presentPlayerSheet(.followAlongExplainer) },
                                onOpenMushafLayout: openMushafLayoutAction,
                                onOpenVerseStudy: { payload in
                                    presentVerseStudy(payload)
                                },
                                onGoToReciter: onGoToReciter.map { cb in
                                    { rid in
                                        closePlayer()
                                        cb(rid)
                                    }
                                },
                                onDismiss: { closePlayer() },
                                onInteractiveDragChanged: onInteractiveDragChanged,
                                onInteractiveDragEnded: onInteractiveDragEnded,
                                activeTranslationIds: activeTranslationIdsForDisplay,
                                tajweedEnabled: cachedTajweedEnabled
                            )
                            .padding(.top, safeAreaTopInset ?? 0)
                        }
                    } else {
                        phonePlayerBody(
                            containerWidth: proxy.size.width,
                            topSafeInset: safeAreaTopInset ?? proxy.safeAreaInsets.top
                        )
                    }
                }
            }
            .accessibilityHidden(isPhoneIdiom && activeSheet != nil)

            // iPhone in-hierarchy flush bottom sheet overlay (`AdaptiveActionSheet.tsx` 1:1):
            // Renders edge-to-edge full width & flush bottom with `isInHierarchy: true`
            // (via `PlayerFlushActionSheet` + `playerSheetDismissAction`). `BayaanActionSheetContainer`
            // owns the smooth spring slide-in/out & scrim animation directly — use `.transition(.identity)`
            // so there is ZERO raw `.transition(.opacity)` double-fade, jump, or flicker.
            if isPhoneIdiom, let sheet = activeSheet {
                sheetContent(for: sheet)
                    .id(sheet)
                    .environment(\.playerSheetDismissAction, {
                        dismissActiveSheet()
                    })
                    .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                    .environment(\.bayaanLanguage, language)
                    .ignoresSafeArea()
                    .accessibilityElement(children: .contain)
                    .accessibilityAction(.escape) { dismissActiveSheet() }
                    .transition(.identity)
                    .zIndex(100)
            }
        }
        // Hardware keyboard shortcuts are routed strictly through `BayaanKeyCommandRegistry`
        // Layer 4 (`PlayerKeyCommands` in `BayaanRootView.swift`) so Layer 5/6 suppression and
        // global `Escape` hierarchy stay authoritative (`[M9-M1]`).
        .onAppear {
            refreshCachedMushafScript()
            refreshPersistedDisplayOptions()
            refreshCachedSurahMeta()
            refreshCachedResolvedRewayah()
        }
        .onChange(of: showTranslation) { _, _ in
            persistCurrentDisplayOptions()
        }
        .onChange(of: showWordByWord) { _, _ in
            persistCurrentDisplayOptions()
        }
        .onChange(of: arabicFontSize) { _, _ in
            persistCurrentDisplayOptions()
        }
        .onDisappear {
            sheetCoordinator?.clearInlineOverlay()
        }
        .onChange(of: currentTrack?.surah) { _, _ in
            refreshCachedSurahMeta()
            followAlongUserScrolled = false
        }
        .onChange(of: currentTrack?.source) { _, _ in
            refreshCachedSurahMeta()
        }
        .onChange(of: currentTrack) { _, _ in
            refreshCachedResolvedRewayah()
        }
        .onChange(of: player.currentSurahMapping) { _, _ in
            refreshCachedResolvedRewayah()
        }
        .onChange(of: language) { _, _ in
            refreshCachedMushafScript()
            refreshPersistedDisplayOptions()
            refreshCachedSurahMeta()
            refreshCachedResolvedRewayah()
        }
        .onChange(of: mushafScript) { _, _ in
            refreshCachedMushafScript()
        }
        .onChange(of: activeSheet == nil) { _, isNil in
            if isNil {
                sheetCoordinator?.clearInlineOverlay()
                refreshCachedMushafScript()
                // The sheet can take the touch from the Repeat button, so its action never ran.
                didLongPressRepeat = false
            }
        }
        .sheet(
            item: Binding(
                get: {
                    (!isPhoneIdiom
                        && (sheetCoordinator == nil
                            || activeSheet == .queue
                            || activeSheet == .displayOptions
                            || activeSheet == .followAlongExplainer))
                        ? activeSheet
                        : nil
                },
                set: { if !isPhoneIdiom { activeSheet = $0 } }
            )
        ) { sheet in
            sheetContent(for: sheet)
                .presentationDetents(detents(for: sheet))
                .presentationDragIndicator(.hidden)
                .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
                .environment(\.bayaanLanguage, language)
        }
        .sheet(
            item: Binding(
                get: { sheetCoordinator == nil ? selectedVerseStudyPayload : nil },
                set: { if sheetCoordinator == nil { selectedVerseStudyPayload = $0 } }
            )
        ) { payload in
            let themeSpec = MushafReadingThemeSpec.spec(
                for: ReadingThemeId(rawValue: theme.readingThemeID.rawValue) ?? .cream
            )
            VerseActionsSheetView(
                payload: payload,
                engine: engine,
                player: player,
                studyService: studyService,
                themeSpec: themeSpec,
                selectedTranslationIds: activeTranslationIdsForDisplay,
                tajweedEnabled: cachedTajweedEnabled,
                mushafScript: activeMushafScript,
                onJumpToVerse: { key in
                    selectedVerseStudyPayload = nil
                    closePlayer()
                    onJumpToVerse(key)
                },
                onPlaySelection: { start, _ in
                    playFromVerseSheet(start, payload: payload)
                },
                onRepeatRange: { start, end in
                    openRepeatOptions(from: start, to: end, payload: payload)
                },
                onToggleTranslationEdition: { toggleTranslation($0) },
                onReorderTranslationEdition: { moveTranslation(from: $0, to: $1) }
            )
            .presentationDetents([.medium, .large])
            .bayaanTheme(readingTheme: theme.readingThemeID, accent: theme.primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
        }
        #if os(iOS)
        .sheet(
            isPresented: Binding(
                get: { shareActivityURL != nil },
                set: { if !$0 { shareActivityURL = nil } }
            )
        ) {
            if let url = shareActivityURL {
                PlayerActivityShareSheet(items: [url])
                    .presentationDetents([.medium, .large])
            }
        }
        #endif
        .modifier(BayaanFullPlayerSheetSizingModifier())
    }

    // MARK: - Phone Full Player Body (`PlayerContent/index.tsx` 1:1)

    private func phonePlayerBody(containerWidth: CGFloat, topSafeInset: CGFloat) -> some View {
        let isUntagged = isUntaggedUpload
        let isNonSurah = isAdhkarOrNonSurahTrack
        let usesExplicitSafeTop = safeAreaTopInset != nil
        let effectiveTopInset = usesExplicitSafeTop ? topSafeInset : 0
        // Exact `PlayerContent/index.tsx:243`: `insets.top + @ms(4) + headerHeight`
        let contentTopPadding: CGFloat = topSafeInset + BayaanScale.ms(4) + BayaanScale.ms(61.0)
        // Exact `QuranView/index.tsx:649`: `controlsHeight (~295pt) + verticalScale(60)`
        let contentBottomPadding: CGFloat = 296 + BayaanScale.vs(60)
        let cardMarginH: CGFloat = BayaanScale.ms(16)
        // Also while paused: the verse stays highlighted (`QuranView/index.tsx:595`).
        let isFollowAlongLocked = supportsSurahControls
            && player.followAlongEnabled
            && player.isFollowAlongAvailable
            && !followAlongUserScrolled

        let isDismissDragEnabled = activeSheet == nil
        // Use `.global` coordinate space so translating the player container during interactive
        // swipe-down does not shift the drag origin and stall dismissal (`RF-01`).
        let dismissDrag = DragGesture(minimumDistance: 16, coordinateSpace: .global)
            .onChanged { value in
                guard isDismissDragEnabled else { return }
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                onInteractiveDragChanged?(value.translation.height)
            }
            .onEnded { value in
                guard isDismissDragEnabled else { return }
                onInteractiveDragEnded?(value.translation.height, value.velocity.height)
            }
        let pullDownAction: PlayerPullDownAction? = onInteractiveDragChanged == nil ? nil : PlayerPullDownAction(
            onChanged: { translationY in
                if isDismissDragEnabled { onInteractiveDragChanged?(translationY) }
            },
            onEnded: { translationY, velocityY in
                onInteractiveDragEnded?(translationY, velocityY)
            }
        )
        // These screens have no text to tap, so nothing would bring the controls back.
        let cannotLeaveImmersive = isUntagged || currentTrack == nil

        // The verses and the queue follow the reading theme; the header and controls stay on the chrome.
        let surface = theme.readingSurface
        let surfaceColor = surface.background

        return ZStack {
            surfaceColor
                .ignoresSafeArea()

            // Edge-to-edge QuranView, AdhkarNowPlaying, UploadPlaceholder, or inline QueueList (`PlayerContent/index.tsx:204-249`)
            if showQueueInline {
                PlayerQueueListView(
                    player: player,
                    topInset: contentTopPadding,
                    bottomInset: contentBottomPadding,
                    onGoToReciter: onGoToReciter.map { cb in
                        { rid in
                            closePlayer()
                            cb(rid)
                        }
                    }
                )
                .environment(\.bayaanTheme, surface)
                .ignoresSafeArea()
            } else if isUntagged, let track = currentTrack {
                PlayerUploadPlaceholderView(
                    track: track,
                    engine: engine,
                    onEditDetails: playerOptionsPayload.onEditDetails
                )
            } else if isNonSurah, let track = currentTrack {
                PlayerAdhkarNowPlayingView(
                    track: track,
                    engine: engine,
                    topInset: contentTopPadding,
                    bottomInset: contentBottomPadding,
                    onTapBackground: {
                        withAnimation(.easeInOut(duration: 0.30)) {
                            isImmersive.toggle()
                        }
                    }
                )
            } else if let surahNum = currentTrack?.surah, currentTrack?.source != .adhkar {
                PlayerQuranView(
                    surahNumber: surahNum,
                    activeAyah: player.activeVerseKey?.ayah,
                    activeVerseKeys: activeVerseKeySet,
                    activeUnitKeys: activeUnitKeySet,
                    activeWordPosition: nil,
                    isBasmalaActive: player.isInBasmalaIntro,
                    displayedRewayah: resolvedTrackRewayah.rewayah,
                    followAlongLocked: isFollowAlongLocked,
                    showTranslation: showTranslation,
                    showWordByWord: showWordByWord,
                    arabicFontSize: arabicFontSize,
                    activeTranslationIds: activeTranslationIdsForDisplay,
                    tajweedEnabled: cachedTajweedEnabled,
                    topInset: contentTopPadding,
                    bottomInset: contentBottomPadding,
                    engine: engine,
                    onTapVerse: {
                        withAnimation(.easeInOut(duration: 0.30)) {
                            isImmersive.toggle()
                        }
                    },
                    onTapAyahPlay: { ayah in
                        player.seekToAyah(ayah)
                    },
                    onTapRewayahUnitPlay: { unitKey, fallbackHafsAyah in
                        player.seekToRewayahUnit(
                            unitKey,
                            rewayah: resolvedTrackRewayah.rewayah,
                            fallbackHafsAyah: fallbackHafsAyah
                        )
                    },
                    onOpenVerseStudy: { payload in
                        presentVerseStudy(payload)
                    },
                    onUserScrolledManually: {
                        followAlongUserScrolled = true
                    }
                )
                .environment(\.bayaanTheme, surface)
                .ignoresSafeArea()
            } else {
                Color.clear
                    .ignoresSafeArea()
            }

            // Top status-bar & floating-header backdrop mask: the solid surface colour through
            // the full `topSafeInset` so scrolled Arabic/English verses NEVER bleed behind the
            // iOS status bar (`9:41`, signal, battery), then fading softly down behind the
            // floating glass header capsule.
            VStack(spacing: 0) {
                surfaceColor
                    .frame(height: max(0, topSafeInset))
                LinearGradient(
                    stops: [
                        .init(color: surfaceColor, location: 0.0),
                        .init(color: surfaceColor.opacity(0.92), location: 0.35),
                        .init(color: surfaceColor.opacity(0.45), location: 0.72),
                        .init(color: surfaceColor.opacity(0.0), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: BayaanScale.ms(44))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)

            // Floating Top Header + Floating Bottom Controls (300ms Immersive fade)
            // Positioned identically to `PlayerContent/index.tsx:258, 361`:
            // header at `insets.top + @ms(4)`, bottom controls at absolute `bottom: @ms(20)`.
            // Constrained strictly to `containerWidth` so Header & Controls align symmetrically (`L=R=@ms(16)`).
            VStack(spacing: 8) {
                headerOverlay(
                    dismissDrag: dismissDrag,
                    isDismissDragEnabled: isDismissDragEnabled
                )
                    .padding(.top, effectiveTopInset + BayaanScale.ms(4))
                    .padding(.horizontal, cardMarginH)

                Spacer()

                controlsOverlay(containerWidth: containerWidth)
                    .padding(.horizontal, cardMarginH)
                    .padding(.bottom, BayaanScale.ms(20))
                    .simultaneousGesture(dismissDrag, including: isDismissDragEnabled ? .all : .subviews)
            }
            .frame(width: containerWidth)
            .ignoresSafeArea(edges: usesExplicitSafeTop ? [.top, .bottom] : [.bottom])
            .opacity(isImmersive ? 0 : 1)
            .allowsHitTesting(!isImmersive && !(isPhoneIdiom && activeSheet != nil))
            .animation(.easeInOut(duration: 0.30), value: isImmersive)

            // Notices stay visible in immersive mode, in the place under the header.
            VStack(spacing: 0) {
                PlayerNoticesOverlayHost(player: player, engine: engine)
                    .padding(.top, effectiveTopInset + BayaanScale.ms(4) + BayaanScale.ms(61) + 8)
                    .padding(.horizontal, cardMarginH)
                Spacer(minLength: 0)
            }
            .frame(width: containerWidth)
            .ignoresSafeArea(edges: usesExplicitSafeTop ? [.top, .bottom] : [.bottom])
        }
        .environment(\.playerPullDownAction, pullDownAction)
        .onChange(of: cannotLeaveImmersive) { _, cannotLeave in
            if cannotLeave { isImmersive = false }
        }
        #if os(iOS)
        .statusBarHidden(isImmersive && !isParked)
        #endif
    }

    // MARK: - Top Floating @ms(38) Liquid Glass Header (`Header.tsx` 1:1)

    private func headerOverlay<Drag: Gesture>(
        dismissDrag: Drag,
        isDismissDragEnabled: Bool
    ) -> some View {
        let surahMeta = currentSurahMeta
        let nonSurahTitle = currentTrack.map {
            BayaanPlayerStudyL10n.localizedTrackTitle($0, engine: engine, language: language)
        } ?? BayaanPlayerStudyL10n.appName(language: language)
        let surahFallback = surahMeta?.nameArabic ?? nonSurahTitle
        let pillSize = BayaanScale.ms(44)
        let closeIconSize = BayaanScale.ms(16.5)
        let optionsIconSize = BayaanScale.ms(16.0)
        let edgeInset = BayaanScale.ms(10)
        let qcfFontSize = BayaanScale.ms(20)
        let headerRadius = BayaanScale.ms(38)

        return HStack(spacing: 0) {
            GlassPillButton(size: pillSize, showBorder: false) {
                closePlayer()
            } content: {
                Image(systemName: "xmark")
                    .font(.system(size: closeIconSize, weight: .medium))
                    .foregroundStyle(theme.text)
            }
            .frame(width: pillSize, height: pillSize)
            .accessibilityLabel(tr("player:a11y.closePlayer", en: "Close player", ar: "إغلاق المشغّل"))
            .accessibilityIdentifier("player_close_button")

            // Bind `dismissDrag` ONLY to the center non-button Surah title area so `player_close_button`
            // and `player_options_button` have ZERO drag-gesture interference after animated morph expand.
            HStack(spacing: 0) {
                Spacer(minLength: 4)

                Group {
                    if let surahNum = currentTrack?.surah, currentTrack?.source != .adhkar {
                        PlayerSurahNameQCFView(
                            surahNumber: surahNum,
                            fontSize: qcfFontSize,
                            color: theme.text,
                            fallbackText: surahFallback
                        )
                        .offset(y: BayaanScale.ms(2.5))
                        .accessibilityLabel(
                            surahMeta.map { M5Formatting.surahDisplayName($0, language: language) } ?? surahFallback
                        )
                    } else {
                        Text(nonSurahTitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(16), weight: .semibold, language: language))
                            .foregroundStyle(theme.text)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: BayaanScale.ms(200))

                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, minHeight: pillSize)
            .contentShape(Rectangle())
            .gesture(dismissDrag, including: isDismissDragEnabled ? .all : .subviews)

            Button {
                presentPlayerSheet(.options)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: optionsIconSize, weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: pillSize, height: pillSize)
                    .background(theme.text.opacity(0.001), in: Circle())
                    .bayaanGlassSurface(
                        in: Capsule(style: .continuous),
                        interactive: true,
                        showBorder: false
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(BayaanPressScaleStyle(scaleTo: 0.94))
            .accessibilityLabel(tr("player:a11y.moreOptions", en: "More options", ar: "خيارات إضافية"))
            .accessibilityIdentifier("player_options_button")
        }
        .padding(.horizontal, edgeInset)
        .frame(minHeight: BayaanScale.ms(54))
        .padding(.vertical, BayaanScale.ms(3.5))
        .background(
            Color.black.opacity(0.001),
            in: RoundedRectangle(cornerRadius: headerRadius, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: headerRadius, style: .continuous))
        .bayaanGlassSurface(
            in: RoundedRectangle(cornerRadius: headerRadius, style: .continuous),
            interactive: false,
            showBorder: true
        )
        // Prevent iOS 26 `.glassEffect` on the outer header capsule from coalescing
        // `player_close_button`'s accessibility frame to the full header width (`RF-01`).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player_header_bar")
    }

    // MARK: - Bottom Floating @ms(38) Liquid Glass Controls Card (`TrackInfo` + `ProgressBar` + `Controls` + 7 `ControlButtons`)

    private func controlsOverlay(containerWidth: CGFloat) -> some View {
        let track = currentTrack
        let isLoved = track.map { player.isTrackLoved($0.id) } ?? false
        let resolvedRewayah = resolvedTrackRewayah
        let canSwitchReciter = supportsSurahControls
        let displayTitle: String = track.map {
            BayaanPlayerStudyL10n.localizedTrackTitle($0, engine: engine, language: language)
        } ?? tr("common:status.empty", en: "Nothing here yet", ar: "لا يوجد شيء هنا بعد")
        let displayArtist: String = track.map {
            BayaanPlayerStudyL10n.localizedTrackArtist($0, engine: engine, language: language)
        } ?? tr("sheets:selectReciter.title", en: "Select Reciter", ar: "اختيار القارئ")
        let rewayahLine: String = {
            guard let track else { return "" }
            if track.source == .adhkar {
                if !track.subtitle.isEmpty && track.subtitle != track.title && track.subtitle != track.artist {
                    return track.subtitle
                }
                return tr("common:terms.adhkar", en: "Adhkar", ar: "الأذكار")
            }
            guard PlayerTrackMetadataHelper.namesRewayah(resolvedRewayah) else { return "" }
            return PlayerTrackMetadataHelper.phoneRewayahLine(
                shortLabel: resolvedRewayah.shortLabel,
                track: track,
                engine: engine,
                rewayah: resolvedRewayah.rewayah,
                language: language
            )
        }()
        let nowPlayingLabel = BayaanPlayerStudyL10n.tWith(
            "player:a11y.nowPlaying",
            params: [
                TranslationParam(key: "title", value: displayTitle),
                TranslationParam(key: "artist", value: displayArtist),
            ],
            engine: engine,
            language: language,
            en: "{{title}}, {{artist}}",
            ar: "{{title}}، {{artist}}"
        )
        let opensReciter = canSwitchReciter && onGoToReciter != nil && openableReciterId != nil
        let openReciterHint = opensReciter
            ? tr("player:a11y.openReciter", en: "Opens the reciter's profile", ar: "يفتح صفحة القارئ")
            : ""
        let isLoading = player.currentPlaybackStatus == .loading
        let showSpinner = player.showBufferingSpinner
        let canNext = player.capabilities.canNext && !isLoading
        let isPlaying = player.isActivelyPlaying || isLoading
        let avatarSize = BayaanScale.ms(50)
        let cardRadius = BayaanScale.ms(38)
        let fifteenDigits = ListeningFormatting.localizeDigits("15", language: language)
        let skipBackLabel = BayaanPlayerStudyL10n.tWith(
            "player:a11y.skipBack",
            params: [TranslationParam(key: "seconds", value: fifteenDigits)],
            engine: engine,
            language: language,
            en: "Back {{seconds}} seconds",
            ar: "رجوع {{seconds}} ثانية"
        )
        let skipForwardLabel = BayaanPlayerStudyL10n.tWith(
            "player:a11y.skipForward",
            params: [TranslationParam(key: "seconds", value: fifteenDigits)],
            engine: engine,
            language: language,
            en: "Forward {{seconds}} seconds",
            ar: "تقديم {{seconds}} ثانية"
        )

        return VStack(spacing: 0) {
            // 1. TrackInfo (`TrackInfo.tsx`: @ms(50) avatar, @ms(14) bold surah, @ms(12) semibold artist, @ms(10) "Hafs • Murattal", @ms(50) love pill)
            // Exact `TrackInfo.tsx:83-107`: tapping the reciter image / track info navigates to the Reciter Profile page.
            HStack(spacing: BayaanScale.ms(8)) {
                Button {
                    guard let rid = openableReciterId, let goToReciter = onGoToReciter else { return }
                    #if os(iOS)
                    BayaanHaptics.impact(.light)
                    #endif
                    closePlayer()
                    goToReciter(rid)
                } label: {
                    HStack(spacing: BayaanScale.ms(12)) {
                        PlayerReciterArtwork(track: track, size: avatarSize, cornerRadius: avatarSize / 2)

                        VStack(alignment: .leading, spacing: BayaanScale.ms(1)) {
                            Text(displayTitle)
                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .bold, language: language))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)

                            Text(displayArtist)
                                .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                                .foregroundStyle(theme.text.opacity(0.70))
                                .lineLimit(1)

                            if !rewayahLine.isEmpty {
                                Text(rewayahLine)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(10), weight: .medium, language: language))
                                    .foregroundStyle(theme.textSecondary.opacity(0.70))
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canSwitchReciter)
                .accessibilityLabel(nowPlayingLabel)
                .accessibilityHint(openReciterHint)
                .accessibilityIdentifier("player_reciter_switcher_button")

                GlassPillButton(size: avatarSize, showBorder: false) {
                    player.toggleLoveCurrentTrack()
                } content: {
                    Image(systemName: isLoved ? "heart.fill" : "heart")
                        .font(.system(size: BayaanScale.ms(18.0), weight: .medium))
                        .foregroundStyle(isLoved ? Color.red : theme.text)
                }
                .accessibilityLabel(
                    isLoved
                        ? tr("sheets:options.removeFromLoved", en: "Remove from Loved", ar: "إزالة من المحبّبة")
                        : tr("sheets:options.addToLoved", en: "Add to Loved", ar: "إضافة إلى المحبّبة")
                )
                .accessibilityIdentifier("player_love_button")
            }
            .padding(.bottom, BayaanScale.ms(10))

            // 2. Scrubber + Elapsed / Remaining Timestamps (`ProgressBar.tsx` + `PlaybackControls/index.tsx:26` @ms(16) gap)
            PhoneLiveScrubberView(player: player)
                .padding(.horizontal, BayaanScale.ms(10))
                .padding(.bottom, BayaanScale.ms(16))

            // 3. 5-Button Transport Controls (`Controls.tsx:100-218`: outer ±15s + tightly packed `centerControls` [Prev] [Play @ms(32)] [Next] — FORCED LTR)
            HStack(spacing: 0) {
                Button {
                    player.skipBackward15()
                } label: {
                    PlayerSeekBadgeGlyph(
                        forward: false,
                        color: isLoading ? theme.textSecondary.opacity(0.45) : theme.text,
                        language: language,
                        isTablet: false
                    )
                    .frame(minWidth: BayaanScale.ms(28), minHeight: BayaanScale.ms(44))
                    .background(theme.text.opacity(0.001))
                    .contentShape(Rectangle())
                }
                .buttonStyle(BayaanPressScaleStyle())
                .disabled(isLoading)
                .accessibilityLabel(skipBackLabel)
                .accessibilityIdentifier("player_seek_back_15")

                HStack(spacing: 0) {
                    Button {
                        player.dispatch(.skipPrevious)
                    } label: {
                        BayaanIconView(
                            .previous,
                            size: BayaanScale.ms(16),
                            color: isLoading ? theme.textSecondary : theme.text
                        )
                        .opacity(isLoading ? 0.5 : 1.0)
                        .padding(BayaanScale.ms(8))
                        .background(theme.text.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .disabled(isLoading)
                    .accessibilityLabel(tr("player:a11y.previous", en: "Previous", ar: "السابق"))
                    .accessibilityIdentifier("player_prev_button")

                    Button {
                        guard !isLoading else { return }
                        player.dispatch(isPlaying ? .pause : .play)
                    } label: {
                        Group {
                            if showSpinner {
                                ProgressView()
                                    .tint(theme.text)
                                    .frame(width: BayaanScale.ms(32), height: BayaanScale.ms(32))
                            } else {
                                BayaanIconView(
                                    isPlaying ? .pause : .play,
                                    size: BayaanScale.ms(32),
                                    color: theme.text
                                )
                            }
                        }
                        .padding(BayaanScale.ms(8))
                        .background(theme.text.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .disabled(isLoading)
                    .padding(.leading, BayaanScale.ms(20))
                    .padding(.trailing, BayaanScale.ms(12))
                    .accessibilityLabel(
                        isPlaying
                            ? tr("common:actions.pause", en: "Pause", ar: "إيقاف مؤقت")
                            : tr("common:actions.play", en: "Play", ar: "تشغيل")
                    )
                    .accessibilityIdentifier("player_play_pause_button")

                    Button {
                        player.dispatch(.skipNext)
                    } label: {
                        BayaanIconView(
                            .next,
                            size: BayaanScale.ms(16),
                            color: canNext ? theme.text : theme.textSecondary
                        )
                        .opacity(canNext ? 1.0 : 0.5)
                        .padding(BayaanScale.ms(8))
                        .background(theme.text.opacity(0.001))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(BayaanPressScaleStyle())
                    .disabled(!canNext)
                    .accessibilityLabel(tr("player:a11y.next", en: "Next", ar: "التالي"))
                    .accessibilityIdentifier("player_next_button")
                }
                .frame(maxWidth: .infinity)

                Button {
                    player.skipForward15()
                } label: {
                    PlayerSeekBadgeGlyph(
                        forward: true,
                        color: isLoading ? theme.textSecondary.opacity(0.45) : theme.text,
                        language: language,
                        isTablet: false
                    )
                    .frame(minWidth: BayaanScale.ms(28), minHeight: BayaanScale.ms(44))
                    .background(theme.text.opacity(0.001))
                    .contentShape(Rectangle())
                }
                .buttonStyle(BayaanPressScaleStyle())
                .disabled(isLoading)
                .accessibilityLabel(skipForwardLabel)
                .accessibilityIdentifier("player_seek_forward_15")
            }
            .padding(.horizontal, BayaanScale.ms(16))
            .padding(.bottom, BayaanScale.ms(16))
            .environment(\.layoutDirection, .leftToRight)

            // 4. Exact 7-Button ControlButtons Row (`ControlButtons/index.tsx`: `paddingVertical: @ms(10)`)
            controlButtonsRow(containerWidth: containerWidth)
        }
        .padding(.horizontal, BayaanScale.ms(14))
        .padding(.top, BayaanScale.ms(14))
        .background(
            Color.black.opacity(0.001),
            in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
        .bayaanGlassSurface(
            in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous),
            interactive: false,
            showBorder: true
        )
    }

    /// What VoiceOver reads as the value of the Repeat button (`usePlayerA11y.ts:67`).
    static func repeatModeValue(
        _ mode: RepeatMode,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        func tr(_ key: String, en: String, ar: String) -> String {
            BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
        }
        switch mode {
        case .off: return tr("player:a11y.repeatOff", en: "Off", ar: "إيقاف")
        case .all: return tr("player:a11y.repeatAll", en: "All", ar: "الكل")
        case .one: return tr("player:a11y.repeatOne", en: "One", ar: "واحد")
        case .ayahRange: return tr("sheets:repeat.range", en: "Play the range", ar: "تكرار النطاق")
        }
    }

    private func controlButtonsRow(containerWidth: CGFloat) -> some View {
        let activeBg = theme.text.opacity(0.08)
        let speedChanged = abs(player.currentPlaybackRate - 1.0) > 0.01
        let repeatActive = player.currentRepeatMode != .off || player.repeatStudio.isActive
        let timerActive = player.isSleepTimerActive
        let ambientActive = player.ambientMixer.selectedTrack != nil
        let surahControlsEnabled = supportsSurahControls
        let followAvail = surahControlsEnabled && isFollowAlongSupported
        let followLocked = followAvail && player.followAlongEnabled && !followAlongUserScrolled
        let innerCardWidth = max(0, containerWidth - (2 * BayaanScale.ms(16)) - (2 * BayaanScale.ms(14)))
        let pillSize = min(BayaanScale.ms(44), max(36, floor(innerCardWidth / 7.0)))
        let buttonRadius = BayaanScale.ms(14)
        let iconSize = BayaanScale.ms(20)

        // Exact `ControlButtons/index.tsx:247` (`justifyContent: 'space-evenly'`):
        // 8 × `Spacer(minLength: 0)` around 7 buttons guarantees symmetric spacing with ZERO overflow.
        return HStack(spacing: 0) {
            Spacer(minLength: 0)

            // 1. Reading Settings (`ControlButtons/index.tsx:115-119`: Ionicons `options-outline` @ms(20))
            GlassPillButton(size: pillSize, showBorder: false) {
                guard surahControlsEnabled else { return }
                if let openMushafLayoutAction {
                    openMushafLayoutAction()
                } else {
                    presentPlayerSheet(.displayOptions)
                }
            } content: {
                IoniconsOptionsOutlineIcon(size: iconSize, color: theme.text)
                    .opacity(surahControlsEnabled ? 1.0 : 0.35)
            }
            .disabled(!surahControlsEnabled)
            .accessibilityLabel(tr("player:a11y.displayOptions", en: "Display options", ar: "خيارات العرض"))
            .accessibilityIdentifier("player_display_options_button")

            Spacer(minLength: 0)

            // 2. Playback Speed (Native `PlaybackSpeedMenu` with localized `١٫٢٥x` & sheet fallback)
            PlaybackSpeedMenu(
                player: player,
                engine: engine,
                accessibilityIdentifier: "player_speed_menu",
                onOpenSheet: { presentPlayerSheet(.speed) }
            ) {
                Text(PlaybackSpeedSheet.formattedSpeed(player.currentPlaybackRate, engine: engine))
                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    .frame(width: pillSize, height: pillSize)
                    .background(
                        speedChanged ? activeBg : theme.text.opacity(0.001),
                        in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }

            Spacer(minLength: 0)

            // 3. Repeat (tap cycles `off -> all -> one -> off`; long-press opens Verse A-B Repeat Studio)
            Button {
                // The button also fires when the finger lifts after a long press.
                guard !didLongPressRepeat else {
                    didLongPressRepeat = false
                    return
                }
                player.cycleRepeatMode()
            } label: {
                BayaanIconView(
                    player.currentRepeatMode == .one ? .repeatOne : .repeat,
                    size: iconSize,
                    color: theme.text
                )
                .frame(width: pillSize, height: pillSize)
                .background(
                    repeatActive ? activeBg : theme.text.opacity(0.001),
                    in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45)
                    .onChanged { _ in didLongPressRepeat = false }
                    .onEnded { _ in
                        guard surahControlsEnabled else { return }
                        didLongPressRepeat = true
                        presentPlayerSheet(.repeatStudio)
                    }
            )
            .buttonStyle(BayaanPressScaleStyle())
            .accessibilityLabel(tr("player:a11y.repeat", en: "Repeat", ar: "التكرار"))
            .accessibilityValue(
                Self.repeatModeValue(player.currentRepeatMode, engine: engine, language: language)
            )
            .accessibilityHint(
                surahControlsEnabled
                    ? tr("sheets:repeat.title", en: "Repeat Settings", ar: "إعدادات التكرار")
                    : ""
            )
            .accessibilityIdentifier("player_repeat_button")

            Spacer(minLength: 0)

            // 4. Sleep Timer (Native `SleepTimerMenu` with live countdown header & sheet fallback)
            SleepTimerMenu(
                player: player,
                accessibilityIdentifier: "player_sleep_timer_menu",
                onOpenSheet: { presentPlayerSheet(.sleepTimer) }
            ) {
                BayaanIconView(.timer, size: iconSize, color: theme.text, filled: timerActive)
                    .frame(width: pillSize, height: pillSize)
                    .background(
                        timerActive ? activeBg : theme.text.opacity(0.001),
                        in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }

            Spacer(minLength: 0)

            // 5. Ambient Sounds Mixer
            Button {
                presentPlayerSheet(.ambient)
            } label: {
                BayaanIconView(.ambient, size: iconSize, color: theme.text, filled: ambientActive)
                    .frame(width: pillSize, height: pillSize)
                    .background(
                        ambientActive ? activeBg : theme.text.opacity(0.001),
                        in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(BayaanPressScaleStyle())
            .accessibilityLabel(tr("player:a11y.ambient", en: "Ambient sounds", ar: "أصوات محيطة"))
            .accessibilityAddTraits(ambientActive ? .isSelected : [])
            .accessibilityIdentifier("player_ambient_button")

            Spacer(minLength: 0)

            // 6. Follow Along (re-locks if user scrolled away, toggles if locked, opens explainer if unavailable)
            Button {
                guard surahControlsEnabled else { return }
                handleFollowAlongTap()
            } label: {
                BayaanIconView(.locate, size: iconSize, color: theme.text)
                    .opacity(followAvail ? 1.0 : 0.35)
                    .frame(width: pillSize, height: pillSize)
                    .background(
                        followLocked ? activeBg : theme.text.opacity(0.001),
                        in: RoundedRectangle(cornerRadius: buttonRadius, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(BayaanPressScaleStyle())
            .disabled(!surahControlsEnabled)
            .accessibilityLabel(tr("player:a11y.followAlong", en: "Follow along", ar: "المتابعة مع التلاوة"))
            .accessibilityAddTraits(followLocked ? .isSelected : [])
            .accessibilityIdentifier("player_follow_along_button")

            Spacer(minLength: 0)

            // 7. Queue Toggle (forces immersive = false)
            GlassPillButton(size: pillSize, showBorder: false) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showQueueInline.toggle()
                    if showQueueInline {
                        isImmersive = false
                    }
                }
            } content: {
                BayaanIconView(.queue, size: iconSize, color: theme.text, filled: showQueueInline)
            }
            .accessibilityLabel(tr("player:a11y.queue", en: "Queue", ar: "قائمة التشغيل"))
            .accessibilityAddTraits(showQueueInline ? .isSelected : [])
            .accessibilityIdentifier("player_queue_button")

            Spacer(minLength: 0)
        }
        .padding(.vertical, BayaanScale.ms(10))
    }

    private func handleFollowAlongTap() {
        guard supportsSurahControls else { return }
        if !isFollowAlongSupported {
            presentPlayerSheet(.followAlongExplainer)
            return
        }
        if followAlongUserScrolled {
            followAlongUserScrolled = false
            player.followAlongEnabled = true
        } else {
            player.followAlongEnabled.toggle()
        }
    }

    /// The mushaf layout sheet edits the settings the player reads (`PlayerBody.tsx:89`).
    private var openMushafLayoutAction: (() -> Void)? {
        if let onOpenMushafLayout { return onOpenMushafLayout }
        guard let sheetCoordinator else { return nil }
        return { sheetCoordinator.present(.mushafLayout(store: nil)) }
    }

    private var canShareCurrentTrack: Bool {
        guard let track = currentTrack, track.source != .adhkar, track.surah != nil else { return false }
        return track.reciterId?.isEmpty == false && track.rewayahId?.isEmpty == false
    }

    private func shareAction(closingSheet: @escaping () -> Void) -> (() -> Void)? {
        guard canShareCurrentTrack else { return nil }
        return {
            closingSheet()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                presentShareForCurrentTrack()
            }
        }
    }

    private func presentShareForCurrentTrack() {
        guard let track = currentTrack,
              let url = Self.recitationShareURL(
                  for: track,
                  positionMs: player.playbackState.positionMs,
                  engine: engine
              )
        else { return }
        shareActivityURL = url
    }

    /// Nil for adhkar, uploads and anything else that is not a recitation of the catalogue
    /// (`playerOptions.tsx:177`).
    static func recitationShareURL(
        for track: AudioTrack,
        positionMs: UInt64,
        engine: any BayaanEngineProtocol
    ) -> URL? {
        guard track.source != .adhkar,
              let surah = track.surah,
              let reciterId = track.reciterId,
              let rewayatId = track.rewayahId,
              let reciter = try? engine.reciter(id: reciterId),
              !reciter.slug.isEmpty,
              reciter.rewayat.contains(where: { $0.id == rewayatId })
        else { return nil }
        let seconds = positionMs / 1000
        return URL(
            string: engine.shareRecitationUrl(
                reciterSlug: reciter.slug,
                surahNum: surah,
                rewayahId: rewayatId,
                timestampSec: seconds > 0 ? seconds : nil
            )
        )
    }

    private func transitionSheet(to next: ActivePlayerSheet) {
        presentPlayerSheet(next, replaceActive: true)
    }

    // MARK: - Sheet Router

    @ViewBuilder
    private func sheetContent(for sheet: ActivePlayerSheet) -> some View {
        switch sheet {
        case .speed:
            PlaybackSpeedSheet(player: player, engine: engine)
        case .sleepTimer:
            SleepTimerSheet(player: player)
        case .repeatStudio:
            VerseRepeatStudioSheet(
                player: player,
                engine: engine,
                initialSurah: repeatStudioVerses?.start.surah,
                initialFromAyah: repeatStudioVerses?.start.ayah,
                initialToAyah: repeatStudioVerses?.end.ayah
            )
        case .ambient:
            AmbientMixerSheet(
                mixer: player.ambientMixer,
                isMainActivelyPlaying: {
                    player.isActivelyPlaying || player.playbackState.status == .loading
                }
            )
        case .queue:
            QueueSheet(
                player: player,
                onGoToReciter: onGoToReciter.map { cb in
                    { rid in
                        dismissActiveSheet()
                        closePlayer()
                        cb(rid)
                    }
                }
            )
        case .options:
            PlayerOptionsSheet(
                player: player,
                surah: currentSurahMeta,
                payload: playerOptionsPayload,
                initialShowInfo: false,
                onShare: shareAction(closingSheet: { dismissActiveSheet() }),
                onSwitchReciter: {
                    transitionSheet(to: .reciterSwitcher)
                },
                onJumpToVerse: { key in
                    dismissActiveSheet()
                    closePlayer()
                    onJumpToVerse(key)
                }
            )
        case .surahInfo:
            PlayerOptionsSheet(
                player: player,
                surah: currentSurahMeta,
                payload: playerOptionsPayload,
                initialShowInfo: true,
                onShare: shareAction(closingSheet: { dismissActiveSheet() }),
                onSwitchReciter: {
                    transitionSheet(to: .reciterSwitcher)
                },
                onJumpToVerse: { key in
                    dismissActiveSheet()
                    closePlayer()
                    onJumpToVerse(key)
                }
            )
        case .reciterSwitcher:
            if let surahNum = currentTrack?.surah, currentTrack?.source != .adhkar {
                PlayerReciterSwitcherSheet(
                    player: player,
                    engine: engine,
                    surahNumber: surahNum
                )
            }
        case .displayOptions:
            PlayerFlushActionSheet(
                title: tr("player:a11y.displayOptions", en: "Display options", ar: "خيارات العرض")
            ) {
                PlayerDisplayOptionsContent(
                    showTranslation: $showTranslation,
                    showWordByWord: $showWordByWord,
                    arabicFontSize: $arabicFontSize,
                    engine: engine
                )
                .padding(BayaanScale.ms(20))
            }
        case .followAlongExplainer:
            PlayerFollowAlongExplainer(engine: engine) { reciterId in
                dismissActiveSheet()
                closePlayer()
                onGoToReciter?(reciterId)
            }
        }
    }

    private func detents(for sheet: ActivePlayerSheet) -> Set<PresentationDetent> {
        switch sheet {
        case .speed, .sleepTimer, .displayOptions:
            return [.medium]
        case .followAlongExplainer:
            return [.medium, .large]
        case .ambient:
            return [.fraction(0.76)]
        case .options:
            return [.medium, .large]
        case .surahInfo:
            return [.large]
        case .repeatStudio, .queue, .reciterSwitcher:
            return [.medium, .large]
        }
    }

    public static func formatDuration(ms: UInt64) -> String {
        ListeningFormatting.formatDuration(ms: ms, language: .en)
    }
}

// MARK: - Verse Rows

/// The mushaf settings the verse list draws its text with (`QuranView/index.tsx:348`).
struct PlayerTextStyle: Equatable, Sendable {
    var renderer: MushafRenderer = .dkV1
    var weight: MushafTextWeight = .normal
    var tajweed = false
    var allahNames: AllahNameHighlightPalette?
    var differences = false
    /// Nil hides the transliteration line, which spells the Hafs reading only.
    var transliterationSize: CGFloat?
    var wordMeaning = true
    var wordTransliteration = false

    @MainActor
    static func load(
        engine: any BayaanEngineProtocol,
        rewayah: RewayahId,
        tajweedEnabled: Bool
    ) -> PlayerTextStyle {
        let settings = try? engine.getAppSettings()
        var style = PlayerTextStyle()
        style.renderer = .from(script: FullPlayerView.readerScript(settings))
        style.tajweed = tajweedEnabled && rewayah == .hafs
        if let settings {
            switch settings.arabicTextWeight.lowercased() {
            case "bold": style.weight = .bold
            case "medium": style.weight = .medium
            default: style.weight = .normal
            }
            style.allahNames = AllahNameHighlightPalette(rawValue: settings.allahNameHighlightColor.rawValue)
            style.differences = settings.rewayahHighlightsEnabled && rewayah != .hafs && rewayah == settings.rewayah
        }
        let language = engine.currentLanguage()
        let aids = (try? engine.getReadingAidsForLanguage(language))
            ?? engine.defaultReadingAidsForLanguage(language)
        style.wordMeaning = aids.wbwShowTranslation
        style.wordTransliteration = rewayah == .hafs && aids.wbwShowTransliteration
        if rewayah == .hafs && aids.showTransliteration {
            let saved = (try? engine.getPreference(key: MushafReaderStore.transliterationFontSizePrefKey))
                .flatMap { Int($0) }
            style.transliterationSize = MushafReaderStore.actualFontSize(forDisplayLevel: saved ?? 3)
        }
        return style
    }

    /// Width of the stroke the mushaf thickens a heavier weight with (`skiaTextWeight.ts`).
    func strokeWidth(fontSize: CGFloat) -> CGFloat {
        switch weight {
        case .normal: return 0
        case .medium: return max(0.25, fontSize * 0.015)
        case .bold: return max(0.45, fontSize * 0.028)
        }
    }
}

/// Coloured and tinted parts of one DigitalKhatt word, in Unicode scalar offsets of the word.
struct PlayerWordDecoration: Equatable, Sendable {
    var tajweed: [LineTajweedSpanModel] = []
    var allahNames: [AllahNameSpanModel] = []
    var isDifferent = false
}

/// What the rows of one surah and rewayah gain from the reader's settings, by DigitalKhatt word id.
struct PlayerVerseOverlays: Equatable, Sendable {
    var key = ""
    var words: [UInt32: PlayerWordDecoration] = [:]
    var transliterations: [String: String] = [:]
}


struct PlayerVerseMarks: Equatable, Sendable {
    var isBookmarked = false
    var hasNote = false
    var highlight: HighlightColorKind?
}

enum PlayerVerseRows {
    enum Load: Sendable {
        case loading
        case ready(key: String, verses: [PlayerRewayahVerseModel], basmala: String)
        case failed(key: String)

        /// The rows of another surah or rewayah are never shown while `key` loads.
        func current(for key: String) -> Load {
            switch self {
            case .loading: return .loading
            case let .ready(loadedKey, _, _), let .failed(loadedKey):
                return loadedKey == key ? self : .loading
            }
        }
    }

    static func key(surah: UInt16, rewayah: RewayahId) -> String {
        "\(surah)|\(rewayah.rawValue)"
    }

    /// Every rewayah, Hafs included, is drawn from its DigitalKhatt words. The word-by-word
    /// database encodes tanween for another font and has lost letters in 55 words.
    static func load(
        engine: any BayaanEngineProtocol,
        studyService: (any MushafStudyDataSource)?,
        surah: UInt16,
        rewayah: RewayahId
    ) -> Load {
        let key = key(surah: surah, rewayah: rewayah)
        guard let verses = try? engine.playerRewayahSurahVerses(rewayah: rewayah, surah: surah),
              !verses.isEmpty
        else { return .failed(key: key) }
        let basmala = basmalaText(engine: engine, studyService: studyService, surah: surah, rewayah: rewayah)
        return .ready(key: key, verses: verses, basmala: basmala)
    }

    /// The basmala above the surah in the rewayah's own spelling (`BasmalaHeader.tsx:237`),
    /// empty for al-Fatihah and at-Tawbah.
    static func basmalaText(
        engine: any BayaanEngineProtocol,
        studyService: (any MushafStudyDataSource)?,
        surah: UInt16,
        rewayah: RewayahId
    ) -> String {
        guard surah != 1, surah != 9 else { return "" }
        if rewayah != .hafs, let studyService {
            return studyService.getRewayahBasmalaText(rewayah: rewayah, surah: surah)
        }
        return (try? engine.verseArabicText(rewayah: rewayah, verseKey: VerseKey(surah: 1, ayah: 1))) ?? ""
    }

    struct WordSlot: Hashable {
        let verseKey: VerseKey
        let position: UInt16
    }

    /// Meanings (or another word-by-word `field`) by Hafs verse and word position: a rewayah
    /// verse can hold words of several Hafs verses, and positions restart in each of them.
    static func glosses(
        for words: [WbwWord],
        field: KeyPath<WbwWord, String> = \.translation,
        lookup: (VerseKey) -> [WbwWord]
    ) -> [WordSlot: String] {
        var result: [WordSlot: String] = [:]
        for verseKey in Set(words.map(\.verseKey)) {
            for word in lookup(verseKey) {
                result[WordSlot(verseKey: verseKey, position: word.position)] = word[keyPath: field]
            }
        }
        return result
    }

    /// The Hafs verses the notice over a rewayah row's word by word names, which is Hafs data:
    /// nil when the row is exactly one Hafs verse (`verseUnitRows.ts` `wordByWordNotice`).
    static func wordByWordHafsKeys(
        of row: PlayerRewayahVerseModel,
        holders: [VerseKey: [String]]
    ) -> String? {
        let keys = hafsKeys(of: row)
        if keys.count == 1, keys[0].keyString == row.unitKey, (holders[keys[0]]?.count ?? 1) == 1 {
            return nil
        }
        return keys.map(\.keyString).joined(separator: ", ")
    }

    static func hafsKeys(of row: PlayerRewayahVerseModel) -> [VerseKey] {
        let parsed = row.hafsKeys.compactMap { try? VerseKey.parse($0) }
        return parsed.isEmpty ? [row.verseKey] : parsed
    }

    /// A stretch of one row's translation: the Hafs verses the row shows the translation of,
    /// then the note for a Hafs verse the rewayah divides between rows.
    struct TranslationPart: Equatable {
        var keys: [VerseKey] = []
        var dividedKey: VerseKey?
        var dividedBetween: [String] = []
    }

    /// The numbered rows holding words of each Hafs verse, in reading order.
    static func translationHolders(of rows: [PlayerRewayahVerseModel]) -> [VerseKey: [String]] {
        var holders: [VerseKey: [String]] = [:]
        for row in rows where !row.isUnnumberedBasmala {
            for key in hafsKeys(of: row) {
                holders[key, default: []].append(row.unitKey ?? row.rowKey)
            }
        }
        return holders
    }

    /// Rust says which row shows a Hafs verse's translation and which verses are divided;
    /// `holders` names the rows in the note under a divided one.
    static func translationParts(
        of row: PlayerRewayahVerseModel,
        holders: [VerseKey: [String]]
    ) -> [TranslationPart] {
        var parts: [TranslationPart] = []
        var part = TranslationPart()
        for source in row.translationParts {
            guard let key = try? VerseKey.parse(source.hafsKey) else { continue }
            if source.ownedHere {
                part.keys.append(key)
            }
            if source.shared {
                part.dividedKey = key
                part.dividedBetween = holders[key] ?? []
                parts.append(part)
                part = TranslationPart()
            }
        }
        if !part.keys.isEmpty {
            parts.append(part)
        }
        return parts
    }

    static func label(of row: PlayerRewayahVerseModel) -> String {
        row.displayLabel ?? row.unitKey ?? row.verseKey.keyString
    }

    /// Verse actions of the row's own verse; with a word, Word Study at that word of its Hafs verse.
    static func studyPayload(
        for row: PlayerRewayahVerseModel,
        rewayah: RewayahId,
        word: WbwWord? = nil
    ) -> VerseSelectionPayload {
        let hafsKeys = hafsKeys(of: row)
        let label = label(of: row)
        return VerseSelectionPayload(
            verseKey: word?.verseKey ?? hafsKeys[0],
            wordPosition: word?.position,
            rewayah: rewayah,
            unitKeys: [row.unitKey ?? label],
            hafsKeys: hafsKeys,
            rangeLabel: label,
            initialScreen: word == nil ? .hub : .words
        )
    }

    /// Marks by row key (`unitAnnotations.ts`). Stored keys are Hafs anchors: "S:A", or "S:A:W"
    /// for a rewayah verse that starts inside a Hafs verse.
    static func marks(
        for rows: [PlayerRewayahVerseModel],
        annotations: SurahAnnotationsBundleModel,
        rewayah: RewayahId
    ) -> [String: PlayerVerseMarks] {
        var marks: [String: PlayerVerseMarks] = [:]
        let notes = annotations.notes.filter {
            !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        for row in rows where !row.isUnnumberedBasmala {
            var rowMarks = PlayerVerseMarks()
            var bestRank = -1
            rowMarks.isBookmarked = annotations.bookmarks.contains {
                isMarked(row, byAnchor: $0.verseKey, savedIn: $0.rewayahId, shownIn: rewayah)
            }
            rowMarks.hasNote = notes.contains { note in
                let anchors = note.verseKeys.isEmpty ? [note.verseKey] : note.verseKeys
                return anchors.contains {
                    isMarked(row, byAnchor: $0, savedIn: note.rewayahId, shownIn: rewayah)
                }
            }
            for highlight in annotations.highlights
            where isMarked(row, byAnchor: highlight.verseKey, savedIn: highlight.rewayahId, shownIn: rewayah) {
                // The colour saved for this very verse wins over one saved for a Hafs verse it shares.
                let rank: Int
                if highlight.rewayahId == rewayah {
                    rank = highlight.verseKey == row.hafsAnchor ? 3 : 2
                } else {
                    rank = highlight.rewayahId == .hafs ? 1 : 0
                }
                if rank > bestRank {
                    bestRank = rank
                    rowMarks.highlight = highlight.color
                }
            }
            if rowMarks != PlayerVerseMarks() {
                marks[row.rowKey] = rowMarks
            }
        }
        return marks
    }

    /// Reads from Rust; call it off the main thread.
    static func overlays(
        engine: any BayaanEngineProtocol,
        studyService: any MushafStudyDataSource,
        rows: [PlayerRewayahVerseModel],
        surah: UInt16,
        rewayah: RewayahId,
        style: PlayerTextStyle,
        darkMode: Bool
    ) -> PlayerVerseOverlays {
        var result = PlayerVerseOverlays(key: key(surah: surah, rewayah: rewayah))
        if style.transliterationSize != nil {
            for row in rows {
                let text = studyService.getVerseTransliteration(verseKey: row.verseKey)
                if !text.isEmpty { result.transliterations[row.rowKey] = text }
            }
        }
        guard style.tajweed || style.allahNames != nil || style.differences,
              let first = rows.first,
              let last = rows.last,
              let startPage = try? engine.pageForVerse(script: .madani1421, verseKey: first.verseKey),
              let lastPage = try? engine.pageForVerse(
                  script: .madani1421,
                  verseKey: hafsKeys(of: last).last ?? last.verseKey
              )
        else { return result }
        // The last verse can run onto the next page.
        let endPage = max(startPage, min(lastPage + 1, MushafRenderer.totalPagesAllRenderers))

        if style.tajweed || style.allahNames != nil {
            let pages = studyService.getVerseByVersePageRange(
                script: .madani1421,
                rewayah: rewayah,
                startPage: startPage,
                endPage: endPage,
                darkMode: darkMode,
                tajweedEnabled: style.tajweed
            )
            for page in pages {
                for verse in page.verses {
                    addDecorations(of: verse, surah: surah, style: style, to: &result.words)
                }
            }
        }
        if style.differences {
            for page in startPage...endPage {
                let diffs = studyService.getPageRewayahDiffs(script: .madani1421, rewayah: rewayah, page: page)
                let layout = {
                    studyService.loadPageForRenderer(renderer: .dkV2, rewayah: rewayah, page: page)?.layout
                }
                addDifferences(diffs, layout: layout, surah: surah, to: &result.words)
            }
        }
        return result
    }

    static func addDecorations(
        of verse: ReadingVerseProjectionModel,
        surah: UInt16,
        style: PlayerTextStyle,
        to words: inout [UInt32: PlayerWordDecoration]
    ) {
        for word in verse.readingWords where !word.isAyahEnd && word.verseKey.surah == surah {
            var decoration = PlayerWordDecoration()
            if style.tajweed {
                let sliced = TajweedSpanRenderer.sliceTajweedSpans(
                    verse.tajweedSpans,
                    startChar: word.startChar,
                    endChar: word.endChar
                )
                decoration.tajweed = sliced.isEmpty ? word.tajweedSpans : sliced
            }
            if style.allahNames != nil {
                decoration.allahNames = TajweedSpanRenderer.sliceAllahSpans(
                    verse.allahNameSpans,
                    startChar: word.startChar,
                    endChar: word.endChar
                )
            }
            if decoration != PlayerWordDecoration() {
                words[word.wordId] = decoration
            }
        }
    }

    /// "Show differences": whole words tinted, silah letters coloured (`verseOverlays.ts`).
    static func addDifferences(
        _ diffs: PageRewayahDiffsModel,
        layout: () -> PageLayout?,
        surah: UInt16,
        to words: inout [UInt32: PlayerWordDecoration]
    ) {
        for diff in diffs.wordDiffs where diff.verseKey.surah == surah {
            words[diff.wordId, default: PlayerWordDecoration()].isDifferent = true
        }
        guard !diffs.silahSpans.isEmpty, let layout = layout() else { return }
        // Silah offsets count along the page line, its words joined by one space.
        var wordStarts: [UInt32: UInt32] = [:]
        for line in layout.lines {
            var cursor: UInt32 = 0
            for (index, word) in line.words.enumerated() {
                if index > 0 { cursor += 1 }
                wordStarts[word.id] = cursor
                cursor += UInt32(word.text.unicodeScalars.count)
            }
        }
        for span in diffs.silahSpans where span.verseKey.surah == surah {
            guard let start = wordStarts[span.wordId], span.startChar >= start else { continue }
            words[span.wordId, default: PlayerWordDecoration()].tajweed.append(
                LineTajweedSpanModel(
                    ruleKey: TajweedRule.silah.rawValue,
                    colorHex: "#8A4FFF",
                    colorArgb: span.colorArgb,
                    startChar: span.startChar - start,
                    endChar: span.endChar - start
                )
            )
        }
    }

    /// The word decorations moved to their places in the verse's text.
    static func verseDecoration(
        text: String,
        words: [WbwWord],
        decorations: [UInt32: PlayerWordDecoration]
    ) -> (spans: PlayerWordDecoration, differences: [Range<Int>]) {
        var spans = PlayerWordDecoration()
        var differences: [Range<Int>] = []
        guard !decorations.isEmpty else { return (spans, differences) }
        let scalars = Array(text.unicodeScalars)
        var cursor = 0
        for word in words {
            let letters = Array(word.textUthmani.unicodeScalars)
            guard !letters.isEmpty,
                  let start = stride(from: cursor, through: scalars.count - letters.count, by: 1)
                      .first(where: { scalars[$0..<($0 + letters.count)].elementsEqual(letters) })
            else { continue }
            cursor = start + letters.count
            guard let decoration = decorations[word.id] else { continue }
            let offset = UInt32(start)
            spans.tajweed += decoration.tajweed.map {
                LineTajweedSpanModel(
                    ruleKey: $0.ruleKey,
                    colorHex: $0.colorHex,
                    colorArgb: $0.colorArgb,
                    startChar: $0.startChar + offset,
                    endChar: $0.endChar + offset
                )
            }
            spans.allahNames += decoration.allahNames.map {
                AllahNameSpanModel(
                    startByte: 0,
                    endByte: 0,
                    startChar: $0.startChar + offset,
                    endChar: $0.endChar + offset
                )
            }
            if decoration.isDifferent {
                differences.append(start..<cursor)
            }
        }
        return (spans, differences)
    }

    private static func isMarked(
        _ row: PlayerRewayahVerseModel,
        byAnchor anchor: String,
        savedIn savedRewayah: RewayahId,
        shownIn rewayah: RewayahId
    ) -> Bool {
        if rewayah == .hafs { return anchor == row.rowKey }
        let parts = anchor.split(separator: ":")
        guard parts.count >= 2 else { return false }
        let hafsKey = "\(parts[0]):\(parts[1])"
        guard row.hafsKeys.contains(hafsKey) else { return false }
        guard parts.count > 2, savedRewayah != .hafs, let word = UInt16(parts[2]) else { return true }
        return row.words.contains {
            $0.verseKey.keyString == hafsKey
                && (savedRewayah == rewayah ? $0.position == word : $0.position >= word)
        }
    }
}

// MARK: - Surah Header (`SurahDivider.tsx`)

/// The `quran-common.ttf` frame (U+E000) across the rect, drawn 0.85 high as the mushaf does.
private struct PlayerSurahFrameShape: Shape {
    /// The glyph is 804.6875 wide and 100 high at 100 pt.
    static let aspectRatio: CGFloat = 804.6875 / 100

    /// Shapes mirror in right-to-left by default; the glyph is drawn as it is.
    var layoutDirectionBehavior: LayoutDirectionBehavior { .fixed }

    func path(in rect: CGRect) -> Path {
        guard let font = BayaanAssetResolver.shared.ctFont(filename: "quran-common.ttf", size: 100) else {
            return Path()
        }
        var character = BayaanSurahHeaderGlyphs.dividerChar
        var glyph: CGGlyph = 0
        guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1), glyph != 0,
              let outline = CTFontCreatePathForGlyph(font, glyph, nil)
        else { return Path() }
        var advance = CGSize.zero
        CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
        guard advance.width > 1 else { return Path() }
        let scale = rect.width / advance.width
        // Glyph coordinates run upwards from the baseline.
        let baseline = rect.midY + (CTFontGetAscent(font) - CTFontGetDescent(font)) / 2 * scale
        let transform = CGAffineTransform(
            a: scale,
            b: 0,
            c: 0,
            d: -scale * 0.85,
            tx: rect.minX,
            ty: rect.midY + (baseline - rect.midY) * 0.85
        )
        return Path(outline).applying(transform)
    }
}

private struct PlayerSurahDividerView: View {
    let surahNumber: UInt16
    let name: String
    let spokenName: String
    let frameColor: Color
    let nameColor: Color

    var body: some View {
        PlayerSurahFrameShape()
            .fill(frameColor)
            .aspectRatio(PlayerSurahFrameShape.aspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    PlayerSurahNameQCFView(
                        surahNumber: surahNumber,
                        // `NAME_SCALE` of the frame's font size, which is its height.
                        fontSize: geometry.size.width / PlayerSurahFrameShape.aspectRatio * 0.32,
                        color: nameColor,
                        fallbackText: name
                    )
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .padding(.vertical, BayaanScale.vs(4))
            .accessibilityElement()
            .accessibilityLabel(spokenName)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("player_surah_header")
    }
}

// MARK: - Synchronized Full-Player Follow-Along `PlayerQuranView`

/// Follow-along Quran verse list (`QuranView/index.tsx` + `VerseItem.tsx` + `BasmalaHeader.tsx`):
/// - Renders the rewayah's own verses lazily.
/// - Word-level & verse-level active sync via `RtlFlowLayout`.
/// - Tapping or long-pressing an Arabic word opens Word Study (`initialScreen: .words`).
/// - Unnumbered Fatiha Basmala (`1:0` in Medinan/Basran rewayat: Warsh/Qalun/Al-Duri/Al-Susi) omits
///   verse badge & options button, and opens Word Study with `wordStudyOnly: true`.
public struct PlayerQuranView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.playerStudyService) private var studyService
    @Environment(\.playerTranslationFontSize) private var translationFontSize
    @Environment(\.playerVerseTrackingUnavailable) private var isTrackingUnavailable

    public let surahNumber: UInt16
    public let activeAyah: UInt16?
    public let activeVerseKeys: Set<String>
    public let activeUnitKeys: Set<String>
    public let activeWordPosition: UInt16?
    public let isBasmalaActive: Bool
    public let displayedRewayah: RewayahId
    public let followAlongLocked: Bool
    public let showTranslation: Bool
    public let showWordByWord: Bool
    public let arabicFontSize: CGFloat
    public let activeTranslationIds: [String]
    public let tajweedEnabled: Bool
    public let topInset: CGFloat
    public let bottomInset: CGFloat
    public let horizontalPadding: CGFloat?
    public let engine: any BayaanEngineProtocol
    public let onTapVerse: () -> Void
    public let onTapAyahPlay: (UInt16) -> Void
    public let onTapRewayahUnitPlay: ((String, UInt16) -> Void)?
    public let onOpenVerseStudy: ((VerseSelectionPayload) -> Void)?
    public let onUserScrolledManually: (() -> Void)?

    @State private var loadedRows: PlayerVerseRows.Load = .loading
    @State private var loadAttempt = 0
    @State private var marksByRow: [String: PlayerVerseMarks] = [:]
    @State private var translationHolders: [VerseKey: [String]] = [:]
    @State private var bundledTranslationReady: Bool = PlayerBundledTranslationLookup.shared.isLoaded
    @State private var lastVerseLongPressUptimeNs: UInt64 = 0
    @State private var isAtTop = true
    @State private var surahHeaderHeight: CGFloat = 0
    @State private var textStyle = PlayerTextStyle()
    @State private var overlays = PlayerVerseOverlays()
    @State private var settingsRevision = 0

    private struct OverlayRequest: Equatable {
        let rowsKey: String
        let rowCount: Int
        let settingsRevision: Int
        let tajweedEnabled: Bool
        let darkMode: Bool
        let language: LanguageCode
    }

    public init(
        surahNumber: UInt16,
        activeAyah: UInt16?,
        activeVerseKeys: Set<String> = [],
        activeUnitKeys: Set<String> = [],
        activeWordPosition: UInt16? = nil,
        isBasmalaActive: Bool = false,
        displayedRewayah: RewayahId = .hafs,
        followAlongLocked: Bool,
        showTranslation: Bool,
        showWordByWord: Bool = false,
        arabicFontSize: CGFloat = 26,
        activeTranslationIds: [String] = ["saheeh"],
        tajweedEnabled: Bool = false,
        topInset: CGFloat = 132,
        bottomInset: CGFloat = 276,
        horizontalPadding: CGFloat? = nil,
        engine: any BayaanEngineProtocol,
        onTapVerse: @escaping () -> Void,
        onTapAyahPlay: @escaping (UInt16) -> Void,
        onTapRewayahUnitPlay: ((String, UInt16) -> Void)? = nil,
        onOpenVerseStudy: ((VerseSelectionPayload) -> Void)? = nil,
        onUserScrolledManually: (() -> Void)? = nil
    ) {
        self.surahNumber = surahNumber
        self.activeAyah = activeAyah
        self.activeVerseKeys = activeVerseKeys
        self.activeUnitKeys = activeUnitKeys
        self.activeWordPosition = activeWordPosition
        self.isBasmalaActive = isBasmalaActive
        self.displayedRewayah = displayedRewayah
        self.followAlongLocked = followAlongLocked
        self.showTranslation = showTranslation
        self.showWordByWord = showWordByWord
        self.arabicFontSize = arabicFontSize
        self.activeTranslationIds = activeTranslationIds
        self.tajweedEnabled = tajweedEnabled
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.horizontalPadding = horizontalPadding
        self.engine = engine
        self.onTapVerse = onTapVerse
        self.onTapAyahPlay = onTapAyahPlay
        self.onTapRewayahUnitPlay = onTapRewayahUnitPlay
        self.onOpenVerseStudy = onOpenVerseStudy
        self.onUserScrolledManually = onUserScrolledManually
    }

    @MainActor
    private var arabicDigitalKhattFont: Font {
        MushafFontLoader.shared.digitalKhattReadingFont(
            for: textStyle.renderer,
            rewayah: displayedRewayah,
            size: BayaanScale.ms(arabicFontSize)
        )
    }

    @MainActor
    private var basmalaDigitalKhattFont: Font {
        MushafFontLoader.shared.digitalKhattReadingFont(
            for: textStyle.renderer,
            rewayah: displayedRewayah,
            size: BayaanScale.ms(26)
        )
    }

    private var rowsKey: String {
        PlayerVerseRows.key(surah: surahNumber, rewayah: displayedRewayah)
    }

    private var currentRows: [PlayerRewayahVerseModel] {
        guard case let .ready(_, verses, _) = loadedRows.current(for: rowsKey) else { return [] }
        return verses
    }

    private var basmalaScrollId: String { "basmala" }

    private func isRewayahVerseActive(_ verse: PlayerRewayahVerseModel) -> Bool {
        if displayedRewayah != .hafs, !activeUnitKeys.isEmpty, let unitKey = verse.unitKey {
            return activeUnitKeys.contains(unitKey)
        }
        if !verse.hafsKeys.isEmpty && !activeVerseKeys.isDisjoint(with: Set(verse.hafsKeys)) {
            return true
        }
        if let activeAyah, verse.verseKey.ayah == activeAyah && verse.verseKey.surah == surahNumber {
            return true
        }
        return false
    }

    private func activeScrollTargetId() -> String? {
        if isBasmalaActive {
            return basmalaScrollId
        }
        return currentRows.first(where: { !$0.isUnnumberedBasmala && isRewayahVerseActive($0) })?.rowKey
    }

    private func scrollToActiveRowOnceLaidOut(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            // The list has to lay out the new rows before it can scroll to one.
            try? await Task.sleep(for: .milliseconds(50))
            guard let target = activeScrollTargetId() else { return }
            proxy.scrollTo(target, anchor: .center)
        }
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    verseRows
                }
                .padding(.horizontal, horizontalPadding ?? BayaanScale.ms(20))
                .padding(.top, listTopPadding)
                .padding(.bottom, bottomInset)
                .onGeometryChange(for: Bool.self) { geo in
                    geo.frame(in: .scrollView).minY > -1
                } action: { atTop in
                    isAtTop = atTop
                }
            }
            // A new surah starts at its top, not at the offset of the one before.
            .id(rowsKey)
            .modifier(
                PlayerPullDownToClose(isAtTop: isAtTop) {
                    // Nothing to unlock from until a verse is being followed (`index.tsx:723`).
                    guard isBasmalaActive || activeAyah != nil || !activeUnitKeys.isEmpty else { return }
                    onUserScrolledManually?()
                }
            )
            .task {
                if !bundledTranslationReady {
                    await PlayerBundledTranslationLookup.shared.preloadAsync()
                    bundledTranslationReady = true
                }
            }
            .task(id: "\(rowsKey)|\(loadAttempt)") {
                let eng = engine
                let study = studyService
                let rw = displayedRewayah
                let surah = surahNumber
                let loaded = await Task.detached(priority: .userInitiated) {
                    PlayerVerseRows.load(engine: eng, studyService: study, surah: surah, rewayah: rw)
                }.value
                guard !Task.isCancelled else { return }
                loadedRows = loaded
                translationHolders = PlayerVerseRows.translationHolders(of: currentRows)
                reloadMarks()
            }
            .task(id: overlayRequest) {
                await loadOverlays()
            }
            .onChange(of: sheetCoordinator?.activeSheet == nil) { _, isNil in
                if isNil {
                    reloadMarks()
                    settingsRevision &+= 1
                }
            }
            // The player opens, and the queue closes, in the middle of a surah.
            .onChange(of: currentRows.isEmpty) { _, isEmpty in
                guard !isEmpty, followAlongLocked else { return }
                scrollToActiveRowOnceLaidOut(proxy)
            }
            .onChange(of: activeAyah) { _, _ in
                guard followAlongLocked, let target = activeScrollTargetId() else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
            .onChange(of: activeUnitKeys) { _, _ in
                guard followAlongLocked, let target = activeScrollTargetId() else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
            .onChange(of: isBasmalaActive) { _, active in
                guard followAlongLocked, active else { return }
                withAnimation(.easeInOut(duration: 0.30)) {
                    proxy.scrollTo(basmalaScrollId, anchor: .center)
                }
            }
            .onChange(of: followAlongLocked) { _, locked in
                guard locked, let target = activeScrollTargetId() else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
            .accessibilityIdentifier("player_quran_scroll")
        }
    }

    @ViewBuilder
    private var verseRows: some View {
        switch loadedRows.current(for: rowsKey) {
        case .loading:
            loadingView
        case .failed:
            failedView
        case let .ready(_, verses, basmala):
            surahDivider
                .onGeometryChange(for: CGFloat.self) { geo in
                    geo.size.height
                } action: { height in
                    surahHeaderHeight = height
                }
            if !basmala.isEmpty {
                basmalaHeader(basmala)
            }
            if isTrackingUnavailable {
                trackingUnavailableLine
            }
            ForEach(verses) { verse in
                if verse.isUnnumberedBasmala {
                    unnumberedFatihaBasmalaRow(verse)
                        .id(basmalaScrollId)
                } else {
                    rewayahVerseRow(verse: verse, isActive: followAlongLocked && isRewayahVerseActive(verse))
                        .id(verse.rowKey)
                }
            }
        }
    }

    /// The surah header lies within the top inset, behind the floating header, so what follows it
    /// starts at the inset (`effectivePaddingTop`, `QuranView/index.tsx`).
    private var listTopPadding: CGFloat {
        guard case .ready = loadedRows.current(for: rowsKey) else { return topInset }
        return max(0, topInset - surahHeaderHeight)
    }

    private var surahDivider: some View {
        let meta = try? engine.surah(number: surahNumber)
        let name = (language == .ar ? meta?.nameArabic : meta?.name) ?? ""
        let number = BayaanPlayerStudyL10n.tWith(
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: "\(surahNumber)")],
            engine: engine,
            language: language,
            en: "Surah {{number}}",
            ar: "سورة {{number}}"
        )
        return PlayerSurahDividerView(
            surahNumber: surahNumber,
            name: name,
            spokenName: name.isEmpty ? number : "\(number), \(name)",
            frameColor: theme.textSecondary,
            nameColor: theme.text
        )
    }

    private var overlayRequest: OverlayRequest {
        OverlayRequest(
            rowsKey: rowsKey,
            rowCount: currentRows.count,
            settingsRevision: settingsRevision,
            tajweedEnabled: tajweedEnabled,
            darkMode: theme.isDarkMode,
            language: language
        )
    }

    private func loadOverlays() async {
        let style = PlayerTextStyle.load(engine: engine, rewayah: displayedRewayah, tajweedEnabled: tajweedEnabled)
        textStyle = style
        let rows = currentRows
        guard let study = studyService, !rows.isEmpty else { return }
        let eng = engine
        let rewayah = displayedRewayah
        let surah = surahNumber
        let darkMode = theme.isDarkMode
        let loaded = await Task.detached(priority: .userInitiated) {
            PlayerVerseRows.overlays(
                engine: eng,
                studyService: study,
                rows: rows,
                surah: surah,
                rewayah: rewayah,
                style: style,
                darkMode: darkMode
            )
        }.value
        guard !Task.isCancelled else { return }
        overlays = loaded
    }

    private var wordDecorations: [UInt32: PlayerWordDecoration] {
        overlays.key == rowsKey ? overlays.words : [:]
    }

    /// Arabic in the reader's colours and weight. `differences` are scalar ranges of `text`.
    private func arabicText(
        _ text: String,
        spans: PlayerWordDecoration,
        differences: [Range<Int>]
    ) -> PlayerArabicText {
        let divineNameColor = textStyle.allahNames?.color(isDark: theme.isDarkMode)
        let plain = TajweedSpanRenderer.attributedString(
            text: text,
            tajweedSpans: spans.tajweed,
            allahNameSpans: spans.allahNames,
            defaultColor: theme.text,
            isDarkMode: theme.isDarkMode,
            highlightDivineNames: divineNameColor != nil,
            divineNameColor: divineNameColor ?? theme.text
        )
        var tinted = plain
        let scalars = text.unicodeScalars
        for range in differences where range.upperBound <= scalars.count {
            let start = scalars.index(scalars.startIndex, offsetBy: range.lowerBound)
            let end = scalars.index(scalars.startIndex, offsetBy: range.upperBound)
            if let from = AttributedString.Index(start, within: tinted),
               let to = AttributedString.Index(end, within: tinted) {
                tinted[from..<to].backgroundColor = Color(argb: 0x4DFF_6B35)
            }
        }
        return PlayerArabicText(
            text: tinted,
            glyphs: plain,
            strokeWidth: textStyle.strokeWidth(fontSize: BayaanScale.ms(arabicFontSize))
        )
    }

    private func wordText(_ word: WbwWord) -> PlayerArabicText {
        let decoration = wordDecorations[word.id] ?? PlayerWordDecoration()
        let length = word.textUthmani.unicodeScalars.count
        return arabicText(
            word.textUthmani,
            spans: decoration,
            differences: decoration.isDifferent ? [0..<length] : []
        )
    }

    private func verseText(_ verse: PlayerRewayahVerseModel, medallion: String?) -> PlayerArabicText {
        let decoration = PlayerVerseRows.verseDecoration(
            text: verse.arabicText,
            words: verse.words,
            decorations: wordDecorations
        )
        return arabicText(
            medallion.map { "\(verse.arabicText) \($0)" } ?? verse.arabicText,
            spans: decoration.spans,
            differences: decoration.differences
        )
    }

    @ViewBuilder
    private func transliterationLine(_ verse: PlayerRewayahVerseModel) -> some View {
        if let size = textStyle.transliterationSize,
           overlays.key == rowsKey,
           let text = overlays.transliterations[verse.rowKey] {
            Text(text)
                .font(BayaanFont.ui(size: BayaanScale.ms(size), weight: .regular))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
                .padding(.top, BayaanScale.vs(8))
        }
    }

    private func reloadMarks() {
        let rows = currentRows
        guard !rows.isEmpty, let annotations = try? engine.annotationsForSurah(surahNumber) else {
            marksByRow = [:]
            return
        }
        marksByRow = PlayerVerseRows.marks(for: rows, annotations: annotations, rewayah: displayedRewayah)
    }

    private func verseUnitsText(_ key: String, en: String, ar: String) -> String {
        let label = BayaanPlayerStudyL10n.shortRewayah(displayedRewayah, engine: engine, language: language)
        return BayaanPlayerStudyL10n.tWith(
            key,
            params: [TranslationParam(key: "rewayah", value: label)],
            engine: engine,
            language: language,
            en: en,
            ar: ar
        )
    }

    private var loadingView: some View {
        ProgressView()
            .tint(theme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: BayaanScale.vs(240))
            .contentShape(Rectangle())
            .onTapGesture(perform: onTapVerse)
            .accessibilityLabel(
                verseUnitsText(
                    "reader:verseUnits.loading",
                    en: "Loading the {{rewayah}} verses",
                    ar: "جارٍ تحميل آيات رواية {{rewayah}}"
                )
            )
            .accessibilityIdentifier("player_verses_loading")
    }

    private var failedView: some View {
        VStack(spacing: BayaanScale.ms(12)) {
            Text(
                verseUnitsText(
                    "reader:verseUnits.loadFailed",
                    en: "Couldn't load the {{rewayah}} verses.",
                    ar: "تعذّر تحميل آيات رواية {{rewayah}}."
                )
            )
            .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
            .foregroundStyle(theme.textSecondary)
            .multilineTextAlignment(.center)

            Button {
                loadedRows = .loading
                loadAttempt += 1
            } label: {
                Text(
                    BayaanPlayerStudyL10n.t(
                        "common:actions.tryAgain",
                        engine: engine,
                        language: language,
                        en: "Try again",
                        ar: "حاول مجددًا"
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                .foregroundStyle(theme.text)
                .padding(.horizontal, BayaanScale.ms(18))
                .padding(.vertical, BayaanScale.ms(9))
                .background(theme.text.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                verseUnitsText(
                    "reader:verseUnits.retryLabel",
                    en: "Try loading the {{rewayah}} verses again",
                    ar: "أعد محاولة تحميل آيات رواية {{rewayah}}"
                )
            )
            .accessibilityIdentifier("player_verses_retry")
        }
        .frame(maxWidth: .infinity, minHeight: BayaanScale.vs(240))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTapVerse)
    }

    private var trackingUnavailableLine: some View {
        Text(BayaanPlayerStudyL10n.t(
            "reader:playback.trackingUnavailable",
            engine: engine,
            language: language,
            en: "Verse tracking unavailable",
            ar: "تتبّع الآيات غير متاح"
        ))
        .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
        .foregroundStyle(theme.textSecondary)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.bottom, BayaanScale.ms(8))
        .accessibilityIdentifier("player_tracking_unavailable")
    }

    private func basmalaHeader(_ text: String) -> some View {
        Text(text)
            .font(basmalaDigitalKhattFont)
            .foregroundStyle(theme.text)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, BayaanScale.vs(12))
            .padding(.horizontal, BayaanScale.ms(8))
            .background(
                (followAlongLocked && isBasmalaActive) ? theme.text.opacity(0.12) : Color.clear,
                in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
            )
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(theme.text.opacity(0.10))
                    .frame(height: 0.5)
            }
            .id(basmalaScrollId)
            .accessibilityIdentifier("player_basmala_header")
    }

    private func unnumberedFatihaBasmalaRow(_ row: PlayerRewayahVerseModel) -> some View {
        let words = row.words

        return VStack(spacing: 8) {
            if showWordByWord && !words.isEmpty {
                RtlFlowLayout(horizontalSpacing: 6, verticalSpacing: 8) {
                    ForEach(words) { word in
                        wordText(word)
                            .font(arabicDigitalKhattFont)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                openBasmalaWordStudy(word)
                            }
                            .highPriorityGesture(
                                LongPressGesture(minimumDuration: 0.35).onEnded { _ in
                                    triggerMediumHaptic()
                                    openBasmalaWordStudy(word)
                                }
                            )
                            .accessibilityIdentifier("player_basmala_word_\(word.position)")
                    }
                }
                .environment(\.layoutDirection, .rightToLeft)
                .frame(maxWidth: .infinity)
            } else {
                verseText(row, medallion: nil)
                    .font(arabicDigitalKhattFont)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
            }
        }
        .padding(.vertical, BayaanScale.vs(12))
        .padding(.horizontal, BayaanScale.ms(8))
        .background(
            (followAlongLocked && isBasmalaActive) ? theme.text.opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.text.opacity(0.10))
                .frame(height: 0.5)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTapVerse)
    }

    private func rewayahVerseRow(verse: PlayerRewayahVerseModel, isActive: Bool) -> some View {
        let badgeLabel = PlayerVerseRows.label(of: verse)
        let displayAyahNum = verse.rewayahAyah ?? verse.verseKey.ayah
        let parsedHafsKeys = PlayerVerseRows.hafsKeys(of: verse)
        let anchorKey = parsedHafsKeys[0]
        let marks = marksByRow[verse.rowKey] ?? PlayerVerseMarks()
        let glosses = wordByWordTexts(of: verse, field: \.translation, shown: textStyle.wordMeaning)
        let transliterations = wordByWordTexts(
            of: verse,
            field: \.transliteration,
            shown: textStyle.wordTransliteration && displayedRewayah == .hafs
        )
        // Digital Khatt (`DigitalKhattQuranicV1.otf`) renders a single crisp calligraphic ayah medallion via `U+06DD` + Eastern Arabic digits
        let ayahMedallion = "\u{06DD}\(MushafMetadata.toEasternArabicDigits(Int(displayAyahNum)))"

        let playVerseLabel = "\(BayaanPlayerStudyL10n.t("common:actions.play", engine: engine, language: language, en: "Play", ar: "تشغيل")) \(ListeningFormatting.localizeDigits(badgeLabel, language: language))"
        let moreVerseLabel = "\(BayaanPlayerStudyL10n.t("player:a11y.moreOptions", engine: engine, language: language, en: "More options", ar: "خيارات إضافية")) \(ListeningFormatting.localizeDigits(badgeLabel, language: language))"

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: BayaanScale.ms(4)) {
                Button {
                    if let unitKey = verse.unitKey, let onTapRewayahUnitPlay {
                        onTapRewayahUnitPlay(unitKey, anchorKey.ayah)
                    } else {
                        onTapAyahPlay(anchorKey.ayah)
                    }
                } label: {
                    Text(ListeningFormatting.localizeDigits(badgeLabel, language: language))
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .medium, language: language))
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, BayaanScale.ms(5))
                        .padding(.vertical, BayaanScale.ms(3))
                        .background(
                            theme.text.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: BayaanScale.ms(6), style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playVerseLabel)
                .accessibilityIdentifier("player_verse_seek_\(surahNumber)_\(displayAyahNum)")

                if marks.isBookmarked {
                    BayaanExtendedIconView(
                        .featherBookmark,
                        size: BayaanScale.ms(12),
                        color: theme.text.opacity(0.70)
                    )
                }
                if marks.hasNote {
                    BayaanExtendedIconView(
                        .featherFileText,
                        size: BayaanScale.ms(12),
                        color: theme.text.opacity(0.70)
                    )
                }

                Spacer()

                if onOpenVerseStudy != nil {
                    Button {
                        onOpenVerseStudy?(PlayerVerseRows.studyPayload(for: verse, rewayah: displayedRewayah))
                    } label: {
                        BayaanIconView(.moreHorizontal, size: BayaanScale.ms(18), color: theme.text.opacity(0.50))
                            .padding(BayaanScale.ms(4))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(moreVerseLabel)
                    .accessibilityIdentifier("player_verse_actions_\(surahNumber)_\(displayAyahNum)")
                }
            }
            .padding(.bottom, BayaanScale.vs(6))

            // Whole-verse follow-along ONLY — NO word-level karaoke highlight (`VerseItem.tsx`, `VISUAL_SPEC_M2_M3_M4.json:1367`)
            if showWordByWord && !verse.words.isEmpty {
                if displayedRewayah != .hafs {
                    wordByWordNotice(verse)
                }
                RtlFlowLayout(horizontalSpacing: 16, verticalSpacing: 8) {
                    ForEach(verse.words) { word in
                        let slot = PlayerVerseRows.WordSlot(verseKey: word.verseKey, position: word.position)
                        wordCell(word, gloss: glosses[slot] ?? "", transliteration: transliterations[slot] ?? "")
                            .onTapGesture {
                                onOpenVerseStudy?(
                                    PlayerVerseRows.studyPayload(for: verse, rewayah: displayedRewayah, word: word)
                                )
                            }
                            .accessibilityIdentifier("player_word_\(surahNumber)_\(displayAyahNum)_\(word.position)")
                    }

                    Text(ayahMedallion)
                        .font(arabicDigitalKhattFont)
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .rightToLeft)
            } else {
                verseText(verse, medallion: ayahMedallion)
                    .font(arabicDigitalKhattFont)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
            }

            transliterationLine(verse)

            if showTranslation {
                translationBlock(for: verse)
            }
        }
        .padding(.vertical, BayaanScale.vs(12))
        .padding(.horizontal, BayaanScale.ms(8))
        .background(
            isActive ? theme.text.opacity(0.12) : highlightColor(marks.highlight),
            in: RoundedRectangle(cornerRadius: BayaanScale.ms(8), style: .continuous)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.text.opacity(0.10))
                .frame(height: 0.5)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now &- lastVerseLongPressUptimeNs >= 350_000_000 else { return }
            onTapVerse()
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.40).onEnded { _ in
                lastVerseLongPressUptimeNs = DispatchTime.now().uptimeNanoseconds
                triggerMediumHaptic()
                onOpenVerseStudy?(PlayerVerseRows.studyPayload(for: verse, rewayah: displayedRewayah))
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player_verse_row_\(surahNumber)_\(displayAyahNum)")
    }

    private func wordByWordTexts(
        of verse: PlayerRewayahVerseModel,
        field: KeyPath<WbwWord, String>,
        shown: Bool
    ) -> [PlayerVerseRows.WordSlot: String] {
        guard showWordByWord, shown else { return [:] }
        return PlayerVerseRows.glosses(for: verse.words, field: field) {
            PlayerQuranContentCache.shared.wbwForVerse(engine: engine, verseKey: $0, language: language)
        }
    }

    private func wordCell(_ word: WbwWord, gloss: String, transliteration: String) -> some View {
        VStack(spacing: 2) {
            wordText(word)
                .font(arabicDigitalKhattFont)

            if !transliteration.isEmpty {
                wordCaption(transliteration)
            }
            if !gloss.isEmpty {
                wordCaption(gloss)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func wordCaption(_ text: String) -> some View {
        Text(text)
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
            .foregroundStyle(theme.textSecondary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
    }

    private func wordByWordNotice(_ verse: PlayerRewayahVerseModel) -> some View {
        let notice = BayaanPlayerStudyL10n.t(
            "player:verse.wbwHafsNotice",
            engine: engine,
            language: language,
            en: "Word-by-word shown in Hafs",
            ar: "يُعرض كلمة بكلمة وفق رواية حفص"
        )
        let keys = PlayerVerseRows.wordByWordHafsKeys(of: verse, holders: translationHolders)
        return Text(keys.map { "\(notice) · \(ListeningFormatting.localizeDigits($0, language: language))" } ?? notice)
            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .medium, language: language))
            .foregroundStyle(theme.text.opacity(0.8))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.bottom, BayaanScale.vs(4))
            .accessibilityIdentifier("player_wbw_hafs_notice")
    }

    @ViewBuilder
    private func translationBlock(for verse: PlayerRewayahVerseModel) -> some View {
        let parts = PlayerVerseRows.translationParts(of: verse, holders: translationHolders)
        if !parts.isEmpty {
            VStack(alignment: .leading, spacing: BayaanScale.vs(6)) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    translationPartView(part)
                }
            }
            .padding(.top, BayaanScale.vs(8))
        }
    }

    @ViewBuilder
    private func translationPartView(_ part: PlayerVerseRows.TranslationPart) -> some View {
        let records = resolveTranslationRecords(for: part.keys)
        ForEach(Array(records.enumerated()), id: \.offset) { _, record in
            PlayerFormattedTranslationView(record: record, fontSize: BayaanScale.ms(translationFontSize))
        }
        if let key = part.dividedKey {
            Text(sharedTranslationNote(key, rows: part.dividedBetween))
                .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("player_shared_translation_note")
        }
    }

    private func sharedTranslationNote(_ key: VerseKey, rows: [String]) -> String {
        let and = language == .ar ? " و" : " and "
        let comma = language == .ar ? "، " : ", "
        let list = rows.dropLast().joined(separator: comma) + and + (rows.last ?? "")
        return BayaanPlayerStudyL10n.tWith(
            "native:verseUnits.sharedTranslation",
            params: [
                TranslationParam(key: "hafs", value: key.keyString),
                TranslationParam(
                    key: "rewayah",
                    value: BayaanPlayerStudyL10n.shortRewayah(displayedRewayah, engine: engine, language: language)
                ),
                TranslationParam(key: "verses", value: list),
            ],
            engine: engine,
            language: language,
            en: "Translation of all of Hafs {{hafs}}, which {{rewayah}} divides between verses {{verses}}.",
            ar: "ترجمة الآية {{hafs}} برواية حفص كاملةً، وهي في رواية {{rewayah}} مقسومة بين {{verses}}."
        )
    }

    func resolveTranslationRecords(for verseKeys: [VerseKey]) -> [PlayerVerseTranslationRecord] {
        // Trigger reactivity once bundled footnotes finish loading off `@MainActor`.
        _ = bundledTranslationReady
        guard !verseKeys.isEmpty else { return [] }
        let editions: [String] = {
            var seen: Set<String> = []
            var ordered: [String] = []
            for raw in activeTranslationIds {
                let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !id.isEmpty, seen.insert(id).inserted {
                    ordered.append(id)
                }
            }
            return ordered.isEmpty ? ["saheeh"] : ordered
        }()

        var results: [PlayerVerseTranslationRecord] = []
        results.reserveCapacity(editions.count)

        for editionId in editions {
            if editionId == "saheeh" {
                if let record = saheehRecord(for: verseKeys) {
                    results.append(record)
                }
            } else {
                var htmlParts: [String] = []
                var mergedFootnotes: [String: String] = [:]
                var editionName = editionId
                var isRTL = false
                for key in verseKeys {
                    if let fetched = try? engine.fetchVerseTranslations(
                        surah: key.surah,
                        ayah: key.ayah,
                        editionIds: [editionId]
                    ), let entry = fetched.first {
                        let body = entry.rawText.isEmpty ? entry.text : entry.rawText
                        if !body.isEmpty && !htmlParts.contains(body) {
                            htmlParts.append(body)
                        }
                        if !entry.editionName.isEmpty {
                            editionName = entry.editionName
                        }
                        if entry.direction == .rtl {
                            isRTL = true
                        }
                        for (fnKey, fnVal) in entry.footnotes {
                            mergedFootnotes[fnKey] = fnVal
                        }
                    }
                }
                if !htmlParts.isEmpty {
                    results.append(
                        PlayerVerseTranslationRecord(
                            rawHtml: htmlParts.joined(separator: " "),
                            footnotes: mergedFootnotes,
                            editionName: editionName,
                            isRTL: isRTL
                        )
                    )
                }
            }
        }
        // An edition that is not on the device gives no text; RN falls back to Saheeh.
        if results.isEmpty, !editions.contains("saheeh"), let record = saheehRecord(for: verseKeys) {
            results.append(record)
        }
        return results
    }

    private func saheehRecord(for verseKeys: [VerseKey]) -> PlayerVerseTranslationRecord? {
        if verseKeys.count == 1, let only = verseKeys.first {
            return PlayerBundledTranslationLookup.shared.lookup(verseKey: only) {
                engine.translationForVerse(verseKey: only)
            }
        }
        return PlayerBundledTranslationLookup.shared.lookupCombined(verseKeys: verseKeys) {
            var parts: [String] = []
            for hk in verseKeys {
                let text = engine.translationForVerse(verseKey: hk)
                if !text.isEmpty && !parts.contains(text) {
                    parts.append(text)
                }
            }
            return parts.joined(separator: " ")
        }
    }

    private func highlightColor(_ kind: HighlightColorKind?) -> Color {
        guard let kind else { return .clear }
        return BayaanHighlightPalette.resolveCanvasColor(hexOrKey: kind.rawValue, isDark: theme.isDarkMode)
    }

    /// The unnumbered basmala is no verse of its rewayah: only Word Study opens from it.
    private func openBasmalaWordStudy(_ word: WbwWord) {
        onOpenVerseStudy?(
            VerseSelectionPayload(
                verseKey: word.verseKey,
                wordPosition: word.position,
                rewayah: displayedRewayah,
                hafsKeys: [word.verseKey],
                rangeLabel: "1:0",
                initialScreen: .words,
                wordStudyOnly: true
            )
        )
    }

    private func triggerMediumHaptic() {
        #if os(iOS)
        BayaanHaptics.impact(.medium)
        #endif
    }
}

/// SwiftUI text has no stroke: a second copy, offset by the stroke's width, thickens the glyphs.
private struct PlayerArabicText: View {
    let text: AttributedString
    /// The same text without backgrounds, so a tint is not painted twice.
    let glyphs: AttributedString
    let strokeWidth: CGFloat

    var body: some View {
        if strokeWidth > 0 {
            Text(text)
                .offset(x: -strokeWidth / 2)
                .overlay {
                    Text(glyphs)
                        .offset(x: strokeWidth / 2)
                        .accessibilityHidden(true)
                }
        } else {
            Text(text)
        }
    }
}

// MARK: - Follow Along Explainer (`FollowAlongSheet.tsx`)

/// Every reciter with verse timings; a tap opens the reciter's page.
private struct PlayerFollowAlongExplainer: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let engine: any BayaanEngineProtocol
    let onSelect: (String) -> Void

    @State private var reciters: [CatalogReciter] = []

    var body: some View {
        PlayerFlushActionSheet(
            title: tr("sheets:followAlong.title", en: "Follow Along", ar: "المتابعة مع التلاوة"),
            usesScrollFallback: false
        ) {
            VStack(spacing: 0) {
                Text(
                    tr(
                        "sheets:followAlong.description",
                        en: "Verse-by-verse playback is not supported by the current reciter. Try one of these reciters instead:",
                        ar: "القارئ الحالي لا يدعم التشغيل آيةً بآية. جرّب أحد هؤلاء القرّاء بدلًا منه:"
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .regular, language: language))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, BayaanScale.ms(20))
                .padding(.vertical, BayaanScale.ms(16))
                .accessibilityIdentifier("follow_along_description")

                reciterList
                    // Shrinks to the room a landscape phone leaves, so every row stays reachable.
                    .frame(minHeight: 0, idealHeight: listHeight, maxHeight: listHeight)
                    .padding(.bottom, BayaanScale.ms(20))
            }
        }
        .onAppear {
            reciters = BayaanFollowAlongSheetView.supportedReciters(engine: engine, language: language)
        }
    }

    private var listHeight: CGFloat {
        // `ReciterItemRowView` is an `ms(50)` portrait with `ms(8)` above and below it.
        min(CGFloat(reciters.count) * BayaanScale.ms(66), BayaanScale.ms(400))
    }

    private var reciterList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(reciters) { reciter in
                    Button {
                        onSelect(reciter.id)
                    } label: {
                        ReciterItemRowView(
                            reciter: reciter,
                            engine: engine,
                            accessibilityIdPrefix: "follow_along_reciter"
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: engine, language: language, en: en, ar: ar)
    }
}

// MARK: - Adhkar / Non-Surah Now-Playing View

internal struct PlayerAdhkarNowPlayingView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let track: AudioTrack
    let engine: (any BayaanEngineProtocol)?
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var onTapBackground: (() -> Void)? = nil

    var body: some View {
        let title = BayaanPlayerStudyL10n.localizedTrackTitle(track, engine: engine, language: language)
        let artist = BayaanPlayerStudyL10n.localizedTrackArtist(track, engine: engine, language: language)
        let subtitle: String = {
            if !track.subtitle.isEmpty && track.subtitle != track.title && track.subtitle != track.artist {
                return track.subtitle
            }
            if track.source == .adhkar {
                return BayaanPlayerStudyL10n.t("common:terms.adhkar", engine: engine, language: language, en: "Adhkar", ar: "الأذكار")
            }
            return ""
        }()

        VStack(spacing: BayaanScale.ms(16)) {
            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .fill(theme.text.opacity(0.06))
                    .frame(width: BayaanScale.ms(88), height: BayaanScale.ms(88))
                Image(systemName: track.source == .adhkar ? "hands.sparkles" : "waveform")
                    .font(.system(size: BayaanScale.ms(34), weight: .regular))
                    .foregroundStyle(theme.readableAccent())
            }

            VStack(spacing: BayaanScale.ms(6)) {
                Text(title)
                    .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }

                if !artist.isEmpty && artist != title && artist != subtitle {
                    Text(artist)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary.opacity(0.80))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, BayaanScale.ms(28))

            Spacer(minLength: 0)
        }
        .padding(.top, topInset)
        .padding(.bottom, bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            onTapBackground?()
        }
        .accessibilityIdentifier("player_adhkar_now_playing")
    }
}

// MARK: - Untagged Upload Placeholder (`UploadPlaceholder.tsx`)

public struct PlayerUploadPlaceholderView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    public let track: AudioTrack
    public let engine: (any BayaanEngineProtocol)?
    public let onEditDetails: (() -> Void)?

    public init(
        track: AudioTrack,
        engine: (any BayaanEngineProtocol)? = nil,
        onEditDetails: (() -> Void)? = nil
    ) {
        self.track = track
        self.engine = engine
        self.onEditDetails = onEditDetails
    }

    public var body: some View {
        VStack(spacing: 16) {
            BayaanIconView(.microphone, size: 48, color: theme.textSecondary)
            Text(
                BayaanPlayerStudyL10n.t(
                    "player:uploadPlaceholder.hint",
                    engine: engine,
                    language: language,
                    en: "Tag this recitation to see surah text and details",
                    ar: "صنّف هذه التلاوة لعرض نص السورة وتفاصيلها"
                )
            )
            .font(BayaanFont.ui(size: 13.5, weight: .medium, language: language))
            .foregroundStyle(theme.textSecondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            if let onEditDetails {
                Button {
                    onEditDetails()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14, weight: .semibold))
                        Text(
                            BayaanPlayerStudyL10n.t(
                                "player:uploadPlaceholder.editDetails",
                                engine: engine,
                                language: language,
                                en: "Edit Details",
                                ar: "تعديل التفاصيل"
                            )
                        )
                        .font(BayaanFont.ui(size: 13.5, weight: .semibold, language: language))
                    }
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(theme.groupedCardColor, in: Capsule())
                }
                .buttonStyle(BayaanPressScaleStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("player_upload_placeholder")
    }
}

// MARK: - Display Options Content (`Aa` Popover / Sheet)

public struct PlayerDisplayOptionsContent: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    @Binding public var showTranslation: Bool
    @Binding public var showWordByWord: Bool
    @Binding public var arabicFontSize: CGFloat
    public let engine: (any BayaanEngineProtocol)?

    public init(
        showTranslation: Binding<Bool>,
        showWordByWord: Binding<Bool>,
        arabicFontSize: Binding<CGFloat>,
        engine: (any BayaanEngineProtocol)? = nil
    ) {
        self._showTranslation = showTranslation
        self._showWordByWord = showWordByWord
        self._arabicFontSize = arabicFontSize
        self.engine = engine
    }

    public var body: some View {
        let sizeValue = ListeningFormatting.localizeDigits("\(Int(arabicFontSize.rounded()))", language: language)
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: $showTranslation) {
                Text(
                    BayaanPlayerStudyL10n.t(
                        "sheets:adhkarLayout.showTranslation",
                        engine: engine,
                        language: language,
                        en: "Show Translation",
                        ar: "إظهار الترجمة"
                    )
                )
                .font(BayaanFont.ui(size: 14.5, weight: .semibold, language: language))
                .foregroundStyle(theme.text)
            }
            .tint(theme.readableAccent())
            .accessibilityIdentifier("display_option_translation_toggle")

            Toggle(isOn: $showWordByWord) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        BayaanPlayerStudyL10n.t(
                            "settings:mushafSettings.wordByWord",
                            engine: engine,
                            language: language,
                            en: "Word by Word",
                            ar: "كلمة بكلمة"
                        )
                    )
                    .font(BayaanFont.ui(size: 14.5, weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    Text(
                        BayaanPlayerStudyL10n.t(
                            "sheets:wordView.tapWord",
                            engine: engine,
                            language: language,
                            en: "Tap a word to study it",
                            ar: "اضغط على كلمة لدراستها"
                        )
                    )
                    .font(BayaanFont.ui(size: 11.5, weight: .regular, language: language))
                    .foregroundStyle(theme.textSecondary)
                }
            }
            .tint(theme.readableAccent())
            .accessibilityIdentifier("display_option_wbw_toggle")

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(
                        BayaanPlayerStudyL10n.t(
                            "settings:mushafSettings.arabicFontSize",
                            engine: engine,
                            language: language,
                            en: "Arabic Font Size",
                            ar: "حجم الخط العربي"
                        )
                    )
                    .font(BayaanFont.ui(size: 14.5, weight: .semibold, language: language))
                    .foregroundStyle(theme.text)
                    Spacer()
                    Text(sizeValue)
                        .font(BayaanFont.ui(size: 13, weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                        .monospacedDigit()
                }
                Slider(
                    value: $arabicFontSize,
                    in: FullPlayerView.DisplayOptionsSnapshot.arabicFontSizeRange,
                    step: 1.3
                )
                    .tint(theme.readableAccent())
                    .accessibilityIdentifier("display_option_font_size_slider")
            }
        }
        .onChange(of: showTranslation) { _, _ in persistOptionsIfEngineAvailable() }
        .onChange(of: showWordByWord) { _, _ in persistOptionsIfEngineAvailable() }
        .onChange(of: arabicFontSize) { _, _ in persistOptionsIfEngineAvailable() }
    }

    private func persistOptionsIfEngineAvailable() {
        guard let engine else { return }
        FullPlayerView.savePersistedDisplayOptions(
            FullPlayerView.DisplayOptionsSnapshot(
                showTranslation: showTranslation,
                showWordByWord: showWordByWord,
                arabicFontSize: arabicFontSize
            ),
            to: engine
        )
    }
}

// MARK: - Reciter & Rewayah Switcher Sheet

public struct PlayerReciterSwitcherSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.playerSheetDismissAction) private var sheetDismissAction

    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let surahNumber: UInt16

    private struct StreamRowItem: Identifiable {
        let id: String
        let reciter: CatalogReciter
        let stream: CatalogRewayatStream
        let displayName: String
        let subtitle: String
    }

    @State private var query: String = ""
    @State private var cachedSurahMeta: SurahMeta?
    @State private var cachedItems: [StreamRowItem] = []

    public init(player: BayaanAudioPlayer, engine: any BayaanEngineProtocol, surahNumber: UInt16) {
        self.player = player
        self.engine = engine
        self.surahNumber = surahNumber
    }

    @MainActor
    private func closeSheet() {
        if let sheetDismissAction {
            sheetDismissAction()
        } else {
            dismiss()
        }
    }

    @MainActor
    private func refreshCachedSurahMeta() {
        cachedSurahMeta = try? engine.surah(number: surahNumber)
    }

    private func localizedStreamSubtitle(_ stream: CatalogRewayatStream) -> String {
        let fallbackName = stream.displayName.isEmpty ? stream.rawName : stream.displayName
        let rewayahLabel = M5Formatting.localizedRewayahName(
            slug: stream.slug,
            fallback: fallbackName,
            engine: engine,
            language: language
        )
        let styleLabel = stream.rawStyle.isEmpty
            ? M5Formatting.localizedRecitationStyle(stream.style, engine: engine, language: language)
            : M5Formatting.localizedRecitationStyleRaw(stream.rawStyle, engine: engine, language: language)
        if rewayahLabel.isEmpty { return styleLabel }
        if styleLabel.isEmpty { return rewayahLabel }
        return "\(rewayahLabel) · \(styleLabel)"
    }

    /// Searched as the other reciter pickers are: `searchReciters` does not fold Arabic letters.
    @MainActor
    static func reciters(matching query: String, engine: any BayaanEngineProtocol) -> [CatalogReciter] {
        let all = (try? engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )) ?? []
        return BayaanCustomReciterPickerSheetView.reciters(in: all, matching: query, engine: engine)
    }

    @MainActor
    private func refreshCachedReciters() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let reciters = Self.reciters(matching: trimmed, engine: engine)

        let activeRecId = player.playbackState.currentTrack?.reciterId
        let activeRewId = player.playbackState.currentTrack?.rewayahId

        var rows: [StreamRowItem] = []
        rows.reserveCapacity(reciters.count)
        for reciter in reciters {
            let displayName = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
            let eligibleStreams = reciter.rewayat.filter { stream in
                stream.surahList.isEmpty
                    || stream.surahTotal >= 114
                    || stream.surahList.contains(surahNumber)
            }
            for stream in eligibleStreams {
                rows.append(
                    StreamRowItem(
                        id: "\(reciter.id)|\(stream.id)",
                        reciter: reciter,
                        stream: stream,
                        displayName: displayName,
                        subtitle: localizedStreamSubtitle(stream)
                    )
                )
            }
        }

        // Pin active reciter+rewayah at top when not searching so the user immediately sees their current selection.
        if trimmed.isEmpty, let activeRecId {
            rows.sort { lhs, rhs in
                let lhsActive = lhs.reciter.id == activeRecId && (activeRewId == nil || lhs.stream.id == activeRewId)
                let rhsActive = rhs.reciter.id == activeRecId && (activeRewId == nil || rhs.stream.id == activeRewId)
                if lhsActive != rhsActive { return lhsActive }
                return false
            }
        }
        cachedItems = rows
    }

    @MainActor
    private func selectStream(_ reciter: CatalogReciter, _ stream: CatalogRewayatStream) {
        #if os(iOS)
        BayaanHaptics.impact(.light)
        #endif
        let allSurahs = engine.surahs()
        let availableIds = Set(stream.surahList)
        let queuedSurahs = availableIds.isEmpty
            ? allSurahs
            : allSurahs.filter { availableIds.contains($0.id) }
        let tracks: [AudioTrack] = queuedSurahs.compactMap { s in
            let padded = String(format: "%03d", s.id)
            let cleanBase = stream.serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let urlStr = (try? engine.buildSurahAudioUrlFromServer(
                serverUrl: stream.serverUrl,
                rewayatId: stream.id,
                surah: s.id
            )) ?? "\(cleanBase)/\(padded).mp3"
            let localizedArtist = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
            let localizedTitle = M5Formatting.surahDisplayName(s, language: language)
            return AudioTrack(
                id: "\(reciter.id)-\(stream.id)-\(s.id)",
                source: .main,
                title: localizedTitle,
                subtitle: stream.displayName,
                artist: localizedArtist,
                artworkUrl: reciter.imageUrl,
                url: urlStr,
                durationMs: UInt64(s.versesCount) * 8_000,
                surah: s.id,
                ayah: 1,
                reciterId: reciter.id,
                rewayahId: stream.id
            )
        }
        let rewayahName = stream.displayName.isEmpty ? stream.rawName : stream.displayName
        if !tracks.isEmpty {
            let startIdx = tracks.firstIndex(where: { $0.surah == surahNumber }) ?? 0
            player.playPlaylist(tracks: tracks, startIndex: UInt32(startIdx), autoPlay: true)
            player.loadLiveTimestamps(
                rewayahId: stream.id,
                surah: tracks[startIdx].surah ?? surahNumber,
                reciterRewayahName: rewayahName
            )
        } else if let surahMeta = cachedSurahMeta {
            player.playSurah(
                surahMeta,
                reciterId: reciter.id,
                reciterName: M5Formatting.reciterDisplayName(reciter, engine: engine, language: language),
                rewayahId: stream.id,
                audioBaseUrl: stream.serverUrl,
                rewayahSubtitle: rewayahName
            )
        }
        closeSheet()
    }

    public var body: some View {
        let surahMeta = cachedSurahMeta
        let activeReciterId = player.playbackState.currentTrack?.reciterId
        let activeRewayahId = player.playbackState.currentTrack?.rewayahId
        let sheetTitle = BayaanPlayerStudyL10n.t(
            "reader:playerBar.changeReciterButton",
            engine: engine,
            language: language,
            en: "Change Reciter",
            ar: "تغيير القارئ"
        )
        let sheetSubtitle: String? = surahMeta.map {
            language == .ar ? $0.nameArabic : "\($0.name) · \($0.nameArabic)"
        }
        let searchPlaceholder = BayaanPlayerStudyL10n.t(
            "sheets:reciterPicker.searchPlaceholder",
            engine: engine,
            language: language,
            en: "Search reciters...",
            ar: "ابحث عن قارئ…"
        )
        let clearLabel = BayaanPlayerStudyL10n.t(
            "common:actions.clear",
            engine: engine,
            language: language,
            en: "Clear",
            ar: "مسح"
        )
        let emptyLabel = BayaanPlayerStudyL10n.t(
            "sheets:reciterPicker.empty",
            engine: engine,
            language: language,
            en: "No reciters found",
            ar: "لم يُعثر على قرّاء"
        )

        PlayerFlushActionSheet(
            title: sheetTitle,
            subtitle: sheetSubtitle,
            fixedHeightFraction: 0.85,
            usesScrollFallback: false
        ) {
            VStack(spacing: BayaanScale.ms(8)) {
                // Search bar matching `ReciterPickerSheet.tsx:160-174`
                HStack(spacing: BayaanScale.ms(8)) {
                    BayaanIconView(.search, size: BayaanScale.ms(16), color: theme.textSecondary)
                    TextField(searchPlaceholder, text: $query)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .regular, language: language))
                        .foregroundStyle(theme.text)
                        .autocorrectionDisabled(true)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .accessibilityIdentifier("reciter_switcher_search")
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: BayaanScale.ms(15)))
                                .foregroundStyle(theme.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(clearLabel)
                    }
                }
                .padding(.horizontal, BayaanScale.ms(12))
                .padding(.vertical, BayaanScale.ms(10))
                .background(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .fill(theme.text.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                        .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
                )
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.top, BayaanScale.ms(10))

                ScrollView(showsIndicators: false) {
                    if cachedItems.isEmpty {
                        Text(emptyLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(40))
                    } else {
                        LazyVStack(spacing: BayaanScale.ms(6)) {
                            ForEach(cachedItems) { item in
                                let isSelected = activeReciterId == item.reciter.id
                                    && (activeRewayahId == nil || activeRewayahId == item.stream.id)
                                Button {
                                    selectStream(item.reciter, item.stream)
                                } label: {
                                    HStack(spacing: BayaanScale.ms(12)) {
                                        ReciterAvatarView(
                                            name: item.reciter.name,
                                            imageUrl: item.reciter.imageUrl,
                                            size: BayaanScale.ms(46)
                                        )

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.displayName)
                                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                                .foregroundStyle(theme.text)
                                                .lineLimit(1)
                                            if !item.subtitle.isEmpty {
                                                Text(item.subtitle)
                                                    .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                                    .foregroundStyle(theme.textSecondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                        ZStack {
                                            Circle()
                                                .fill(isSelected ? theme.text.opacity(0.06) : Color.clear)
                                                .frame(width: BayaanScale.ms(26), height: BayaanScale.ms(26))
                                                .overlay(
                                                    Circle()
                                                        .strokeBorder(theme.text.opacity(0.12), lineWidth: 1.5)
                                                )
                                            if isSelected {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: BayaanScale.ms(12), weight: .bold))
                                                    .foregroundStyle(theme.text)
                                            }
                                        }
                                    }
                                    .padding(.vertical, BayaanScale.ms(6))
                                    .padding(.horizontal, BayaanScale.ms(14))
                                    .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("reciter_switcher_stream_\(item.reciter.id)_\(item.stream.id)")
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.top, BayaanScale.ms(4))
                        .padding(.bottom, BayaanScale.ms(24))
                    }
                }
            }
        }
        .onAppear {
            refreshCachedSurahMeta()
            refreshCachedReciters()
        }
        .onChange(of: surahNumber) { _, _ in
            refreshCachedSurahMeta()
            refreshCachedReciters()
        }
        .onChange(of: query) { _, _ in
            refreshCachedReciters()
        }
        .onChange(of: language) { _, _ in
            refreshCachedSurahMeta()
            refreshCachedReciters()
        }
    }
}

// MARK: - Player Options Menu Sheet (`•••` & "Learn About Surah" Info Panel)

public struct PlayerOptionsSheet: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.playerSheetDismissAction) private var sheetDismissAction

    public let player: BayaanAudioPlayer
    public let surah: SurahMeta?
    public let payload: PlayerOptionsPayload?
    public let onShare: (() -> Void)?
    public let onSwitchReciter: (() -> Void)?
    public let onJumpToVerse: (VerseKey) -> Void

    @State private var showSurahInfo: Bool

    private var localizationEngine: (any BayaanEngineProtocol)? {
        payload?.engine ?? player.ambientMixer.localizationEngine
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        BayaanPlayerStudyL10n.t(key, engine: localizationEngine, language: language, en: en, ar: ar)
    }

    @MainActor
    private func closeSheet() {
        if let sheetDismissAction {
            sheetDismissAction()
        } else {
            dismiss()
        }
    }

    public init(
        player: BayaanAudioPlayer,
        surah: SurahMeta? = nil,
        payload: PlayerOptionsPayload? = nil,
        initialShowInfo: Bool = false,
        onShare: (() -> Void)? = nil,
        onSwitchReciter: (() -> Void)? = nil,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.player = player
        self.surah = surah
        self.payload = payload
        self._showSurahInfo = State(initialValue: initialShowInfo)
        self.onShare = onShare
        self.onSwitchReciter = onSwitchReciter
        self.onJumpToVerse = onJumpToVerse
    }

    public var body: some View {
        let track = player.playbackState.currentTrack
        let isLoved = track.map { player.isTrackLoved($0.id) } ?? false
        let isUpload = payload?.isUserUpload ?? false
        let isAdhkar = track?.source == .adhkar
        let isDownloaded = payload?.isDownloaded ?? false
        let isDownloading = payload?.isDownloading ?? false
        let downloadProgress = payload?.downloadProgress ?? 0
        let sheetTitle: String = {
            if showSurahInfo {
                if let surah {
                    let surahLabel = M5Formatting.surahDisplayName(surah, language: language)
                    return BayaanPlayerStudyL10n.tWith(
                        "sheets:options.aboutSurah",
                        params: [TranslationParam(key: "surah", value: surahLabel)],
                        engine: localizationEngine,
                        language: language,
                        en: "About {{surah}}",
                        ar: "عن سورة {{surah}}"
                    )
                }
                return tr("sheets:options.learnAboutSurah", en: "Learn About Surah", ar: "تعرّف على السورة")
            }
            if let track {
                return BayaanPlayerStudyL10n.localizedTrackTitle(track, engine: localizationEngine, language: language)
            }
            return tr("player:a11y.moreOptions", en: "More options", ar: "خيارات إضافية")
        }()
        let sheetSubtitle: String? = {
            if showSurahInfo {
                guard let surah else { return nil }
                if language == .ar {
                    let rev = surah.revelationPlace == .makkah
                        ? tr("common:revelation.Makkah", en: "Meccan", ar: "مكية")
                        : tr("common:revelation.Madinah", en: "Medinan", ar: "مدنية")
                    let versesText = BayaanPlayerStudyL10n.tPlural(
                        "home:surahItem.verses",
                        count: Int(surah.versesCount),
                        engine: localizationEngine,
                        language: .ar,
                        enOne: "{{count}} verse",
                        enOther: "{{count}} verses",
                        arOne: "آية واحدة",
                        arTwo: "آيتان",
                        arFew: "{{count}} آيات",
                        arMany: "{{count}} آية",
                        arOther: "{{count}} آية"
                    )
                    return "\(rev) · \(versesText)"
                }
                return surah.translatedNameEnglish
            }
            return track.map {
                BayaanPlayerStudyL10n.localizedTrackArtist($0, engine: localizationEngine, language: language)
            }
        }()
        // A payload without the action has no reciter page, so the switcher does not stand in for it.
        let effectiveGoToReciter: (() -> Void)? = if isAdhkar {
            nil
        } else if let payload {
            payload.onGoToReciter
        } else if surah != nil {
            onSwitchReciter
        } else {
            nil
        }

        PlayerFlushActionSheet(
            title: sheetTitle,
            subtitle: sheetSubtitle,
            fixedHeightFraction: showSurahInfo ? 0.85 : nil,
            usesScrollFallback: true
        ) {
            if showSurahInfo, let surah {
                surahInfoBody(surah)
            } else {
                VStack(spacing: 0) {
                    // Grouped option card matching `PlayerOptionsSheet.tsx` & `VISUAL_SPEC_M2_M3_M4.json:1617-1623`
                    VStack(spacing: 0) {
                        if isUpload, let onEdit = payload?.onEditDetails {
                            optionRow(
                                title: tr("sheets:options.editDetails", en: "Edit Details", ar: "تعديل التفاصيل"),
                                identifier: "player_option_edit_details",
                                showDivider: true
                            ) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: BayaanScale.ms(16), weight: .medium))
                                    .foregroundStyle(theme.text)
                            } action: {
                                closeSheet()
                                onEdit()
                            }
                        } else if !isUpload && !isAdhkar {
                            let pct = ListeningFormatting.localizeDigits("\(Int((downloadProgress * 100).rounded()))", language: language)
                            let dlLabel: String = isDownloading
                                ? BayaanPlayerStudyL10n.tWith(
                                    "sheets:options.downloading",
                                    params: [TranslationParam(key: "percent", value: pct)],
                                    engine: localizationEngine,
                                    language: language,
                                    en: "Downloading {{percent}}%",
                                    ar: "جارٍ التنزيل {{percent}}٪"
                                )
                                : (isDownloaded
                                    ? tr("sheets:options.downloaded", en: "Downloaded", ar: "تم التنزيل")
                                    : tr("common:actions.download", en: "Download", ar: "تنزيل"))
                            optionRow(
                                title: dlLabel,
                                identifier: "player_option_download",
                                showDivider: true
                            ) {
                                if isDownloading {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(theme.text)
                                } else if isDownloaded {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: BayaanScale.ms(17), weight: .semibold))
                                        .foregroundStyle(theme.text)
                                } else {
                                    Image(systemName: "arrow.down")
                                        .font(.system(size: BayaanScale.ms(17), weight: .medium))
                                        .foregroundStyle(theme.text)
                                }
                            } action: {
                                guard !isDownloaded && !isDownloading else { return }
                                payload?.onDownload?()
                                closeSheet()
                            }
                        }

                        if surah != nil, track?.reciterId?.isEmpty == false {
                            optionRow(
                                title: tr("sheets:options.addToCollection", en: "Add to Collection", ar: "إضافة إلى مكتبتي"),
                                identifier: "player_option_add_to_collection",
                                showDivider: true
                            ) {
                                Image(systemName: "plus.circle")
                                    .font(.system(size: BayaanScale.ms(18), weight: .regular))
                                    .foregroundStyle(theme.text)
                            } action: {
                                payload?.onAddToCollection?()
                                closeSheet()
                            }
                        }

                        optionRow(
                            title: isLoved
                                ? tr("sheets:options.removeFromLoved", en: "Remove from Loved", ar: "إزالة من المحبّبة")
                                : tr("sheets:options.addToLoved", en: "Add to Loved", ar: "إضافة إلى المحبّبة"),
                            identifier: "player_option_love",
                            showDivider: (onShare != nil || effectiveGoToReciter != nil || surah != nil)
                        ) {
                            BayaanIconView(
                                .heart,
                                size: BayaanScale.ms(18),
                                color: isLoved ? theme.error : theme.text,
                                filled: isLoved
                            )
                        } action: {
                            player.toggleLoveCurrentTrack()
                            closeSheet()
                        }

                        if let onShare {
                            optionRow(
                                title: tr("common:actions.share", en: "Share", ar: "مشاركة"),
                                identifier: "player_option_share",
                                showDivider: (effectiveGoToReciter != nil || surah != nil)
                            ) {
                                BayaanIconView(.share, size: BayaanScale.ms(18), color: theme.text)
                            } action: {
                                onShare()
                            }
                        }

                        if let onGoToReciter = effectiveGoToReciter {
                            optionRow(
                                title: tr("sheets:options.goToReciter", en: "Go to Reciter", ar: "الانتقال إلى القارئ"),
                                identifier: "player_option_go_to_reciter",
                                showDivider: surah != nil
                            ) {
                                Image(systemName: "person")
                                    .font(.system(size: BayaanScale.ms(18), weight: .regular))
                                    .foregroundStyle(theme.text)
                            } action: {
                                closeSheet()
                                onGoToReciter()
                            }
                        }

                        if surah != nil {
                            optionRow(
                                title: tr("sheets:options.learnAboutSurah", en: "Learn About Surah", ar: "تعرّف على السورة"),
                                identifier: "player_option_surah_info",
                                showDivider: false
                            ) {
                                FeatherInfoIcon(size: BayaanScale.ms(18), color: theme.text)
                            } action: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showSurahInfo = true
                                }
                            }
                        }
                    }
                    .background(
                        theme.text.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                            .stroke(theme.text.opacity(0.06), lineWidth: 1)
                            .allowsHitTesting(false)
                    )
                    .padding(.horizontal, BayaanScale.ms(16))
                }
                .padding(.top, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(28))
            }
        }
    }

    private func optionRow<Icon: View>(
        title: String,
        identifier: String,
        showDivider: Bool,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: BayaanScale.ms(10)) {
                    icon()
                        .frame(width: BayaanScale.ms(22), height: BayaanScale.ms(22))
                    Text(title)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                    Spacer()
                }
                .padding(.vertical, BayaanScale.ms(11))
                .padding(.horizontal, BayaanScale.ms(14))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier)

            if showDivider {
                Rectangle()
                    .fill(theme.text.opacity(0.06))
                    .frame(height: 1)
                    .padding(.horizontal, BayaanScale.ms(14))
            }
        }
    }

    private func surahInfoBody(_ surah: SurahMeta) -> some View {
        let versesValue = ListeningFormatting.localizeDigits("\(surah.versesCount)", language: language)
        let revelationValue = surah.revelationPlace == .makkah
            ? tr("common:revelation.Makkah", en: "Meccan", ar: "مكية")
            : tr("common:revelation.Madinah", en: "Medinan", ar: "مدنية")
        let numberValue = ListeningFormatting.localizeDigits("\(surah.id)", language: language)

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    statPill(
                        title: tr("home:hero.verses", en: "Verses", ar: "آيات"),
                        value: versesValue
                    )
                    statPill(
                        title: tr("home:surahItem.columnRevelation", en: "Revelation", ar: "النزول"),
                        value: revelationValue
                    )
                    statPill(
                        title: tr("home:hero.number", en: "Number", ar: "الرقم"),
                        value: numberValue
                    )
                }

                SurahInfoArticleView(surah: surah)
                    .padding(16)
                    .background(theme.groupedCardColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("player_surah_info_article")

                Button {
                    closeSheet()
                    onJumpToVerse(VerseKey(surah: surah.id, ayah: 1))
                } label: {
                    Text(tr("sheets:whichAyah.openMushaf", en: "Open in mushaf", ar: "افتح في المصحف"))
                        .font(BayaanFont.ui(size: 15, weight: .bold, language: language))
                        .foregroundStyle(theme.background)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(theme.text, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(BayaanPressScaleStyle())
                .accessibilityIdentifier("player_surah_info_read_button")
            }
            .padding(20)
        }
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(BayaanFont.ui(size: 15, weight: .bold, language: language))
                .foregroundStyle(theme.text)
            Text(title)
                .font(BayaanFont.ui(size: 11.5, weight: .medium, language: language))
                .foregroundStyle(theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(theme.text.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

#if os(iOS)
private struct PlayerActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif

/// Expands `FullPlayerView` to full window bounds when presented as a `.sheet` on iPad
/// so `TabletPlayerLayout` (`>= 768pt` / `>= 900pt`) receives the true iPad window size
/// instead of iPadOS's compact 580pt default form sheet.
private struct BayaanFullPlayerSheetSizingModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom == .pad {
            content.presentationSizing(BayaanFullPlayerSheetSizing())
        } else {
            content
        }
        #else
        if #available(macOS 15.0, *) {
            content.presentationSizing(BayaanFullPlayerSheetSizing())
        } else {
            content
        }
        #endif
    }
}

@available(iOS 18.0, macOS 15.0, *)
private struct BayaanFullPlayerSheetSizing: PresentationSizing {
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize.infinity
    }
}

/// Legacy compatibility wrapper preserving `FullPlayerSheetView(player:onJumpToVerse:)`.
public struct FullPlayerSheetView: View {
    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let startWithQueue: Bool
    public let onJumpToVerse: (VerseKey) -> Void

    public init(
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        startWithQueue: Bool = false,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.player = player
        self.engine = engine
        self.startWithQueue = startWithQueue
        self.onJumpToVerse = onJumpToVerse
    }

    public var body: some View {
        FullPlayerView(
            player: player,
            engine: engine,
            startWithQueue: startWithQueue,
            onJumpToVerse: onJumpToVerse
        )
    }
}

/// Isolated leaf scrubber view driven directly by `player.timeClock` via `CALayer` + `UILabel`
/// on iOS so 5.5 Hz playback updates never invalidate `FullPlayerView` menus or transport rows.
private struct PhoneLiveScrubberView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language

    let player: BayaanAudioPlayer

    var body: some View {
        // The native scrubber reports its own height, which grows with the text size.
        let labelSize = BayaanScale.ms(12)
        #if os(iOS)
        BayaanNativeScrubberRepresentable(
            player: player,
            primaryColor: UIColor(theme.text),
            secondaryColor: UIColor(theme.textSecondary),
            language: language,
            labelsOnTop: true,
            labelFontSize: labelSize
        )
        #else
        BayaanFallbackScrubberView(player: player, labelsOnTop: true, labelFontSize: labelSize)
        #endif
    }
}
