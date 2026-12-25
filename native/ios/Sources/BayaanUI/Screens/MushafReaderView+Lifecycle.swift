import BayaanCoreModels
import SwiftUI

extension MushafReaderView {
    func applyLifecycleAndSyncModifiers<V: View>(
        _ content: V,
        marks: [RecitationMistakeSelection]
    ) -> some View {
        let withLifecycle = content
            .onAppear {
                handleReaderAppear()
            }
            .onDisappear {
                handleReaderDisappear()
            }
            .onChange(of: deepLinkTarget?.id) { _, _ in
                if let target = deepLinkTarget {
                    // The root closes the sheets of the coordinator; this one is the reader's own.
                    showQuickJump = false
                    openDeepLink(target)
                }
            }
            .onChange(of: store.orientationLock) { _, nextLock in
                BayaanOrientationPolicy.shared.setMushafOrientationLock(nextLock)
            }
        let withKeyboardSync = withLifecycle
            .onChange(of: isDualSpreadVisible) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: showQuickJump) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: store.isSearchMode) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: store.isImmersive) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: sheetCoordinator?.hasActiveSheet ?? false) { _, _ in
                syncReaderKeyboardLayer()
            }
        let base = withKeyboardSync
            .onChange(of: store.selectedHit?.id) { _, _ in
                if let hit = store.selectedHit, let coordinator = sheetCoordinator {
                    presentVerseActionsThroughCoordinator(hit: hit, coordinator: coordinator)
                }
                syncReaderKeyboardLayer()
            }
            .onChange(of: store.activeRecitationMistake?.id) { _, _ in
                if let mistake = store.activeRecitationMistake, let coordinator = sheetCoordinator {
                    presentRecitationMistakeThroughCoordinator(mistake: mistake, coordinator: coordinator)
                }
            }
            .onChange(of: store.showRecitationSummarySheet) { _, isShown in
                if isShown, let coordinator = sheetCoordinator {
                    presentRecitationSummaryThroughCoordinator(coordinator: coordinator)
                }
            }
            .onChange(of: store.activePracticeTarget?.id) { _, _ in
                if let target = store.activePracticeTarget, let coordinator = sheetCoordinator {
                    presentRecitationPracticeThroughCoordinator(target: target, coordinator: coordinator)
                }
            }
            .onChange(of: store.showWhichAyahSheet) { _, isShown in
                if isShown, let coordinator = sheetCoordinator {
                    presentWhichAyahThroughCoordinator(coordinator: coordinator)
                }
            }

        let withPageSync = base
            .onChange(of: currentPage) { _, externalPage in
                // A page set from outside is a jump: the place being read stays in Recent reads.
                if store.currentPage != externalPage {
                    store.jumpToPage(externalPage)
                }
            }
            .onChange(of: store.currentPage) { _, internalPage in
                if currentPage != internalPage {
                    currentPage = internalPage
                }
                hifzController?.setCurrentMushafPage(internalPage) { recitationPageAyat(internalPage) }
                syncReaderKeyboardLayer()
            }
            .onChange(of: script) { _, nextScript in
                let nextRenderer = MushafRenderer.from(script: nextScript)
                if store.renderer != nextRenderer {
                    _ = store.setRenderer(nextRenderer)
                }
            }
            .onChange(of: store.renderer) { _, nextRenderer in
                let activeScript = nextRenderer.settingsScript
                if script != activeScript {
                    script = activeScript
                }
            }
        let withSettingsSync = withPageSync
            .onChange(of: rewayah) { _, nextRewayah in
                if store.rewayah != nextRewayah {
                    store.setRewayah(nextRewayah)
                }
            }
            .onChange(of: store.rewayah) { _, internalRewayah in
                if rewayah != internalRewayah && store.rewayahFallbackFrom == nil {
                    rewayah = internalRewayah
                }
                if internalRewayah != .hafs && isRecitationListening {
                    handleStopRecitation()
                }
            }
            .onChange(of: themeMode) { _, nextMode in
                // Preserve explicit 14-theme choices (e.g. `.sage`, `.rose`, `.darkSepia`, `.charcoal`, `.trueBlackOled`)
                // whenever `store.readingThemeId` already matches `nextMode` or its light/dark polarity.
                guard store.readingThemeId.mappedThemeMode != nextMode else { return }
                let targetIsDark = (nextMode == .dark)
                guard store.readingThemeId.isDark != targetIsDark else { return }
                let persistedId: String? = (try? engine.getAppSettings()).map {
                    targetIsDark ? $0.darkReadingThemeId : $0.readingThemeId
                }
                if let persistedId,
                   let candidate = ReadingThemeId.fromId(persistedId),
                   candidate.isDark == targetIsDark {
                    store.setReadingTheme(candidate)
                } else {
                    store.setReadingTheme(ReadingThemeId.defaultFor(nextMode))
                }
            }
            .onChange(of: initialReadingMode) { _, nextMode in
                if let nextMode, store.readingMode != nextMode {
                    store.setReadingMode(nextMode)
                }
            }
            .onChange(of: store.readingMode) { _, nextMode in
                onReadingModeChanged?(nextMode)
            }
        let withRecitationSettings = withSettingsSync
            .onChange(of: isFullPlayerPresented) { _, _ in
                syncReaderKeyboardLayer()
            }
            .onChange(of: store.recitationHideText) { _, hideText in
                if isRecitationListening {
                    hifzController?.setHideText(hideText)
                }
            }
            .onChange(of: store.recitationCheckMistakes) { _, enabled in
                hifzController?.setCheckMistakesEnabled(enabled)
            }
            .onChange(of: store.recitationMistakeHaptics) { _, enabled in
                hifzController?.setMistakeHapticsEnabled(enabled)
            }
        let withRecitationEvents = withRecitationSettings
            .onChange(of: hifzController?.uiState.showSummarySheet ?? false) { _, shouldShow in
                if shouldShow {
                    store.openRecitationSummary(initialTab: .currentTake)
                }
            }
            .onChange(of: hifzController?.uiState.errorMessage) { _, errorMessage in
                showRecitationError(errorMessage)
            }
            .onChange(of: marks) { _, latestMarks in
                recitationAnnouncer.announceNewMarks(
                    latestMarks,
                    isTakeActive: isRecitationListening,
                    engine: engine,
                    language: language
                )
            }
            .onChange(of: isRecitationListening) { wasListening, nowListening in
                if wasListening && !nowListening {
                    recitationAnnouncer.reset()
                }
            }
        return withRecitationEvents
            .onChange(of: playingRecitationId, initial: true) { _, _ in
                observeActiveTrackRewayahChange()
            }
            .onChange(of: store.activePlayingVerse) { _, nextVerse in
                store.followActivePlayingVersePageIfNeeded(nextVerse)
            }
            // A resume changes no verse: back to the page being recited (`useMushafAutoPageTurn.ts`).
            .onChange(of: store.isAudioPlaying) { _, isPlaying in
                if isPlaying {
                    store.followActivePlayingVersePageIfNeeded(store.activePlayingVerse)
                }
            }
    }

    /// Microphone access that is off asks for Settings; every other failure is a notice.
    private func showRecitationError(_ errorMessage: String?) {
        guard let errorMessage, !errorMessage.isEmpty else { return }
        if hifzController?.uiState.isPermissionError == true {
            micOffMessage = errorMessage
            return
        }
        let title = RecitationL10n.tr(
            "reader:recitation.stoppedTitle",
            engine: engine,
            language: language,
            en: "Recitation stopped",
            ar: "توقفت المتابعة"
        )
        store.showToast(title: title, message: errorMessage, preset: .error)
    }

    private var micOffAlert: MicOffAlert {
        MicOffAlert(message: $micOffMessage, engine: engine, language: language) {
            SettingsExternalLinkOpener.openSystemAppSettings(openURL: openURL)
        }
    }

    /// What the reader tells its host and the user about the store's state.
    func applyStoreReportModifiers<V: View>(_ content: V) -> some View {
        content
            // A rewayah whose words are missing is shown as Hafs and stays the saved one.
            .onChange(of: store.missingTextRewayah, initial: true) { _, failed in
                if let failed {
                    store.recordRewayahStartupFallback(from: failed)
                }
            }
            // Keep Hafs ends the fallback: the host takes over what the reader shows.
            .onChange(of: store.rewayahFallbackFrom) { _, failed in
                if failed == nil && rewayah != store.rewayah {
                    rewayah = store.rewayah
                }
            }
            .onChange(of: store.headerSurahId, initial: true) { _, _ in
                reportShownSurah()
            }
            .onChange(of: store.currentPage) { _, _ in
                reportShownSurah()
            }
            .onChange(of: catalogRevision) { _, _ in
                store.reloadReciterCatalogIfLoaded()
                store.reloadEditions()
            }
            .modifier(micOffAlert)
            .modifier(MushafPlaybackNoticeObserver(store: store, isToolbarShown: isToolbarShown, language: language))
    }

    /// The bottom toolbar is on screen with its player buttons (`readerCoreSurface`).
    private var isToolbarShown: Bool {
        store.isChromeVisible && !store.isImmersive && !store.isSearchMode && !isRecitationListening
    }

    private func reportShownSurah() {
        if let surahId = store.headerSurahId {
            onShownSurahChange?(store.currentPage, surahId)
        }
    }

    private func handleReaderDisappear() {
        store.cancelPendingWork()
        BayaanKeyCommandRegistry.shared.removeLayer(.reader, owner: keyboardLayerOwner)
        BayaanKeyCommandRegistry.shared.setVerseActionsSuppression(active: false)
        BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        guard MushafReaderOwnership.release(keyboardLayerOwner) else { return }
        store.releaseKeepScreenOn()
        BayaanOrientationPolicy.shared.setMushafOrientationLock(.auto)
        hifzController?.handleDidLeaveMushaf()
    }

    /// Opens a link; one from the full player's Repeat then opens the playback options.
    private func openDeepLink(_ target: MushafDeepLinkTarget) {
        store.openLink(target)
        if store.preparePlayerOptions(target) {
            presentMushafAudioOptionsSheet()
        }
    }

    private func handleReaderAppear() {
        store.hydrateCatalogAndSettingsIfNeeded()
        store.applyKeepScreenOn()
        store.refreshAnnotations()
        store.syncPreferredReciter()
        store.onPageSettled(currentPage)
        hifzController?.setCurrentMushafPage(store.currentPage) { recitationPageAyat(store.currentPage) }
        if let deepLinkTarget {
            openDeepLink(deepLinkTarget)
        } else if let highlightVerse = initialHighlightVerse {
            store.openLink(MushafDeepLinkTarget(verseKey: highlightVerse, focusWord: initialFocusWord))
        }
        MushafReaderOwnership.take(keyboardLayerOwner)
        BayaanOrientationPolicy.shared.setMushafOrientationLock(store.orientationLock)
        hifzController?.setCheckMistakesEnabled(store.recitationCheckMistakes)
        hifzController?.setMistakeHapticsEnabled(store.recitationMistakeHaptics)
        hifzController?.handleDidEnterMushaf()
        // A take outlives a reader rebuilt by a link, which may show a rewayah it cannot follow.
        if !store.isRecitationAvailable && isRecitationListening {
            handleStopRecitation()
        }
        wireRecitationAutoPageTurn()
        syncReaderKeyboardLayer()
        store.followActivePlayingVersePageIfNeeded(store.activePlayingVerse)
        #if DEBUG
        applyDebugRecitationSheetLaunchArgIfPresent()
        #endif
    }
}

/// "Microphone is off", with the way to Settings (`components/mushaf/RecitationMicButton.tsx`).
private struct MicOffAlert: ViewModifier {
    @Binding var message: String?
    let engine: any BayaanEngineProtocol
    let language: LanguageCode
    let openSettings: () -> Void

    func body(content: Content) -> some View {
        content.alert(title, isPresented: isPresented) {
            Button(notNow, role: .cancel) {}
            Button(open) { openSettings() }
        } message: {
            Text(message ?? "")
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }

    private var title: String {
        tr("reader:recitation.micOffTitle", en: "Microphone is off", ar: "الميكروفون غير مفعّل")
    }

    private var notNow: String {
        tr("reader:recitation.notNow", en: "Not now", ar: "ليس الآن")
    }

    private var open: String {
        tr("reader:recitation.openSettings", en: "Open Settings", ar: "فتح الإعدادات")
    }

    private func tr(_ key: String, en: String, ar: String) -> String {
        RecitationL10n.tr(key, engine: engine, language: language, en: en, ar: ar)
    }
}
