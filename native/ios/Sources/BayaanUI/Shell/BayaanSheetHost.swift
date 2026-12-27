import BayaanCoreModels
import Observation
import SwiftUI

// MARK: - Canonical 32 Registered Sheet IDs (`sheets.tsx` & Rust `shellRegisteredSheets`)

/// Exact 32 canonical sheet wire IDs registered in `develop-ref/components/sheets/sheets.tsx`
/// and validated by Wave 2 Rust `engine.shellRegisteredSheets()` / `engine.shellClassifySheetId(_:)`.
public enum BayaanRegisteredSheetId: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case surahOptions = "surah-options"
    case rewayatInfo = "rewayat-info"
    case favoriteReciters = "favorite-reciters"
    case selectReciter = "select-reciter"
    case selectPlaylist = "select-playlist"
    case createPlaylist = "create-playlist"
    case playlistContext = "playlist-context"
    case playerOptions = "player-options"
    case playbackSpeed = "playback-speed"
    case sleepTimer = "sleep-timer"
    case mushafLayout = "mushaf-layout"
    case adhkarLayout = "adhkar-layout"
    case adhkarCopyOptions = "adhkar-copy-options"
    case organizeRecitation = "organize-recitation"
    case downloadOptions = "download-options"
    case uploadOptions = "upload-options"
    case addToCollection = "add-to-collection"
    case ambientSounds = "ambient-sounds"
    case collectionOptions = "collection-options"
    case verseActions = "verse-actions"
    case verseNote = "verse-note"
    case mushafPlayerOptions = "mushaf-player-options"
    case mushafReciterPicker = "mushaf-reciter-picker"
    case mushafRepeatOptions = "mushaf-repeat-options"
    case followAlong = "follow-along"
    case recitationIntro = "recitation-intro"
    case whichAyah = "which-ayah"
    case recitationSummary = "recitation-summary"
    case recitationPractice = "recitation-practice"
    case recitationMistake = "recitation-mistake"
    case homeCardOptions = "home-card-options"
    case adhkarSessionOptions = "adhkar-session-options"

    public var id: String { rawValue }
}

// MARK: - Typed Payloads for All 32 Registered Sheets

