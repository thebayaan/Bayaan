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
        showChoiceMenu: Bool = false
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
        selectedTranslationIds: [String] = ["saheeh"],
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
        onShareVerseCard: ((VerseKey) -> Void)? = nil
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
        onSelectReciter: ((CatalogReciter) -> Void)? = nil
    )
    // 24. mushaf-repeat-options
    case mushafRepeatOptions(
        surahNumber: UInt16? = nil,
        fromAyah: UInt16? = nil,
        toAyah: UInt16? = nil
    )
    // 25. follow-along
    case followAlong(
        title: String? = nil,
        onJumpToVerse: ((VerseKey) -> Void)? = nil
    )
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
    public let onNavigateToReciter: (String) -> Void
    public let onJumpToVerse: (VerseKey) -> Void
    public let onOpenMushafStore: () -> MushafReaderStore
    public let onSyncThemeMode: (BayaanThemeMode) -> Void

    public init(
        coordinator: BayaanSheetCoordinator,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        collectionStore: UserCollectionStore,
        onNavigateToReciter: @escaping (String) -> Void,
        onJumpToVerse: @escaping (VerseKey) -> Void,
        onOpenMushafStore: @escaping () -> MushafReaderStore,
        onSyncThemeMode: @escaping (BayaanThemeMode) -> Void
    ) {
        self.coordinator = coordinator
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.onNavigateToReciter = onNavigateToReciter
        self.onJumpToVerse = onJumpToVerse
        self.onOpenMushafStore = onOpenMushafStore
        self.onSyncThemeMode = onSyncThemeMode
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
                    .environment(\.bayaanTheme, theme)
                    .environment(\.bayaanPalette, palette)
                    .environment(\.bayaanSystemColorScheme, systemColorScheme)
                    .environment(\.bayaanLanguage, language)
                    .environment(\.layoutDirection, language.isRTL ? .rightToLeft : .leftToRight)
                    .environment(\.bayaanSheetCoordinator, coordinator)
                    .preferredColorScheme(theme.isDarkMode ? .dark : .light)
                    .tint(theme.readableAccent())
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("bayaan_sheet_\(presented.sheetId.rawValue)")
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

        case let .selectReciter(surahNumber, customReciters, selectedReciterId, onSelectReciter, showChoiceMenu):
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
                    onBrowseAllReciters: {
                        coordinator.replaceActive(
                            with: .selectReciter(surahNumber: surahNumber, showChoiceMenu: false)
                        )
                    }
                )
            } else {
                PlayerReciterSwitcherSheet(player: player, engine: engine, surahNumber: surahNumber)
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
            onShareVerseCard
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
                onShareVerseCard: onShareVerseCard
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

        case let .followAlong(title, onJumpOverride):
            BayaanFollowAlongSheetView(
                title: title,
                player: player,
                engine: engine,
                onJumpToVerse: onJumpOverride ?? onJumpToVerse
            )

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

// MARK: - Sheet Host Localization Helper (Verified `crates/bayaan-i18n/locales/{en,ar}/*.json` Keys)

private enum BayaanSheetHostL10n {
    static func t(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translate(key)
            if !isMissing(value, key: key) {
                return value
            }
        }
        return language == .ar ? ar : en
    }

    static func tWith(
        _ engine: (any BayaanEngineProtocol)?,
        _ key: String,
        params: [TranslationParam],
        language: LanguageCode,
        en: String,
        ar: String
    ) -> String {
        if let engine, engine.currentLanguage() == language {
            let value = engine.translateWith(key: key, params: params)
            if !isMissing(value, key: key) && !value.contains("{{") {
                return value
            }
        }
        var rendered = language == .ar ? ar : en
        for param in params {
            rendered = rendered.replacingOccurrences(of: "{{\(param.key)}}", with: param.value)
        }
        return rendered
    }

    static func formatInt(
        _ value: Int,
        engine: any BayaanEngineProtocol,
        language: LanguageCode
    ) -> String {
        if engine.currentLanguage() == language {
            return engine.formatNumber(Int64(value))
        }
        let raw = "\(value)"
        return language == .ar ? toArabicIndicDigits(raw) : raw
    }

    private static func isMissing(_ value: String, key: String) -> Bool {
        if value.isEmpty || value == key { return true }
        if value.contains(":") && value.contains(".") && !value.contains(" ") { return true }
        if !value.contains(" ") && value.contains(".") && key.hasSuffix(value) { return true }
        return false
    }

    private static func toArabicIndicDigits(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count * 2)
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x30 && scalar.value <= 0x39,
               let arabicDigit = UnicodeScalar(0x0660 + (scalar.value - 0x30))
            {
                out.unicodeScalars.append(arabicDigit)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

/// Sheet #4 (`select-reciter` custom callback variant for System Playlists).
/// Sheet #4 (`select-reciter` — `SelectReciterSheet.tsx` 1:1):
/// Compact 3-option reciter choice sheet shown when tapping Play on a Surah with `askEveryTime` enabled:
/// Use Default Reciter, Random Reciter, Browse All Reciters, plus the "Ask every time" switch.
public struct BayaanSelectReciterChoiceSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let surahNumber: UInt16
    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let onBrowseAllReciters: () -> Void

    @State private var askEveryTime: Bool = true
    @State private var defaultReciterName: String?

    public init(
        surahNumber: UInt16,
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        onBrowseAllReciters: @escaping () -> Void
    ) {
        self.surahNumber = surahNumber
        self.player = player
        self.engine = engine
        self.onBrowseAllReciters = onBrowseAllReciters
    }

    private func persistChoicePreferenceIfNeeded(_ selection: String) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: "settings.askEveryTime", value: askEveryTime ? "1" : "0", updatedAtMs: nowMs)
        if !askEveryTime {
            try? engine.setPreference(key: "settings.defaultReciterSelection", value: selection, updatedAtMs: nowMs)
        }
    }

    private func resolveSurahMeta() -> SurahMeta {
        if let meta = try? engine.surah(number: surahNumber) {
            return meta
        }
        let num = BayaanSheetHostL10n.formatInt(Int(surahNumber), engine: engine, language: language)
        let localizedFallback = BayaanSheetHostL10n.tWith(
            engine,
            "common:labels.surahNumber",
            params: [TranslationParam(key: "number", value: num)],
            language: language,
            en: "Surah \(num)",
            ar: "سورة \(num)"
        )
        let arabicNum = BayaanSheetHostL10n.formatInt(Int(surahNumber), engine: engine, language: .ar)
        return SurahMeta(
            id: surahNumber,
            name: localizedFallback,
            nameArabic: "سورة \(arabicNum)",
            translatedNameEnglish: "",
            revelationPlace: .makkah,
            versesCount: QuranCatalog.verseCount(forSurah: surahNumber),
            startPage: 1,
            endPage: 1,
            juzStart: 1
        )
    }

    public var body: some View {
        let titleText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.title",
            language: language,
            en: "Select Reciter",
            ar: "اختيار القارئ"
        )
        let useDefaultText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.useDefault",
            language: language,
            en: "Use Default Reciter",
            ar: "استخدام القارئ الافتراضي"
        )
        let randomText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.random",
            language: language,
            en: "Random Reciter",
            ar: "قارئ عشوائي"
        )
        let browseAllText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.browseAll",
            language: language,
            en: "Browse All Reciters",
            ar: "تصفح جميع القراء"
        )
        let askEveryTimeText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.askEveryTime",
            language: language,
            en: "Ask every time",
            ar: "السؤال في كل مرة"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true
        ) {
            VStack(spacing: 0) {
                Text(titleText)
                    .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, BayaanScale.ms(8))
                    .padding(.bottom, BayaanScale.ms(20))

                VStack(spacing: BayaanScale.ms(8)) {
                    choiceRow(
                        systemImage: "person",
                        title: useDefaultText,
                        subtitle: defaultReciterName
                    ) {
                        #if os(iOS)
                        BayaanHaptics.impact(.light)
                        #endif
                        persistChoicePreferenceIfNeeded("useDefault")
                        let surah = resolveSurahMeta()
                        if player.playSurahWithDefaultReciter(surah) {
                            dismiss()
                        } else {
                            onBrowseAllReciters()
                        }
                    }

                    choiceRow(
                        systemImage: "sparkles",
                        title: randomText,
                        subtitle: nil
                    ) {
                        #if os(iOS)
                        BayaanHaptics.impact(.light)
                        #endif
                        persistChoicePreferenceIfNeeded("randomReciter")
                        let surah = resolveSurahMeta()
                        if player.playSurahWithRandomReciter(surah) {
                            dismiss()
                        } else {
                            onBrowseAllReciters()
                        }
                    }

                    choiceRow(
                        systemImage: "person.2",
                        title: browseAllText,
                        subtitle: nil
                    ) {
                        #if os(iOS)
                        BayaanHaptics.impact(.light)
                        #endif
                        persistChoicePreferenceIfNeeded("browseAll")
                        onBrowseAllReciters()
                    }
                }

                HStack {
                    Text(askEveryTimeText)
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                    Spacer()
                    Toggle("", isOn: $askEveryTime)
                        .labelsHidden()
                        .onChange(of: askEveryTime) { _, newValue in
                            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                            try? engine.setPreference(
                                key: "settings.askEveryTime",
                                value: newValue ? "1" : "0",
                                updatedAtMs: nowMs
                            )
                        }
                }
                .padding(.vertical, BayaanScale.ms(16))
                .padding(.top, BayaanScale.ms(16))
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(theme.text.opacity(0.06))
                        .frame(height: 1)
                        .padding(.top, BayaanScale.ms(16))
                }
            }
            .padding(.horizontal, BayaanScale.ms(20))
            .padding(.bottom, BayaanScale.ms(16))
        }
        .onAppear {
            let askPref = (try? engine.getPreference(key: "settings.askEveryTime")) ?? nil
            askEveryTime = askPref != "0"
            if let settings = try? engine.getAppSettings(),
               let defId = settings.defaultReciterId,
               !defId.isEmpty,
               let rec = try? engine.reciter(id: defId)
            {
                defaultReciterName = M5Formatting.reciterDisplayName(rec, engine: engine, language: language)
            }
        }
    }

    private func choiceRow(
        systemImage: String,
        title: String,
        subtitle: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: BayaanScale.ms(12)) {
                Image(systemName: systemImage)
                    .font(.system(size: BayaanScale.ms(19), weight: .medium))
                    .foregroundStyle(theme.text)
                    .frame(width: BayaanScale.ms(24))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                        .foregroundStyle(theme.text)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(BayaanFont.ui(size: BayaanScale.ms(12.5), weight: .regular, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, BayaanScale.ms(15))
            .padding(.horizontal, BayaanScale.ms(16))
            .background(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .fill(theme.text.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                    .strokeBorder(theme.text.opacity(0.06), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Sheet #4 (`select-reciter` — custom single-reciter picker matching `ReciterPickerSheet.tsx` 1:1).
public struct BayaanCustomReciterPickerSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: any BayaanEngineProtocol
    public let customReciters: [CatalogReciter]?
    public let selectedReciterId: String?
    public let onSelect: (CatalogReciter) -> Void

    @State private var query: String = ""
    @State private var cachedReciters: [CatalogReciter] = []

    public init(
        engine: any BayaanEngineProtocol,
        customReciters: [CatalogReciter]? = nil,
        selectedReciterId: String? = nil,
        onSelect: @escaping (CatalogReciter) -> Void
    ) {
        self.engine = engine
        self.customReciters = customReciters
        self.selectedReciterId = selectedReciterId
        self.onSelect = onSelect
    }

    @MainActor
    private func refreshReciters() {
        let source = customReciters ?? ((try? engine.listRecitersSortedByName(arabic: language == .ar)) ?? [])
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            cachedReciters = source
            return
        }
        if let ranked = try? engine.rankReciters(query: q, limit: 80, cancel: nil) {
            let byId = Dictionary(uniqueKeysWithValues: source.map { ($0.id, $0) })
            let matched = ranked.compactMap { byId[$0.reciterId] }
            if !matched.isEmpty {
                cachedReciters = matched
                return
            }
        }
        cachedReciters = source.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || ($0.nameArabic?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    private func rewayatSubtitle(for reciter: CatalogReciter) -> String? {
        let rewayatCount = reciter.rewayat.count
        guard rewayatCount > 0 else { return nil }
        if rewayatCount == 1, let first = reciter.rewayat.first {
            let fallback = first.displayName.isEmpty ? first.rawName : first.displayName
            let localized = M5Formatting.localizedRewayahName(
                slug: first.slug,
                fallback: fallback,
                engine: engine,
                language: language
            )
            return localized.isEmpty ? nil : localized
        }
        return M5Formatting.rewayatCountLabel(rewayatCount, engine: engine, language: language)
    }

    public var body: some View {
        let titleText = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.title",
            language: language,
            en: "Select Reciter",
            ar: "اختيار القارئ"
        )
        let searchPrompt = BayaanSheetHostL10n.t(
            engine,
            "sheets:reciterPicker.searchPlaceholder",
            language: language,
            en: "Search reciters...",
            ar: "ابحث عن قارئ…"
        )
        let clearLabel = BayaanSheetHostL10n.t(
            engine,
            "common:actions.clear",
            language: language,
            en: "Clear",
            ar: "مسح"
        )
        let emptyLabel = BayaanSheetHostL10n.t(
            engine,
            "sheets:reciterPicker.empty",
            language: language,
            en: "No reciters found",
            ar: "لم يُعثر على قرّاء"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: 0.85
        ) {
            VStack(spacing: BayaanScale.ms(8)) {
                Text(titleText)
                    .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, BayaanScale.ms(8))
                    .padding(.bottom, BayaanScale.ms(6))

                HStack(spacing: BayaanScale.ms(8)) {
                    BayaanIconView(.search, size: BayaanScale.ms(16), color: theme.textSecondary)
                    TextField(searchPrompt, text: $query)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .regular, language: language))
                        .foregroundStyle(theme.text)
                        .autocorrectionDisabled(true)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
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

                ScrollView(showsIndicators: false) {
                    if cachedReciters.isEmpty {
                        Text(emptyLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(40))
                    } else {
                        LazyVStack(spacing: BayaanScale.ms(6)) {
                            ForEach(cachedReciters) { rec in
                                let isSelected = rec.id == selectedReciterId
                                Button {
                                    #if os(iOS)
                                    BayaanHaptics.impact(.light)
                                    #endif
                                    onSelect(rec)
                                    dismiss()
                                } label: {
                                    HStack(spacing: BayaanScale.ms(12)) {
                                        ReciterAvatarView(name: rec.name, imageUrl: rec.imageUrl, size: BayaanScale.ms(46))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(M5Formatting.reciterDisplayName(rec, engine: engine, language: language))
                                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                                .foregroundStyle(theme.text)
                                                .lineLimit(1)
                                            if let subtitle = rewayatSubtitle(for: rec) {
                                                Text(subtitle)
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
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.top, BayaanScale.ms(4))
                        .padding(.bottom, BayaanScale.ms(24))
                    }
                }
            }
        }
        .onAppear { refreshReciters() }
        .onChange(of: query) { _, _ in refreshReciters() }
        .onChange(of: language) { _, _ in refreshReciters() }
    }
}

/// Sheet #2 (`rewayat-info`): Rewayat style selector & info card.
public struct BayaanRewayatInfoSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.bayaanSheetCoordinator) private var sheetCoordinator
    @Environment(\.dismiss) private var dismiss

    public let rewayat: [CatalogRewayatStream]
    public let selectedId: String?
    public let engine: (any BayaanEngineProtocol)?
    public let onSelect: ((String) -> Void)?
    @State private var measuredScrollContentHeight: CGFloat = 0

    public init(
        rewayat: [CatalogRewayatStream],
        selectedId: String?,
        engine: (any BayaanEngineProtocol)? = nil,
        onSelect: ((String) -> Void)? = nil
    ) {
        self.rewayat = rewayat
        self.selectedId = selectedId
        self.engine = engine
        self.onSelect = onSelect
    }

    private func localizedEntryName(_ entry: CatalogRewayatStream, activeEngine: (any BayaanEngineProtocol)?) -> String {
        let fallback = entry.displayName.isEmpty ? entry.rawName : entry.displayName
        if let activeEngine {
            return M5Formatting.localizedRewayahName(
                slug: entry.slug,
                fallback: fallback,
                engine: activeEngine,
                language: language
            )
        }
        return fallback
    }

    private func localizedEntryStyle(_ entry: CatalogRewayatStream, activeEngine: (any BayaanEngineProtocol)?) -> String {
        guard !entry.rawStyle.isEmpty else { return "" }
        if let activeEngine {
            return M5Formatting.localizedRecitationStyleRaw(
                entry.rawStyle,
                engine: activeEngine,
                language: language
            )
        }
        return entry.rawStyle
    }

    public var body: some View {
        let activeEngine = engine ?? sheetCoordinator?.engine
        let sheetTitle = BayaanSheetHostL10n.t(
            activeEngine,
            "sheets:rewayatInfo.title",
            language: language,
            en: "About Rewayat",
            ar: "عن الروايات"
        )
        let availableSectionTitle = BayaanSheetHostL10n.t(
            activeEngine,
            "sheets:rewayatInfo.available",
            language: language,
            en: "Available Rewayat",
            ar: "الروايات المتاحة"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            maxHeightFraction: 0.72
        ) {
            VStack(spacing: BayaanScale.ms(12)) {
                Text(sheetTitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .padding(.top, BayaanScale.ms(4))

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(8)) {
                        Text(language.isRTL ? availableSectionTitle : availableSectionTitle.uppercased())
                            .font(BayaanFont.ui(size: BayaanScale.ms(11), weight: .semibold, language: language))
                            .tracking(language.isRTL ? 0 : 0.8)
                            .foregroundStyle(theme.textSecondary)
                            .padding(.horizontal, BayaanScale.ms(20))

                        BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                            VStack(spacing: 0) {
                                ForEach(Array(rewayat.enumerated()), id: \.element.id) { idx, entry in
                                    let displayName = localizedEntryName(entry, activeEngine: activeEngine)
                                    let styleLabel = localizedEntryStyle(entry, activeEngine: activeEngine)
                                    Button {
                                        onSelect?(entry.id)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: BayaanScale.ms(12)) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(displayName)
                                                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                                                    .foregroundStyle(theme.text)
                                                if !styleLabel.isEmpty {
                                                    Text(styleLabel)
                                                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .regular, language: language))
                                                        .foregroundStyle(theme.textSecondary)
                                                }
                                            }
                                            Spacer()
                                            if entry.id == selectedId {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: BayaanScale.ms(14), weight: .semibold))
                                                    .foregroundStyle(theme.primary)
                                            }
                                        }
                                        .padding(.horizontal, BayaanScale.ms(14))
                                        .padding(.vertical, BayaanScale.ms(12))
                                        .bayaanPointerHover(isSelected: entry.id == selectedId, cornerRadius: BayaanScale.ms(10))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if idx < rewayat.count - 1 {
                                        BayaanSheetCardDivider(textColor: theme.text)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(16))
                    }
                    .padding(.bottom, BayaanScale.ms(16))
                    .onGeometryChange(for: CGFloat.self) { geo in
                        geo.size.height
                    } action: { newHeight in
                        guard newHeight > 0 else { return }
                        if abs(measuredScrollContentHeight - newHeight) > 0.5 {
                            measuredScrollContentHeight = newHeight
                        }
                    }
                }
                .frame(height: min(measuredScrollContentHeight > 0 ? measuredScrollContentHeight : 220, 440))
                .scrollDisabled(measuredScrollContentHeight > 0 && measuredScrollContentHeight <= 440)
            }
        }
    }
}

