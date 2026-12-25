import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension BayaanRootView {
    // MARK: - PlayerSurface Capsule Morph Controllers (`PlayerSurface/index.tsx:47-205`)

    private var morphAnimation: Animation {
        if reduceMotion {
            return .easeInOut(duration: 0.20)
        }
        // Critically damped spring matching `PlayerSurface/index.tsx:47-52`
        // (`mass: 1, stiffness: 280, damping: 30, overshootClamping: true`):
        // damping 33.5 ≈ 2*sqrt(280) settles cleanly with zero overshoot or tail bounce.
        return .interpolatingSpring(mass: 1.0, stiffness: 280.0, damping: 33.5)
    }

    func resolveActiveAdhkarTarget() -> (listId: String, dhikrId: String?)? {
        AdhkarPlaybackCoordinator.shared.hydrateIfNeeded(engine: engine)
        if let activeSession = AdhkarPlaybackCoordinator.shared.session, !activeSession.items.isEmpty {
            let idx = min(max(0, Int(activeSession.index)), activeSession.items.count - 1)
            return (activeSession.listId, activeSession.items[idx].dhikrId)
        }
        if let playerAdhkar = player.adhkarSession, !playerAdhkar.categoryId.isEmpty {
            let rawTrackId = (playerAdhkar.currentTrack ?? player.currentTrackSummary)?.id ?? ""
            let dhikrId: String? = {
                guard rawTrackId.hasPrefix("adhkar:") else { return nil }
                let stripped = String(rawTrackId.dropFirst("adhkar:".count))
                return stripped.isEmpty ? nil : stripped
            }()
            return (playerAdhkar.categoryId, dhikrId)
        }
        return nil
    }

    private func navigateToPlayingAdhkarIfAvailable() {
        guard let target = resolveActiveAdhkarTarget() else { return }
        if showMushafModal {
            mushafSheetCoordinator.dismissAll()
            showMushafModal = false
        }
        selectedAdhkarCategoryId = target.listId
        selectedAdhkarDhikrId = target.dhikrId
        if slots.homeView != nil {
            showAdhkarModal = true
        } else {
            openAdhkar(listId: target.listId, dhikrId: target.dhikrId)
        }
    }

    /// Lays out the hub, the list and the reader in Home, whatever adhkar screens are open there.
    func openAdhkar(listId: String?, dhikrId: String?, focusesDhikrInList: Bool = false) {
        var isAdhkarOpen = false
        if case .adhkar = homeRoute { isAdhkarOpen = true }
        if selectedTab == .home, isAdhkarOpen, !focusesDhikrInList, let listId, let dhikrId,
           AdhkarPlaybackCoordinator.shared.shownDhikr
               == AdhkarPlaybackCoordinator.ShownDhikr(listId: listId, dhikrId: dhikrId) {
            return
        }
        deepLinkNavigationNonce &+= 1
        let nonce = deepLinkNavigationNonce
        let route = BayaanHomeNavigationRoute.adhkar(
            categoryId: listId,
            dhikrId: dhikrId,
            openSaved: listId == "saved",
            navigationNonce: nonce,
            focusesDhikrInList: focusesDhikrInList
        )
        selectedTab = .home
        guard isAdhkarOpen else {
            homeRoute = route
            return
        }
        // Replaced in one step, the list would keep its state and close the reader without opening it again.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { homeRoute = nil }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            guard nonce == deepLinkNavigationNonce, homeRoute == nil else { return }
            homeRoute = route
        }
    }

    private func openFullPlayer(onQueue: Bool = false, animated: Bool = true) {
        // Parity with `develop-ref`: Adhkar playback NEVER opens the Quran `FullPlayerView`
        // (even via MiniPlayer/TabletDockedPlayer expand, `bayaan://player` deep link, or shortcuts).
        // Redirect to the playing dhikr reader when an active Adhkar session exists, or return cleanly.
        if player.activeChannel == .adhkar || player.currentTrackSummary?.source == .adhkar {
            if showFullPlayer {
                closeFullPlayer(immediate: true)
            }
            navigateToPlayingAdhkarIfAvailable()
            return
        }
        playerDismissCleanupTask?.cancel()
        playerDismissCleanupTask = nil
        playerMorphState.openOnQueue = onQueue
        unparkPlayerSurface()
        showFullPlayer = true
        if !animated {
            playerMorphState.isSurfaceMounted = true
            playerMorphState.progress = 1.0
            return
        }
        if !playerMorphState.isSurfaceMounted {
            playerMorphState.progress = 0.0
            playerMorphState.isSurfaceMounted = true
            DispatchQueue.main.async {
                guard showFullPlayer else { return }
                withAnimation(morphAnimation) {
                    playerMorphState.progress = 1.0
                }
            }
        } else {
            withAnimation(morphAnimation) {
                playerMorphState.progress = 1.0
            }
        }
    }

    /// The mini and docked players show Main even while a dhikr or a Mushaf verse has the audio.
    func openMainPlayer() {
        player.activateMainPlayer()
        openFullPlayer(onQueue: false, animated: true)
    }

    func closeFullPlayer(immediate: Bool = false) {
        playerDismissCleanupTask?.cancel()
        playerDismissCleanupTask = nil
        showFullPlayer = false
        if immediate {
            forgetReaderUnderPlayer()
            playerMorphState.progress = 0.0
            unmountPlayerSurface()
            return
        }
        withAnimation(morphAnimation) {
            playerMorphState.progress = 0.0
        }
        let cleanupDelay: Duration = reduceMotion ? .milliseconds(230) : .milliseconds(460)
        playerDismissCleanupTask = Task { @MainActor in
            try? await Task.sleep(for: cleanupDelay)
            guard !Task.isCancelled, !showFullPlayer else { return }
            parkPlayerSurface()
            if readerUnderPlayer {
                showMushafModal = true
            }
        }
    }

    var keepsParkedPlayer: Bool {
        !showMushafModal && (player.mainPlayerTrack != nil || player.currentTrackSummary != nil)
    }

    private var parkedPlayerInputs: ParkedPlayerInputs {
        ParkedPlayerInputs(
            language: engine.currentLanguage(),
            settings: try? engine.getAppSettings(),
            displayOptions: FullPlayerView.loadPersistedDisplayOptions(from: engine),
            bookmarks: collectionStore.flatBookmarks,
            highlights: collectionStore.highlights,
            notes: collectionStore.notes,
            // As for a Hafs track, which shows every aid.
            textStyle: PlayerTextStyle.load(engine: engine, rewayah: .hafs, tajweedEnabled: true)
        )
    }

    /// RN never unmounts the player (`PlayerSurface/index.tsx`), so a closed one stays mounted and
    /// keeps its list position, queue view and iPad pane.
    private func parkPlayerSurface() {
        guard playerMorphState.isSurfaceMounted, keepsParkedPlayer else {
            unmountPlayerSurface()
            return
        }
        // A swipe that opens nothing also ends here, with the player still parked.
        guard !playerMorphState.isParked else { return }
        playerMorphState.inputsWhenParked = parkedPlayerInputs
        playerMorphState.isParked = true
        #if os(iOS)
        // VoiceOver may still be on a control of the player.
        UIAccessibility.post(notification: .screenChanged, argument: nil)
        #endif
    }

    /// Call before the parked player is shown again.
    private func unparkPlayerSurface() {
        guard playerMorphState.isParked else { return }
        if playerMorphState.inputsWhenParked != parkedPlayerInputs {
            playerMorphState.generation &+= 1
        }
        playerMorphState.isParked = false
    }

    private func unmountPlayerSurface() {
        playerMorphState.isSurfaceMounted = false
        playerMorphState.isParked = false
    }

    func discardParkedPlayer() {
        guard !showFullPlayer else { return }
        unmountPlayerSurface()
    }

    func openPlayerFromLink() {
        player.restorePersistedSessionIfNeeded()
        // As `expandPlayerSheet`: without a track there is no player, e.g. a widget on an empty queue.
        guard player.currentTrackSummary != nil || player.mainPlayerTrack != nil else { return }
        if player.currentTrackSummary == nil {
            player.activateMainPlayer()
        }
        let opensAdhkar = player.activeChannel == .adhkar || player.currentTrackSummary?.source == .adhkar
        if showMushafModal && !opensAdhkar {
            // The reader's cover hides the player. RN leaves the reader under it.
            readerUnderPlayer = true
            mushafSheetCoordinator.dismissAll()
            showMushafModal = false
        }
        openFullPlayer(onQueue: false, animated: false)
    }

    /// Call when the player closes to show something else than the reader it covered.
    func forgetReaderUnderPlayer() {
        guard readerUnderPlayer else { return }
        readerUnderPlayer = false
        settingsStore.lastScreenWasMushaf = false
    }

    func handleInteractivePlayerDragChanged(translationY: CGFloat, fullHeight: CGFloat) {
        guard showFullPlayer else { return }
        let openDist = max(miniPlayerAnchorBox.rect?.minY ?? fullHeight, 200)
        let clampedY = max(0, translationY)
        playerMorphState.progress = min(1.0, max(0.0, 1.0 - clampedY / openDist))
    }

    func handleInteractivePlayerDragEnded(translationY: CGFloat, velocityY: CGFloat, fullHeight: CGFloat) {
        guard showFullPlayer else { return }
        let openDist = max(miniPlayerAnchorBox.rect?.minY ?? fullHeight, 200)
        let currentProgress = min(1.0, max(0.0, 1.0 - max(0, translationY) / openDist))
        let velocity = -velocityY / openDist
        let projected = currentProgress + velocity * 0.2
        if projected > 0.5 {
            withAnimation(morphAnimation) {
                playerMorphState.progress = 1.0
            }
        } else {
            closeFullPlayer()
        }
    }

    private var miniPlayerOpenDistance: CGFloat {
        max(miniPlayerAnchorBox.rect?.minY ?? 600, 200)
    }

    nonisolated static func miniPlayerSwipeProgress(translationY: CGFloat, openDistance: CGFloat) -> CGFloat {
        min(1.0, max(0.0, -translationY / openDistance))
    }

    /// Whether the player opens when the swipe is released (`onDragEnd`, `PlayerSurface/index.tsx:193-207`).
    nonisolated static func miniPlayerSwipeOpens(
        translationY: CGFloat,
        velocityY: CGFloat,
        openDistance: CGFloat
    ) -> Bool {
        let progress = miniPlayerSwipeProgress(translationY: translationY, openDistance: openDistance)
        return progress - velocityY / openDistance * 0.2 > 0.5
    }

    /// `showFullPlayer` stays false until release: it hides some mini players, which would end the swipe.
    func handleMiniPlayerExpandDragChanged(translationY: CGFloat) {
        // The full player shows the source that has the audio, which only becomes Main on release.
        guard !showFullPlayer, player.isMainPlayerActive else { return }
        playerDismissCleanupTask?.cancel()
        playerDismissCleanupTask = nil
        unparkPlayerSurface()
        if !playerMorphState.isSurfaceMounted {
            playerMorphState.openOnQueue = false
            playerMorphState.isSurfaceMounted = true
        }
        playerMorphState.progress = Self.miniPlayerSwipeProgress(
            translationY: translationY,
            openDistance: miniPlayerOpenDistance
        )
    }

    func handleMiniPlayerExpandDragEnded(translationY: CGFloat, velocityY: CGFloat) {
        guard !showFullPlayer else { return }
        let opens: Bool
        if player.isMainPlayerActive {
            opens = Self.miniPlayerSwipeOpens(
                translationY: translationY,
                velocityY: velocityY,
                openDistance: miniPlayerOpenDistance
            )
        } else {
            opens = translationY < -20
        }
        if opens {
            openMainPlayer()
        } else {
            closeFullPlayer()
        }
    }
}