/// Strongly typed root-sheet presentation request covering all 32 registered sheets.
@MainActor
public enum BayaanRegisteredSheetRequest {
    // 1. surah-options
    case surahOptions(model: OptionsMenuModel, surahInfo: SurahMeta? = nil, showInfoInitially: Bool = false)
    // 2. rewayat-info
    case rewayatInfo(rewayat: [CatalogRewayatStream], selectedId: String?, onSelect: ((String) -> Void)? = nil)
    // 3. favorite-reciters
    case favoriteReciters
    // 4. select-reciter
    case selectReciter(
        surahNumber: UInt16,
        customReciters: [CatalogReciter]? = nil,
        selectedReciterId: String? = nil,
        onSelectReciter: ((CatalogReciter) -> Void)? = nil,
        showChoiceMenu: Bool = false,
        /// Picks a reciter for this one surah. Without it the sheet is the player's Change Reciter list.
        browseForSurah: Bool = false
    )
    // 5. select-playlist
    case selectPlaylist(track: PlaylistTrackItem)
    // 6. create-playlist
    case createPlaylist(
        isEditMode: Bool = false,
        initialName: String = "",
        initialColorHex: String = "#1B7A5E",
        onSave: (_ name: String, _ colorHex: String) -> Void
    )
    // 7. playlist-context
    case playlistContext(model: OptionsMenuModel)
    // 8. player-options
    case playerOptions(
        surah: SurahMeta? = nil,
        payload: PlayerOptionsPayload? = nil,
        initialShowInfo: Bool = false,
        onShare: (() -> Void)? = nil,
        onSwitchReciter: (() -> Void)? = nil,
        onJumpToVerse: ((VerseKey) -> Void)? = nil
    )
    // 9. playback-speed
    case playbackSpeed
    // 10. sleep-timer
    case sleepTimer
    // 11. mushaf-layout
    case mushafLayout(
        store: MushafReaderStore? = nil,
        hifzController: IosRecitationController? = nil,
        onOpenRecitationModels: (() -> Void)? = nil,
        onSyncThemeMode: ((BayaanThemeMode) -> Void)? = nil,
        onSyncReadingTheme: ((BayaanReadingTheme) -> Void)? = nil
    )
    // 12. adhkar-layout
    case adhkarLayout(settings: AdhkarLayoutSettingsStore? = nil)
    // 13. adhkar-copy-options
    case adhkarCopyOptions(dhikr: DhikrItem, onCopied: (() -> Void)? = nil)
    // 14. organize-recitation
    case organizeRecitation(
        upload: UserAudioUpload,
        onSaved: (() -> Void)? = nil,
        onDeleted: (() -> Void)? = nil
    )
    // 15. download-options
    case downloadOptions(model: OptionsMenuModel)
    // 16. upload-options
    case uploadOptions(model: OptionsMenuModel)
    // 17. add-to-collection
    case addToCollection(
        onUploadRecitation: () -> Void,
        onCreatePlaylist: () -> Void,
        onAddFavoriteReciter: () -> Void
    )
    // 18. ambient-sounds
    case ambientSounds(
        mixer: AmbientSoundsMixer? = nil,
        isMainActivelyPlaying: (() -> Bool)? = nil
    )
    // 19. collection-options
    case collectionOptions(payload: CollectionOptionsPayload)
    // 20. verse-actions (also handles retired "word-detail" via initialScreen: .words)
    case verseActions(
        verseKey: VerseKey,
        tappedWordPosition: UInt16? = nil,
        pageNumber: UInt16? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        themeSpec: MushafReadingThemeSpec? = nil,
        selectedTranslationIds: [String] = [BayaanTranslationDefaults.editionId],
        tajweedEnabled: Bool = true,
        rewayah: RewayahId = .hafs,
        mushafScript: MushafScript? = nil,
        initialScreen: VerseActionsInitialScreen? = nil,
        wordStudyOnly: Bool = false,
        unitKeys: [String] = [],
        hafsKeys: [VerseKey] = [],
        rangeLabel: String? = nil,
        onJumpToVerse: ((VerseKey) -> Void)? = nil,
        onPlaySelection: ((_ start: VerseKey, _ end: VerseKey?) -> Void)? = nil,
        onRepeatVerse: ((VerseKey) -> Void)? = nil,
        onRepeatRange: ((_ start: VerseKey, _ end: VerseKey) -> Void)? = nil,
        onToggleTranslationEdition: ((String) -> Void)? = nil,
        onReorderTranslationEdition: ((Int, Int) -> Void)? = nil,
        onShareVerseCard: ((VerseKey) -> Void)? = nil,
        onTranslationsChanged: (([String]) -> Void)? = nil,
        onOpenVerseWords: ((VerseKey, [UInt32]) -> Void)? = nil
    )
    // 21. verse-note
    case verseNote(
        note: MultiVerseNoteModel,
        onSave: (String) -> Void,
        onDelete: (() -> Void)? = nil
    )
    // 22. mushaf-player-options
    case mushafPlayerOptions(store: MushafReaderStore? = nil)
    // 23. mushaf-reciter-picker
    case mushafReciterPicker(
        surahNumber: UInt16 = 1,
        selectedRewayatId: String? = nil,
        onSelectReciter: ((CatalogReciter, CatalogRewayatStream) -> Void)? = nil
    )
    // 24. mushaf-repeat-options
    case mushafRepeatOptions(
        surahNumber: UInt16? = nil,
        fromAyah: UInt16? = nil,
        toAyah: UInt16? = nil
    )
    // 25. follow-along
    case followAlong
    // 26. recitation-intro
    case recitationIntro(
        controller: IosRecitationController,
        onConfirmDownloadAndStart: () -> Void,
        onNotNow: (() -> Void)? = nil
    )
    // 27. which-ayah
    case whichAyah(
        controller: IosRecitationController,
        studyService: (any MushafStudyDataSource)? = nil,
        isHafsMushaf: Bool = true,
        onOpenInMushaf: (_ verseKey: VerseKey, _ playFromHere: Bool) -> Void
    )
    // 28. recitation-summary
    case recitationSummary(
        controller: IosRecitationController,
        initialSummary: RecitationSummaryPayload? = nil,
        initialTab: RecitationSummarySheetView.SectionTab = .currentTake,
        onShowVerse: (VerseKey) -> Void,
        onRetryTarget: (PracticeTargetModel) -> Void
    )
    // 29. recitation-practice
    case recitationPractice(
        controller: IosRecitationController,
        target: PracticeTargetModel,
        studyService: (any MushafStudyDataSource)? = nil,
        autoStart: Bool = true
    )
    // 30. recitation-mistake
    case recitationMistake(
        mark: RecitationMistakeSelection,
        controller: IosRecitationController? = nil,
        studyService: (any MushafStudyDataSource)? = nil,
        onListenToAyah: (VerseKey) -> Void,
        onDismissMark: ((RecitationMistakeSelection) -> Void)? = nil
    )
    // 31. home-card-options
    case homeCardOptions(
        request: HomeCardOptionsRequest,
        onAction: (HomeCardActionIdModel) -> Void
    )
    // 32. adhkar-session-options
    case adhkarSessionOptions(
        session: AdhkarPlaybackSessionModel,
        onStopSession: () -> Void
    )