/// Sheet #23 (`mushaf-reciter-picker`): Picker filtered to reciters supporting the active rewayah.
public struct BayaanMushafReciterPickerSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let engine: any BayaanEngineProtocol
    public let selectedRewayatId: String?
    public let onSelect: (CatalogReciter) -> Void

    private struct PickerRow: Identifiable {
        let id: String
        let reciter: CatalogReciter
        let stream: CatalogRewayatStream
        let displayName: String
        let subtitle: String
    }

    @State private var query: String = ""
    @State private var cachedRows: [PickerRow] = []

    public init(
        engine: any BayaanEngineProtocol,
        selectedRewayatId: String?,
        onSelect: @escaping (CatalogReciter) -> Void
    ) {
        self.engine = engine
        self.selectedRewayatId = selectedRewayatId
        self.onSelect = onSelect
    }

    private func streamSubtitle(_ rew: CatalogRewayatStream) -> String {
        let fallbackName = rew.displayName.isEmpty ? rew.rawName : rew.displayName
        let rewayahLabel = M5Formatting.localizedRewayahName(
            slug: rew.slug,
            fallback: fallbackName,
            engine: engine,
            language: language
        )
        let styleLabel = rew.rawStyle.isEmpty
            ? M5Formatting.localizedRecitationStyle(rew.style, engine: engine, language: language)
            : M5Formatting.localizedRecitationStyleRaw(rew.rawStyle, engine: engine, language: language)
        if styleLabel.isEmpty {
            return rewayahLabel
        }
        return rewayahLabel.isEmpty ? styleLabel : "\(rewayahLabel) · \(styleLabel)"
    }

    @MainActor
    private func refreshRows() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // NEVER pass `selectedRewayatId` (a stream UUID!) as `rewayahFilter` — that filtered out every other reciter!
        let reciters = (try? engine.searchReciters(
            query: trimmed.isEmpty ? nil : trimmed,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )) ?? []

        // Prefer reciters with verse-by-verse follow-along timestamps (`MushafReciterPickerSheet.tsx`),
        // falling back to all matched reciters if metadata hasn't marked timestamps yet.
        let timestamped = reciters.filter(\.hasFollowAlongTimestamps)
        let pool = timestamped.isEmpty ? reciters : timestamped

        var rows: [PickerRow] = []
        for reciter in pool {
            let name = M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
            let streams = reciter.rewayat.isEmpty ? [] : reciter.rewayat
            for stream in streams {
                rows.append(
                    PickerRow(
                        id: "\(reciter.id)|\(stream.id)",
                        reciter: reciter,
                        stream: stream,
                        displayName: name,
                        subtitle: streamSubtitle(stream)
                    )
                )
            }
        }
        cachedRows = rows
    }

    public var body: some View {
        let headerTitle = BayaanSheetHostL10n.t(
            engine,
            "sheets:selectReciter.title",
            language: language,
            en: "Select Reciter",
            ar: "اختيار القارئ"
        )
        let headerSubtitle = BayaanSheetHostL10n.t(
            engine,
            "sheets:mushafPlayer.reciterPickerSubtitle",
            language: language,
            en: "Reciters with verse-by-verse audio",
            ar: "قرّاء يدعمون التشغيل آيةً بآية"
        )
        let searchPlaceholder = BayaanSheetHostL10n.t(
            engine,
            "sheets:reciterPicker.searchPlaceholder",
            language: language,
            en: "Search reciters...",
            ar: "ابحث عن قارئ…"
        )
        let clearLabel = BayaanSheetHostL10n.t(
            engine,
            "common:actions.clear",
            language: language,
            en: "Clear",
            ar: "مسح"
        )
        let emptyLabel = BayaanSheetHostL10n.t(
            engine,
            "sheets:reciterPicker.empty",
            language: language,
            en: "No reciters found",
            ar: "لم يُعثر على قرّاء"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            fixedHeightFraction: 0.85
        ) {
            VStack(spacing: BayaanScale.ms(8)) {
                VStack(spacing: BayaanScale.ms(4)) {
                    Text(headerTitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(20), weight: .bold, language: language))
                        .foregroundStyle(theme.text)
                    Text(headerSubtitle)
                        .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                        .foregroundStyle(theme.textSecondary)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.top, BayaanScale.ms(8))
                .padding(.bottom, BayaanScale.ms(4))

                HStack(spacing: BayaanScale.ms(8)) {
                    BayaanIconView(.search, size: BayaanScale.ms(16), color: theme.textSecondary)
                    TextField(searchPlaceholder, text: $query)
                        .font(BayaanFont.ui(size: BayaanScale.ms(14.5), weight: .regular, language: language))
                        .foregroundStyle(theme.text)
                        .autocorrectionDisabled(true)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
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

                ScrollView(showsIndicators: false) {
                    if cachedRows.isEmpty {
                        Text(emptyLabel)
                            .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .medium, language: language))
                            .foregroundStyle(theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(40))
                    } else {
                        LazyVStack(spacing: BayaanScale.ms(6)) {
                            ForEach(cachedRows) { row in
                                let isSelected = selectedRewayatId != nil
                                    && (row.stream.id == selectedRewayatId || row.stream.slug == selectedRewayatId || row.reciter.id == selectedRewayatId)
                                Button {
                                    #if os(iOS)
                                    BayaanHaptics.impact(.light)
                                    #endif
                                    onSelect(row.reciter)
                                    dismiss()
                                } label: {
                                    HStack(spacing: BayaanScale.ms(12)) {
                                        ReciterAvatarView(
                                            name: row.reciter.name,
                                            imageUrl: row.reciter.imageUrl,
                                            size: BayaanScale.ms(46)
                                        )
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(row.displayName)
                                                .font(BayaanFont.ui(size: BayaanScale.ms(14), weight: .semibold, language: language))
                                                .foregroundStyle(theme.text)
                                                .lineLimit(1)
                                            if !row.subtitle.isEmpty {
                                                Text(row.subtitle)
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
                                    .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
                                    .contentShape(RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, BayaanScale.ms(10))
                        .padding(.top, BayaanScale.ms(4))
                        .padding(.bottom, BayaanScale.ms(24))
                    }
                }
            }
        }
        .onAppear { refreshRows() }
        .onChange(of: query) { _, _ in refreshRows() }
        .onChange(of: language) { _, _ in refreshRows() }
    }
}

/// Sheet #25 (`follow-along`): Quick verse-sync follow-along control sheet.
public struct BayaanFollowAlongSheetView: View {
    @Environment(\.bayaanTheme) private var theme
    @Environment(\.bayaanLanguage) private var language
    @Environment(\.dismiss) private var dismiss

    public let title: String?
    public let player: BayaanAudioPlayer
    public let engine: any BayaanEngineProtocol
    public let onJumpToVerse: (VerseKey) -> Void

    public init(
        title: String? = nil,
        player: BayaanAudioPlayer,
        engine: any BayaanEngineProtocol,
        onJumpToVerse: @escaping (VerseKey) -> Void
    ) {
        self.title = title
        self.player = player
        self.engine = engine
        self.onJumpToVerse = onJumpToVerse
    }

    public var body: some View {
        let activeVerse = player.activeVerseKey
        let surahId = activeVerse?.surah ?? player.playbackState.currentTrack?.surah ?? 1
        let resolvedTitle: String = {
            if let custom = title?.trimmingCharacters(in: .whitespacesAndNewlines),
               !custom.isEmpty,
               !(language != .en && custom == "Follow Along")
            {
                return custom
            }
            return BayaanSheetHostL10n.t(
                engine,
                "sheets:followAlong.title",
                language: language,
                en: "Follow Along",
                ar: "المتابعة مع التلاوة"
            )
        }()
        let surahName: String = {
            if let surah = try? engine.surah(number: surahId) {
                return M5Formatting.surahDisplayName(surah, language: language)
            }
            let num = BayaanSheetHostL10n.formatInt(Int(surahId), engine: engine, language: language)
            return BayaanSheetHostL10n.tWith(
                engine,
                "common:labels.surahNumber",
                params: [TranslationParam(key: "number", value: num)],
                language: language,
                en: "Surah \(num)",
                ar: "سورة \(num)"
            )
        }()
        let openMushafLabel = BayaanSheetHostL10n.t(
            engine,
            "sheets:whichAyah.openMushaf",
            language: language,
            en: "Open in mushaf",
            ar: "افتح في المصحف"
        )

        BayaanActionSheetContainer(
            backgroundColor: theme.background,
            textColor: theme.text,
            showDragIndicator: true,
            showHairlineBorder: true,
            maxHeightFraction: 0.50
        ) {
            VStack(spacing: BayaanScale.ms(16)) {
                Text(resolvedTitle)
                    .font(BayaanFont.ui(size: BayaanScale.ms(18), weight: .bold, language: language))
                    .foregroundStyle(theme.text)
                    .padding(.top, BayaanScale.ms(4))

                BayaanSheetGroupedCard(textColor: theme.text, cornerRadius: BayaanScale.ms(14)) {
                    VStack(alignment: .leading, spacing: BayaanScale.ms(10)) {
                        HStack {
                            Image(systemName: "waveform.path.ecg")
                                .foregroundStyle(theme.primary)
                            Text(surahName)
                                .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                                .foregroundStyle(theme.text)
                            Spacer()
                            if let activeVerse {
                                let formattedSurah = BayaanSheetHostL10n.formatInt(
                                    Int(activeVerse.surah),
                                    engine: engine,
                                    language: language
                                )
                                let formattedAyah = BayaanSheetHostL10n.formatInt(
                                    Int(activeVerse.ayah),
                                    engine: engine,
                                    language: language
                                )
                                let verseRef = BayaanSheetHostL10n.tWith(
                                    engine,
                                    "common:labels.verseKey",
                                    params: [
                                        TranslationParam(key: "surah", value: formattedSurah),
                                        TranslationParam(key: "ayah", value: formattedAyah),
                                    ],
                                    language: language,
                                    en: "\(formattedSurah):\(formattedAyah)",
                                    ar: "\(formattedSurah):\(formattedAyah)"
                                )
                                Text(verseRef)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(13), weight: .medium, language: language))
                                    .foregroundStyle(theme.textSecondary)
                            }
                        }

                        Button {
                            let target = activeVerse ?? VerseKey(surah: surahId, ayah: 1)
                            dismiss()
                            onJumpToVerse(target)
                        } label: {
                            HStack {
                                Image(systemName: "book.pages")
                                Text(openMushafLabel)
                                    .font(BayaanFont.ui(size: BayaanScale.ms(15), weight: .semibold, language: language))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, BayaanScale.ms(12))
                            .background(
                                RoundedRectangle(cornerRadius: BayaanScale.ms(12), style: .continuous)
                                    .fill(theme.primary)
                            )
                            .foregroundStyle(theme.onPrimary)
                        }
                        .buttonStyle(.plain)
                        .bayaanPointerHover(cornerRadius: BayaanScale.ms(12))
                    }
                    .padding(BayaanScale.ms(14))
                }
                .padding(.horizontal, BayaanScale.ms(16))
                .padding(.bottom, BayaanScale.ms(20))
            }
        }
    }
}
