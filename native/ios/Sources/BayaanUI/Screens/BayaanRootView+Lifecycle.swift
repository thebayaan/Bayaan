import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension BayaanRootView {
    func withRootModals<Content: View>(
        theme activeTheme: BayaanTheme,
        @ViewBuilder content: () -> Content
    ) -> some View {
        withRootLifecycleAndSheets(
            withRootSettingsSync(theme: activeTheme, content: content)
        )
        .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
        .environment(\.bayaanLanguage, language)
        .environment(\.bayaanCatalogRevision, hydrationRevision)
        .environment(settingsStore)
        .environment(downloadExecutor)
        .environment(analyticsCoordinator)
    }

    private func withRootSettingsSync<Content: View>(
        theme activeTheme: BayaanTheme,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .onPreferenceChange(BayaanMiniPlayerAnchorKey.self) { rect in
                if let rect, rect.width > 20, rect.height > 20 {
                    miniPlayerAnchorBox.rect = rect
                }
            }
            .onPreferenceChange(BayaanSafeTopKey.self) { top in
                if top > 0, abs(rootSafeAreaTop - top) > 0.5 {
                    rootSafeAreaTop = top
                }
            }
            .background(activeTheme.background)
            .bayaanTheme(readingTheme: readingThemeID, accent: primaryAccent, language: language)
            .environment(\.bayaanLanguage, language)
            .onChange(of: settingsStore.readingTheme) { _, newTheme in
                if themeMode != newTheme.themeMode {
                    themeMode = newTheme.themeMode
                }
            }
            .onChange(of: themeMode) { _, newMode in
                if let mapped = RootLinks.readingTheme(for: newMode, current: settingsStore.readingTheme) {
                    settingsStore.readingTheme = mapped
                }
            }
            .onChange(of: settingsStore.showHifzTab) { _, isEnabled in
                if !isEnabled && selectedTab == .hifz {
                    selectedTab = .home
                }
            }
            .onChange(of: settingsStore.language) { _, newLang in
                if language != newLang {
                    language = newLang
                }
            }
            #if os(iOS)
            .background(
                BayaanUIKitDirectionSyncView(
                    isRTL: language.isRTL,
                    syncRevision: directionSyncRevision
                )
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            )
            .onChange(of: language) { _, newLang in
                syncKeyboardShortcutLayers()
                directionSyncRevision &+= 1
                BayaanUIKitDirectionSync.syncActiveWindows(isRTL: newLang.isRTL, force: true)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL, force: true)
                }
            }
            #endif
            .onChange(of: settingsStore.mushafScript) { _, newScript in
                if script != newScript {
                    script = newScript
                }
            }
            .onChange(of: script) { _, newScript in
                if settingsStore.mushafScript != newScript {
                    settingsStore.mushafScript = newScript
                }
            }
            .onChange(of: settingsStore.rewayah) { _, newRewayah in
                if rewayah != newRewayah {
                    rewayah = newRewayah
                }
            }
            .onChange(of: settingsStore.lastReadPage) { _, newPage in
                // An import of the old app's data from Settings brings the page of the old app.
                if !showMushafModal, currentPage != newPage {
                    currentPage = newPage
                }
            }
    }

    private func withRootLifecycleAndSheets<Content: View>(_ base: Content) -> some View {
        let withMushaf = withMushafPresentation(base)
        let withSheets = withMushaf
            .modifier(rootSheetHost(coordinator: sheetCoordinator))
            .sheet(isPresented: $showAdhkarModal) {
                adhkarSheetContent
            }
            .sheet(isPresented: $showRecitersModal) {
                recitersSheetContent
            }
            .sheet(item: $shareCardVerse) { verseKey in
                shareCardSheetContent(for: verseKey)
            }
            .sheet(item: $coveredReciter) { push in
                coveredReciterSheet(push)
            }
        let withChromeSync = withSheets
            .onChange(of: selectedTab) { _, newTab in
                visitedTabs.insert(newTab)
                #if os(iOS)
                if language.isRTL {
                    directionSyncRevision &+= 1
                    BayaanUIKitDirectionSync.syncActiveWindows(isRTL: true)
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
            .onChange(of: showFullPlayer) { _, _ in
                syncKeyboardShortcutLayers()
            }
            .onChange(of: whatsNewController.isPresented) { _, _ in
                syncKeyboardShortcutLayers()
            }
            .onChange(of: showMushafModal) { _, isOpen in
                BayaanOrientationPolicy.shared.setMushafPresented(isOpen)
                sheetCoordinator.activeChildCoordinator = isOpen ? mushafSheetCoordinator : nil
                if isOpen {
                    readerUnderPlayer = false
                    saveLastRead(page: currentPage)
                    #if os(iOS)
                    // Dismiss any active keyboard (e.g. iPad Search) so it never floats over Mushaf (`RC-13`).
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    #endif
                } else {
                    mushafSheetCoordinator.dismissAll()
                    mushafDeepLinkTarget = nil
                    mushafShareCardVerse = nil
                    transientDeepLinkTheme = nil
                    transientDeepLinkRewayah = nil
                }
                if hasEvaluatedColdMushafRestore {
                    settingsStore.lastScreenWasMushaf = isOpen || readerUnderPlayer
                }
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isOpen {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
        let withOverlaySync = withPlayerSurfaceSync(withChromeSync)
            .onChange(of: sheetCoordinator.hasActiveSheet) { _, isActive in
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isActive {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
            .onChange(of: mushafSheetCoordinator.hasActiveSheet) { _, isActive in
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isActive {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
            .onChange(of: homeRoute) { _, _ in
                reciterAboveHomeRoute = nil
                #if os(iOS)
                if language.isRTL {
                    directionSyncRevision &+= 1
                    BayaanUIKitDirectionSync.syncActiveWindows(isRTL: true)
                }
                #endif
            }
            .onChange(of: showAdhkarModal) { _, isOpen in
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isOpen {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
            .onChange(of: showRecitersModal) { _, isOpen in
                syncKeyboardShortcutLayers()
                #if os(iOS)
                if isOpen {
                    Task { @MainActor in
                        await Task.yield()
                        BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                    }
                }
                #endif
            }
        let withPlaybackSync = withOverlaySync
            .onChange(of: player.currentPlaybackStatus) { _, _ in
                widgetSyncBridge.scheduleSync(changedKinds: [.continueListening, .listeningAccessory, .bayaanNow])
                carController.notifyPlaybackChanged()
                syncKeyboardShortcutLayers()
            }
            .onChange(of: player.activeChannel) { _, newChannel in
                if newChannel == .adhkar && showFullPlayer {
                    closeFullPlayer(immediate: true)
                }
            }
            .onChange(of: player.currentTrackSummary?.id) { _, _ in
                if showFullPlayer && (player.activeChannel == .adhkar || player.currentTrackSummary?.source == .adhkar) {
                    closeFullPlayer(immediate: true)
                }
                widgetSyncBridge.scheduleSync(changedKinds: [.continueListening, .recentlyPlayed, .listeningAccessory, .bayaanNow])
                carController.notifyPlaybackChanged()
                syncKeyboardShortcutLayers()
            }
            .onChange(of: player.currentRepeatMode) { _, _ in
                syncKeyboardShortcutLayers()
            }
            .onChange(of: player.currentQueueIndex) { _, _ in
                syncKeyboardShortcutLayers()
            }
            .onChange(of: player.currentQueueLen) { _, _ in
                syncKeyboardShortcutLayers()
            }
        let withReadingSync = withPlaybackSync
            .onChange(of: currentPage) { _, newPage in
                if showMushafModal {
                    saveLastRead(page: newPage)
                }
                widgetSyncBridge.scheduleSync(changedKinds: [.continueReading, .bayaanNow], delayMilliseconds: 400)
            }
            .onChange(of: settingsStore.readingTheme) { _, _ in
                widgetSyncBridge.scheduleSync(changedKinds: nil, delayMilliseconds: 200)
            }
            .onChange(of: osColorScheme) { _, newScheme in
                settingsStore.syncReadingThemeForSystemAppearance(systemIsDark: newScheme == .dark)
            }
        let withStartup = withReadingSync
            .onAppear {
                #if os(iOS)
                BayaanUIKitDirectionSync.syncActiveWindows(isRTL: language.isRTL)
                #endif
                RootWindowTracker.shared.opened(windowID)
                networkMonitor.startIfNeeded()
                AdhkarPlaybackCoordinator.shared.bindGlobalPlayer(player, engine: engine)
                BayaanOrientationPolicy.shared.setMushafPresented(showMushafModal)
                settingsStore.syncReadingThemeForSystemAppearance(systemIsDark: osColorScheme == .dark)

                widgetSyncBridge.startObserving()
                routeWidgetDeepLinksToThisWindow()
                widgetSyncBridge.sendPendingEvents(to: analyticsCoordinator)

                syncKeyboardShortcutLayers()
                analyticsCoordinator.syncConsentToSDK()
                sendDownloadEvents()
                _ = widgetSyncBridge.drainPendingEvents()

                if let resolved = pendingResolvedDeepLink {
                    applyResolvedDeepLink(resolved)
                    pendingResolvedDeepLink = nil
                } else if let dest = pendingDeepLink {
                    applyDeepLink(dest)
                    pendingDeepLink = nil
                }
                // Restore last paused Quran MiniPlayer/queue/position on cold launch whenever
                // neither a deep link nor another audio channel already started playback.
                player.restorePersistedSessionIfNeeded()
                scheduleColdLaunchMushafRestoreIfNeeded()
            }
            .task {
                if forceShowWhatsNew {
                    let firstLaunchPages = engine.settingsWhatsNewFilterPages(lastSeenVersion: nil)
                    if !firstLaunchPages.isEmpty {
                        whatsNewController.show(pages: firstLaunchPages)
                    } else {
                        whatsNewController.showAllPages()
                    }
                } else if showOnboarding {
                    whatsNewController.evaluateOnLaunch()
                }
            }
        let withSceneSync = withStartup
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .inactive || newPhase == .background {
                    player.flushListeningProgress()
                    AdhkarPlaybackCoordinator.shared.saveLivePosition(engine: engine, player: player)
                }
                if newPhase == .active {
                    dropExpiredAdhkarSession()
                }
                analyticsCoordinator.handleScenePhase(newPhase)
            }
            .onChange(of: settingsStore.analyticsConsent) { _, _ in
                analyticsCoordinator.syncConsentToSDK()
                _ = widgetSyncBridge.drainPendingEvents()
            }
            .onDisappear {
                coldLaunchRestoreTask?.cancel()
                coldLaunchRestoreTask = nil
                sheetCoordinator.activeChildCoordinator = nil
                releaseWindowHandlers()
            }
            .background {
                RootWindowTakeoverView(windowID: windowID) {
                    routeWidgetDeepLinksToThisWindow()
                    syncKeyboardShortcutLayers()
                }
            }
        return withSceneSync
            .onChange(of: hydrationRevision) { _, _ in
                discardParkedPlayer()
                if let reciters = try? engine.listRecitersSortedByName(arabic: false) {
                    BayaanAssetResolver.shared.registerReciters(reciters)
                }
                AdhkarLayoutSettingsStore.shared.resetAndRehydrate(engine: engine, language: settingsStore.language)
                AdhkarPlaybackCoordinator.shared.refreshAfterHydration(engine: engine)
                AdhkarPlaybackCoordinator.shared.bindGlobalPlayer(player, engine: engine)
                widgetSyncBridge.scheduleSync(delayMilliseconds: 300)
                carController.scheduleRefresh(delayMilliseconds: 600)
            }
            .onChange(of: pendingResolvedDeepLink) { _, resolved in
                guard let resolved else { return }
                applyResolvedDeepLink(resolved)
                pendingResolvedDeepLink = nil
            }
            .onChange(of: pendingDeepLink) { _, dest in
                guard let dest else { return }
                applyDeepLink(dest)
                pendingDeepLink = nil
            }
    }

    /// Apart from the chain above so that the type checker can still solve it.
    private func withPlayerSurfaceSync<Content: View>(_ base: Content) -> some View {
        base
            .onChange(of: coveredReciter?.id) { _, reciterId in
                if reciterId != nil {
                    sheetCoordinator.activeChildCoordinator = reciterSheetCoordinator
                } else {
                    reciterSheetCoordinator.dismissAll()
                    // A verse opened from the sheet may already have handed the slot to the reader.
                    if sheetCoordinator.activeChildCoordinator === reciterSheetCoordinator {
                        sheetCoordinator.activeChildCoordinator = nil
                    }
                }
                syncKeyboardShortcutLayers()
            }
            .onChange(of: collectionResetToken) { _, _ in
                tabReciters[.collection] = nil
            }
            .onChange(of: keepsParkedPlayer) { _, keeps in
                if !keeps { discardParkedPlayer() }
            }
            .onChange(of: shownReaderPage, initial: true) { _, page in
                mushafReading.show(page.map { readingPage($0) })
            }
    }

    /// The page of the reader while it is on screen or under the full player, where RN keeps it mounted.
    private var shownReaderPage: UInt16? {
        let isOpen = showMushafModal || readerUnderPlayer || selectedTab == .mushaf || selectedTab == .hifz
        return isOpen ? currentPage : nil
    }

    private func readingPage(_ page: UInt16) -> MushafReadingAnalytics.Page {
        let surah = MushafMetadata.primarySurahForPage(page, surahs: engine.surahs(), script: script)
        return MushafReadingAnalytics.Page(
            number: Int(page),
            surahId: Int(surah?.id ?? 1),
            juzNumber: Int(MushafMetadata.juzForPage(page, script: script))
        )
    }

    private func routeWidgetDeepLinksToThisWindow() {
        widgetSyncBridge.onDeepLinkRoute = { dest in
            applyDeepLink(dest)
        }
    }

    /// Removes what the closing root view put into shared objects. The network monitor and the
    /// widget bridge keep running: a root view that replaced this one, and playback commands that
    /// arrive with no window open, still need them.
    private func releaseWindowHandlers() {
        mushafReading.show(nil)
        widgetSyncBridge.onDeepLinkRoute = nil
        let registry = BayaanKeyCommandRegistry.shared
        registry.removeLayer(.appBase)
        registry.removeLayer(.tabletSidebar)
        registry.removeLayer(.player)
        // The reader layer may belong to the Mushaf of a root view that replaced this one.
        if showMushafModal {
            registry.removeLayer(.reader)
        }
        RootWindowTracker.shared.closed(windowID)
    }

    /// `downloadStore.ts` `setDownloading` and `addDownload`.
    private func sendDownloadEvents() {
        downloadExecutor.onSurahDownloadStarted = { spec in
            guard let surah = Self.surahDownload(spec) else { return }
            BayaanAnalytics.track(.downloadStarted(surahId: surah.surahId, reciterId: surah.reciterId))
        }
        downloadExecutor.onFileCommitted = { spec, fileURL in
            guard let surah = Self.surahDownload(spec) else { return }
            let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
            let bytes = attributes?[.size] as? Int ?? 0
            BayaanAnalytics.track(
                .downloadCompleted(surahId: surah.surahId, reciterId: surah.reciterId, fileSizeBytes: bytes)
            )
        }
    }

    /// Nil for a download that is not a surah recitation.
    nonisolated static func surahDownload(_ spec: DownloadSpecModel) -> (surahId: Int, reciterId: String)? {
        guard spec.kind == .surahAudio,
              let json = try? JSONSerialization.jsonObject(with: Data(spec.metadataJson.utf8)) as? [String: Any],
              let reciterId = json["reciter_id"] as? String,
              let surah = json["surah"] as? Int
        else { return nil }
        return (surah, reciterId)
    }

    private func dropExpiredAdhkarSession() {
        let adhkar = AdhkarPlaybackCoordinator.shared
        guard adhkar.session != nil else { return }
        adhkar.dropStaleSession(engine: engine, player: player)
        if adhkar.session == nil {
            widgetSyncBridge.scheduleSync(delayMilliseconds: 300)
        }
    }
}