    public var sheetId: BayaanRegisteredSheetId {
        switch self {
        case .surahOptions: return .surahOptions
        case .rewayatInfo: return .rewayatInfo
        case .favoriteReciters: return .favoriteReciters
        case .selectReciter: return .selectReciter
        case .selectPlaylist: return .selectPlaylist
        case .createPlaylist: return .createPlaylist
        case .playlistContext: return .playlistContext
        case .playerOptions: return .playerOptions
        case .playbackSpeed: return .playbackSpeed
        case .sleepTimer: return .sleepTimer
        case .mushafLayout: return .mushafLayout
        case .adhkarLayout: return .adhkarLayout
        case .adhkarCopyOptions: return .adhkarCopyOptions
        case .organizeRecitation: return .organizeRecitation
        case .downloadOptions: return .downloadOptions
        case .uploadOptions: return .uploadOptions
        case .addToCollection: return .addToCollection
        case .ambientSounds: return .ambientSounds
        case .collectionOptions: return .collectionOptions
        case .verseActions: return .verseActions
        case .verseNote: return .verseNote
        case .mushafPlayerOptions: return .mushafPlayerOptions
        case .mushafReciterPicker: return .mushafReciterPicker
        case .mushafRepeatOptions: return .mushafRepeatOptions
        case .followAlong: return .followAlong
        case .recitationIntro: return .recitationIntro
        case .whichAyah: return .whichAyah
        case .recitationSummary: return .recitationSummary
        case .recitationPractice: return .recitationPractice
        case .recitationMistake: return .recitationMistake
        case .homeCardOptions: return .homeCardOptions
        case .adhkarSessionOptions: return .adhkarSessionOptions
        }
    }

    public var id: String { sheetId.rawValue }
}

// MARK: - Enveloped Active Sheet Item (Unique Presentation Token)

@MainActor
public struct BayaanPresentedSheetItem: @MainActor Identifiable {
    public let id: UUID
    public let request: BayaanRegisteredSheetRequest
    public let onDismiss: (@MainActor () -> Void)?

    public init(
        id: UUID = UUID(),
        request: BayaanRegisteredSheetRequest,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        self.id = id
        self.request = request
        self.onDismiss = onDismiss
    }

    public var sheetId: BayaanRegisteredSheetId { request.sheetId }
}

// MARK: - Single-Host Serialized Sheet Coordinator (Zero Double-Presentation Collisions)

/// Root-level sheet coordinator hosting all 32 canonical sheets in `BayaanRootView`
/// (and modal child hosts such as `MushafReaderView` presented inside `.fullScreenCover`).
///
/// Matches `react-native-actions-sheet`'s `SheetProvider` contract while preventing UIKit
/// double-presentation collisions by serializing concurrent requests through a single active
/// presentation slot plus a FIFO pending queue drained cleanly after `onDismiss`.
@MainActor
@Observable
public final class BayaanSheetCoordinator {
    public let engine: any BayaanEngineProtocol
    public private(set) var activeSheet: BayaanPresentedSheetItem?
    /// Active child sheet coordinator mounted inside a `.fullScreenCover` (e.g. Mushaf)
    /// so global `Escape`, `hasActiveSheet`, and serialized dismissal cover modal presentations.
    public weak var activeChildCoordinator: BayaanSheetCoordinator?
    private var pendingQueue: [BayaanPresentedSheetItem] = []
    private var lastDismissedItem: BayaanPresentedSheetItem?
    private var isDismissingActiveSheet: Bool = false
    private var pendingDrainTask: Task<Void, Never>?
    /// Tracks an inline/flush overlay (such as iPhone `FullPlayerView`'s flush bottom sheet)
    /// so global `Escape`, `hasActiveSheet`, and `activeSheetId` remain unified across idioms (`[M9-M6]`).
    private var activeInlineOverlay: (sheetId: BayaanRegisteredSheetId, dismiss: @MainActor () -> Void)?

    /// Rust-sourced canonical registry of all 32 registered sheets.
    public var registeredSpecs: [RegisteredSheetSpecModel] {
        engine.shellRegisteredSheets()
    }

    public var hasActiveSheet: Bool {
        activeSheet != nil || activeInlineOverlay != nil || (activeChildCoordinator?.hasActiveSheet ?? false)
    }

    public var activeSheetId: BayaanRegisteredSheetId? {
        activeChildCoordinator?.activeSheetId ?? activeInlineOverlay?.sheetId ?? activeSheet?.sheetId
    }

    public var pendingCount: Int {
        pendingQueue.count + (activeChildCoordinator?.pendingCount ?? 0)
    }

    public init(engine: any BayaanEngineProtocol) {
        self.engine = engine
    }

    /// Registers an inline/flush sheet overlay (used by iPhone `FullPlayerView` flush overlays)
    /// so global `Escape` and `hasActiveSheet` coordinate with it cleanly.
    public func registerInlineOverlay(
        sheetId: BayaanRegisteredSheetId,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        activeInlineOverlay = (sheetId: sheetId, dismiss: onDismiss)
    }

    /// Clears a previously registered inline/flush overlay.
    public func clearInlineOverlay(sheetId: BayaanRegisteredSheetId? = nil) {
        if let sheetId, activeInlineOverlay?.sheetId != sheetId {
            return
        }
        activeInlineOverlay = nil
    }

    /// Delegates wire-ID classification directly to Wave 2 Rust (`registered` / `retired` / `unknown`).
    public func classify(wireId: String) -> SheetClassificationModel {
        engine.shellClassifySheetId(wireId)
    }

    /// Presents a sheet immediately if none is open or dismissing, or enqueues it behind the active
    /// or dismissing sheet so UIKit never drops or deadlocks concurrent modal presentations.
    public func present(
        _ request: BayaanRegisteredSheetRequest,
        replaceActive: Bool = false,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        let item = BayaanPresentedSheetItem(request: request, onDismiss: onDismiss)
        if activeSheet != nil {
            if replaceActive {
                pendingQueue.insert(item, at: 0)
                dismissActive()
            } else {
                pendingQueue.append(item)
            }
            return
        }

        if isDismissingActiveSheet || pendingDrainTask != nil {
            if replaceActive {
                pendingQueue.insert(item, at: 0)
            } else {
                pendingQueue.append(item)
            }
            return
        }

        activate(item)
    }

    /// Replaces the currently active sheet (or jumps to the front of the queue if a dismissal is
    /// already in progress) without double-dismissing.
    public func replaceActive(
        with request: BayaanRegisteredSheetRequest,
        onDismiss: (@MainActor () -> Void)? = nil
    ) {
        present(request, replaceActive: true, onDismiss: onDismiss)
    }

    /// Dismisses the currently presented sheet. Any queued sheet presents automatically on dismiss.
    public func dismissActive() {
        guard let closing = activeSheet else { return }
        lastDismissedItem = closing
        isDismissingActiveSheet = true
        pendingDrainTask?.cancel()
        pendingDrainTask = nil
        if closing.sheetId == .verseActions {
            BayaanKeyCommandRegistry.shared.setVerseActionsSuppression(active: false)
            BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        }
        activeSheet = nil
    }

    /// Dismisses the active sheet and cancels/drops any pending or scheduled queued sheets.
    public func dismissAll() {
        activeChildCoordinator?.dismissAll()
        if let inline = activeInlineOverlay {
            activeInlineOverlay = nil
            inline.dismiss()
        }
        pendingDrainTask?.cancel()
        pendingDrainTask = nil
        pendingQueue.removeAll()
        dismissActive()
    }

    /// Used by global `Escape` keyboard handler (`AppKeyCommands` Layer 1).
    @discardableResult
    public func dismissTopSheet() -> Bool {
        if let child = activeChildCoordinator, child.dismissTopSheet() {
            return true
        }
        if let inline = activeInlineOverlay {
            activeInlineOverlay = nil
            inline.dismiss()
            return true
        }
        guard activeSheet != nil else { return false }
        dismissActive()
        return true
    }

    /// Called by SwiftUI `.sheet(item:onDismiss:)` after the UIKit transition finishes.
    public func handleSheetDidDismiss() {
        if lastDismissedItem?.sheetId == .verseActions {
            BayaanKeyCommandRegistry.shared.setVerseActionsSuppression(active: false)
            BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        }
        let dismissedCallback = lastDismissedItem?.onDismiss
        lastDismissedItem = nil

        // Keep `isDismissingActiveSheet = true` while running `onDismiss` so any synchronous
        // `present(...)` invoked inside the callback enqueues cleanly instead of colliding with UIKit.
        isDismissingActiveSheet = true
        dismissedCallback?()
        isDismissingActiveSheet = false

        schedulePendingDrainIfNeeded()
    }

    private func schedulePendingDrainIfNeeded() {
        guard activeSheet == nil, !isDismissingActiveSheet, !pendingQueue.isEmpty else { return }
        pendingDrainTask?.cancel()
        pendingDrainTask = Task { @MainActor [weak self] in
            // Let UIKit complete its dismissal transaction cleanly before presenting the next sheet.
            // Keep the next item in `pendingQueue` (peek, not pop) until activation so concurrent
            // `present(...)` calls never drop it and `dismissAll()` cancels cleanly with zero ghost sheets.
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled, let self else { return }
            self.pendingDrainTask = nil
            guard self.activeSheet == nil,
                  !self.isDismissingActiveSheet,
                  !self.pendingQueue.isEmpty
            else { return }
            let next = self.pendingQueue.removeFirst()
            self.activate(next)
        }
    }

    private func activate(_ item: BayaanPresentedSheetItem) {
        // Layer 5 (`VerseActionsSheet`) & Layer 6 (`WordStudyContent`) keyboard layers are
        // managed directly inside `VerseActionsSheetView` and `WordStudyContentView` so dynamic
        // in-sheet navigation (Hub -> Word Study -> Books tab) stays reactive (`[M9-M1]`).
        activeSheet = item
    }
}

// MARK: - Environment Registration

private struct BayaanSheetCoordinatorKey: EnvironmentKey {
    static let defaultValue: BayaanSheetCoordinator? = nil
}

public extension EnvironmentValues {
    var bayaanSheetCoordinator: BayaanSheetCoordinator? {
        get { self[BayaanSheetCoordinatorKey.self] }
        set { self[BayaanSheetCoordinatorKey.self] = newValue }
    }
}

// MARK: - Root Sheet Host View Modifier

/// Attaches the single root `.sheet` host for all 32 registered sheets.
public struct BayaanRootSheetHostModifier: ViewModifier {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanPalette) private var palette
    @Environment(\.bayaanSystemColorScheme) private var systemColorScheme
    @Environment(\.bayaanLanguage) private var language
    @Bindable public var coordinator: BayaanSheetCoordinator
    public let engine: any BayaanEngineProtocol
    public let player: BayaanAudioPlayer
    @Bindable public var collectionStore: UserCollectionStore
    public let downloadExecutor: BayaanDownloadExecutor?
    public let settingsStore: AppSettingsStore?
    public let onNavigateToReciter: (String) -> Void
    public let onJumpToVerse: (VerseKey) -> Void
    public let onOpenMushafStore: () -> MushafReaderStore
    public let onSyncThemeMode: (BayaanThemeMode) -> Void
    public let networkMonitor: NetworkStatusMonitor?

    public init(
        coordinator: BayaanSheetCoordinator,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        settingsStore: AppSettingsStore? = nil,
        onNavigateToReciter: @escaping (String) -> Void,
        onJumpToVerse: @escaping (VerseKey) -> Void,
        onOpenMushafStore: @escaping () -> MushafReaderStore,
        onSyncThemeMode: @escaping (BayaanThemeMode) -> Void,
        networkMonitor: NetworkStatusMonitor? = nil
    ) {
        self.coordinator = coordinator
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.downloadExecutor = downloadExecutor
        self.settingsStore = settingsStore
        self.onNavigateToReciter = onNavigateToReciter
        self.onJumpToVerse = onJumpToVerse
        self.onOpenMushafStore = onOpenMushafStore
        self.onSyncThemeMode = onSyncThemeMode
        self.networkMonitor = networkMonitor
    }

    public func body(content: Content) -> some View {
        content
            .environment(\.bayaanSheetCoordinator, coordinator)
            .sheet(
                item: Binding(
                    get: { coordinator.activeSheet },
                    set: { next in
                        if next == nil {
                            coordinator.dismissActive()
                        }
                    }
                ),
                onDismiss: {
                    coordinator.handleSheetDidDismiss()
                }
            ) { presented in
                sheetContent(for: presented.request)
                    .unlessExperiment("bare") {
                        $0.overlay(alignment: .top) {
                            if let networkMonitor {
                                NetworkStatusToastOverlayView(monitor: networkMonitor, language: language)
                                    .padding(.top, 8)
                                    .padding(.horizontal, 16)
                            }
                        }
                    }
                    .environment(\.bayaanTheme, theme)
                    .environment(\.bayaanPalette, palette)
                    .environment(\.bayaanSystemColorScheme, systemColorScheme)
                    .environment(\.bayaanLanguage, language)
                    .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
                    .environment(\.bayaanSheetCoordinator, coordinator)
                    .unlessExperiment("bare") {
                        $0.preferredColorScheme(theme.isDarkMode ? .dark : .light)
                            .tint(theme.readableAccent())
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("bayaan_sheet_\(presented.sheetId.rawValue)")
            }
    }

    /// Notices of the screen below stay under a sheet; RN shows its toasts above sheets.
    private var sheetNotices: some View {
        PlayerNoticesOverlayHost(player: player, engine: engine)
            .padding(.horizontal, BayaanLayoutMetrics.playerCardHorizontalMargin)
            .padding(.top, 10)
    }

    private func browseRecitersSheet(
        surahNumber: UInt16,
        downloadExecutor: BayaanDownloadExecutor
    ) -> some View {
        let closeTitle = BayaanSheetHostL10n.t(
            engine,
            "common:actions.close",
            language: language,
            en: "Close",
            ar: "إغلاق"
        )
        return NavigationStack {
            BrowseAllRecitersView(
                engine: engine,
                player: player,
                collectionStore: collectionStore,
                downloadExecutor: downloadExecutor,
                surahId: surahNumber
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(closeTitle) {
                        coordinator.dismissActive()
                    }
                    .accessibilityIdentifier("browse_reciters_close")
                }
            }
        }
    }

    @ViewBuilder
    private func sheetContent(for request: BayaanRegisteredSheetRequest) -> some View {
        switch request {
        case let .surahOptions(model, surahInfo, showInfoInitially):
            if showInfoInitially, let surahInfo {
                CollectionSurahInfoSheetView(surah: surahInfo, onOpenInMushaf: onJumpToVerse)
            } else {
                OptionsActionSheetView(model: model)
            }

        case let .rewayatInfo(rewayat, selectedId, onSelect):
            BayaanRewayatInfoSheetView(
                rewayat: rewayat,
                selectedId: selectedId,
                engine: engine,
                onSelect: onSelect
            )

        case .favoriteReciters:
            FavoriteRecitersPickerSheet(engine: engine, collectionStore: collectionStore)

        case let .selectReciter(surahNumber, customReciters, selectedReciterId, onSelectReciter, showChoiceMenu, browseForSurah):
            if let onSelectReciter {
                BayaanCustomReciterPickerSheetView(
                    engine: engine,
                    customReciters: customReciters,
                    selectedReciterId: selectedReciterId,
                    onSelect: onSelectReciter
                )
            } else if showChoiceMenu {
                BayaanSelectReciterChoiceSheetView(
                    surahNumber: surahNumber,
                    player: player,
                    engine: engine,
                    settingsStore: settingsStore,
                    onBrowseAllReciters: {
                        coordinator.replaceActive(
                            with: .selectReciter(surahNumber: surahNumber, browseForSurah: true)
                        )
                    }
                )
            } else if browseForSurah, let downloadExecutor {
                browseRecitersSheet(surahNumber: surahNumber, downloadExecutor: downloadExecutor)
                    .overlay(alignment: .top) { sheetNotices }
            } else {
                PlayerReciterSwitcherSheet(player: player, engine: engine, surahNumber: surahNumber)
                    .overlay(alignment: .top) { sheetNotices }
            }

        case let .selectPlaylist(track):
            SelectPlaylistSheetView(engine: engine, collectionStore: collectionStore, track: track)

        case let .createPlaylist(isEditMode, initialName, initialColorHex, onSave):
            CreatePlaylistSheetView(
                isEditMode: isEditMode,
                initialName: initialName,
                initialColorHex: initialColorHex,
                onSave: onSave
            )

        case let .playlistContext(model):
            OptionsActionSheetView(model: model)

        case let .playerOptions(surah, payload, initialShowInfo, onShare, onSwitchReciter, onJumpToVerseOverride):
            PlayerOptionsSheet(
                player: player,
                surah: surah,
                payload: payload,
                initialShowInfo: initialShowInfo,
                onShare: onShare,
                onSwitchReciter: onSwitchReciter,
                onJumpToVerse: onJumpToVerseOverride ?? onJumpToVerse
            )

        case .playbackSpeed:
            PlaybackSpeedSheet(player: player, engine: engine)

        case .sleepTimer:
            SleepTimerSheet(player: player)

        case let .mushafLayout(store, hifzController, onOpenRecitationModels, onSyncOverride, onSyncReadingTheme):
            if let store {
                MushafSettingsSheetView(
                    store: store,
                    hifzController: hifzController,
                    onOpenRecitationModels: onOpenRecitationModels,
                    onSyncThemeMode: onSyncOverride ?? onSyncThemeMode,
                    onSyncReadingTheme: onSyncReadingTheme
                )
            } else {
                LazyMushafLayoutSheetHost(
                    makeStore: onOpenMushafStore,
                    hifzController: hifzController,
                    onOpenRecitationModels: onOpenRecitationModels,
                    onSyncThemeMode: onSyncOverride ?? onSyncThemeMode,
                    onSyncReadingTheme: onSyncReadingTheme
                )
            }

        case let .adhkarLayout(settings):
            AdhkarLayoutSheetView(engine: engine, settings: settings ?? .shared)

        case let .adhkarCopyOptions(dhikr, onCopied):
            AdhkarCopyOptionsSheetView(dhikr: dhikr, engine: engine, onCopied: onCopied ?? {})

        case let .organizeRecitation(upload, onSaved, onDeleted):
            OrganizeRecitationSheetView(
                engine: engine,
                collectionStore: collectionStore,
                upload: upload,
                onSaved: onSaved ?? {},
                onDeleted: onDeleted ?? {}
            )

        case let .downloadOptions(model):
            OptionsActionSheetView(model: model)

        case let .uploadOptions(model):
            OptionsActionSheetView(model: model)

        case let .addToCollection(onUploadRecitation, onCreatePlaylist, onAddFavoriteReciter):
            AddToCollectionSheetView(
                onUploadRecitation: onUploadRecitation,
                onCreatePlaylist: onCreatePlaylist,
                onAddFavoriteReciter: onAddFavoriteReciter
            )

        case let .ambientSounds(mixerOverride, isPlayingOverride):
            AmbientMixerSheet(
                mixer: mixerOverride ?? player.ambientMixer,
                isMainActivelyPlaying: isPlayingOverride ?? { player.playbackState.status == .playing }
            )

        case let .collectionOptions(payload):
            OptionsActionSheetView(model: payload.buildMenuModel())

        case let .verseActions(
            verseKey,
            tappedWordPosition,
            pageNumber,
            studyService,
            themeSpec,
            selectedTranslationIds,
            tajweedEnabled,
            rewayah,
            mushafScript,
            initialScreen,
            wordStudyOnly,
            unitKeys,
            hafsKeys,
            rangeLabel,
            onJumpOverride,
            onPlaySelection,
            onRepeatVerse,
            onRepeatRange,
            onToggleTranslationEdition,
            onReorderTranslationEdition,
            onShareVerseCard,
            onTranslationsChanged,
            onOpenVerseWords
        ):
            VerseActionsSheetView(
                verseKey: verseKey,
                tappedWordPosition: tappedWordPosition,
                engine: engine,
                player: player,
                pageNumber: pageNumber,
                studyService: studyService,
                themeSpec: themeSpec,
                selectedTranslationIds: selectedTranslationIds,
                tajweedEnabled: tajweedEnabled,
                rewayah: rewayah,
                mushafScript: mushafScript,
                initialScreen: initialScreen,
                wordStudyOnly: wordStudyOnly,
                unitKeys: unitKeys,
                hafsKeys: hafsKeys,
                rangeLabel: rangeLabel,
                onJumpToVerse: onJumpOverride ?? onJumpToVerse,
                onPlaySelection: onPlaySelection,
                onRepeatVerse: onRepeatVerse,
                onRepeatRange: onRepeatRange,
                onToggleTranslationEdition: onToggleTranslationEdition,
                onReorderTranslationEdition: onReorderTranslationEdition,
                onShareVerseCard: onShareVerseCard,
                onTranslationsChanged: onTranslationsChanged,
                onOpenVerseWords: onOpenVerseWords
            )

        case let .verseNote(note, onSave, onDelete):
            VerseNoteEditorSheet(engine: engine, note: note, onSave: onSave, onDelete: onDelete)

        case let .mushafPlayerOptions(store):
            if let store {
                MushafAudioOptionsSheetView(store: store)
            } else {
                LazyMushafPlayerOptionsSheetHost(makeStore: onOpenMushafStore)
            }

        case let .mushafReciterPicker(surahNumber, selectedRewayatId, onSelectReciter):
            if let onSelectReciter {
                BayaanMushafReciterPickerSheetView(
                    engine: engine,
                    selectedRewayatId: selectedRewayatId,
                    onSelect: onSelectReciter
                )
            } else {
                PlayerReciterSwitcherSheet(player: player, engine: engine, surahNumber: surahNumber)
            }

        case let .mushafRepeatOptions(surahNumber, fromAyah, toAyah):
            VerseRepeatStudioSheet(
                player: player,
                engine: engine,
                initialSurah: surahNumber,
                initialFromAyah: fromAyah,
                initialToAyah: toAyah
            )

        case .followAlong:
            BayaanFollowAlongSheetView(engine: engine, onNavigateToReciter: onNavigateToReciter)

        case let .recitationIntro(controller, onConfirmDownloadAndStart, onNotNow):
            RecitationIntroSheetView(
                controller: controller,
                onConfirmDownloadAndStart: onConfirmDownloadAndStart,
                onNotNow: onNotNow ?? {}
            )

        case let .whichAyah(controller, studyService, isHafsMushaf, onOpenInMushaf):
            WhichAyahSheetView(
                controller: controller,
                engine: engine,
                studyService: studyService,
                isHafsMushaf: isHafsMushaf,
                onOpenInMushaf: onOpenInMushaf
            )

        case let .recitationSummary(controller, initialSummary, initialTab, onShowVerse, onRetryTarget):
            RecitationSummarySheetView(
                controller: controller,
                engine: engine,
                initialSummary: initialSummary,
                initialTab: initialTab,
                onShowVerse: onShowVerse,
                onRetryTarget: onRetryTarget
            )

        case let .recitationPractice(controller, target, studyService, autoStart):
            RecitationPracticeSheetView(
                controller: controller,
                target: target,
                engine: engine,
                studyService: studyService,
                autoStart: autoStart
            )

        case let .recitationMistake(mark, controller, studyService, onListenToAyah, onDismissMark):
            RecitationMistakeSheetView(
                mark: mark,
                controller: controller,
                engine: engine,
                studyService: studyService,
                onListenToAyah: onListenToAyah,
                onDismissMark: onDismissMark
            )

        case let .homeCardOptions(request, onAction):
            HomeCardOptionsSheetView(request: request, engine: engine, onAction: onAction)

        case let .adhkarSessionOptions(session, onStopSession):
            AdhkarSessionOptionsSheetView(session: session, engine: engine, onStopSession: onStopSession)
        }
    }
}

// MARK: - Dedicated Sheet Views for `rewayat-info`, `select-reciter` (custom), `mushaf-reciter-picker`, `follow-along`

/// Lazily caches a single fallback `MushafReaderStore` per sheet presentation so `onOpenMushafStore()`
/// is NEVER re-invoked on SwiftUI body re-evaluations (`[R3-M1]`).
private struct LazyMushafLayoutSheetHost: View {
    let makeStore: () -> MushafReaderStore
    let hifzController: IosRecitationController?
    let onOpenRecitationModels: (() -> Void)?
    let onSyncThemeMode: (BayaanThemeMode) -> Void
    let onSyncReadingTheme: ((BayaanReadingTheme) -> Void)?

    @State private var store: MushafReaderStore?

    var body: some View {
        Group {
            if let store {
                MushafSettingsSheetView(
                    store: store,
                    hifzController: hifzController,
                    onOpenRecitationModels: onOpenRecitationModels,
                    onSyncThemeMode: onSyncThemeMode,
                    onSyncReadingTheme: onSyncReadingTheme
                )
            } else {
                Color.clear
            }
        }
        .onAppear {
            if store == nil {
                store = makeStore()
            }
        }
    }
}

private struct LazyMushafPlayerOptionsSheetHost: View {
    let makeStore: () -> MushafReaderStore
    @State private var store: MushafReaderStore?

    var body: some View {
        Group {
            if let store {
                MushafAudioOptionsSheetView(store: store)
            } else {
                Color.clear
            }
        }
        .onAppear {
            if store == nil {
                store = makeStore()
            }
        }
    }
}
