import BayaanCoreModels
import SwiftUI
#if os(iOS)
import UIKit
#endif

extension BayaanRootView {
    func applyDeepLink(_ dest: BayaanDeepLinkDestination) {
        applyResolvedDeepLink(BayaanResolvedDeepLink(destination: dest))
    }

    private func applyThemeHint(_ mode: ReadingThemeMode) {
        // Apply shared-link theme hints strictly via transient reader state without ever mutating
        // `settingsStore.readingTheme`, `themeMode`, or `user.db` (`RC-12`, `D4-27`).
        transientDeepLinkTheme = Self.resolveTransientReadingTheme(
            for: mode,
            currentPersisted: settingsStore.readingTheme,
            engine: engine
        )
    }

    func scheduleColdLaunchMushafRestoreIfNeeded() {
        guard !hasEvaluatedColdMushafRestore else { return }
        if hasReceivedColdRestoreCancellingLink
            || BayaanLaunchLinkTracker.hasColdLaunchLink
            || pendingResolvedDeepLink != nil
            || pendingDeepLink != nil
        {
            hasEvaluatedColdMushafRestore = true
            return
        }
        coldLaunchRestoreTask?.cancel()
        coldLaunchRestoreTask = Task { @MainActor in
            // Defer cold-launch Mushaf restoration briefly past SwiftUI's initial `.onOpenURL` /
            // `.onContinueUserActivity` delivery turn so incoming launch links are never covered
            // by a restored Mushaf `.fullScreenCover` (`[M9-M5]`).
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            evaluateColdLaunchMushafRestoreIfNeeded()
        }
    }

    private func evaluateColdLaunchMushafRestoreIfNeeded() {
        guard !hasEvaluatedColdMushafRestore else { return }
        hasEvaluatedColdMushafRestore = true
        guard !hasReceivedColdRestoreCancellingLink,
              !BayaanLaunchLinkTracker.hasColdLaunchLink,
              pendingResolvedDeepLink == nil,
              pendingDeepLink == nil,
              !showMushafModal,
              !showFullPlayer,
              settingsStore.lastScreenWasMushaf
        else {
            return
        }
        currentPage = max(1, min(script.totalPages, settingsStore.lastReadPage))
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            showMushafModal = true
        }
    }

    @discardableResult
    private func dismissMushafIfNeededForNonMushafDeepLink() -> Bool {
        coldLaunchRestoreTask?.cancel()
        coldLaunchRestoreTask = nil
        hasReceivedColdRestoreCancellingLink = true
        hasEvaluatedColdMushafRestore = true
        readerUnderPlayer = false
        settingsStore.lastScreenWasMushaf = false
        let wasOpen = showMushafModal
        if wasOpen {
            mushafSheetCoordinator.dismissAll()
            showMushafModal = false
        }
        return wasOpen
    }

    func applyResolvedDeepLink(_ resolved: BayaanResolvedDeepLink) {
        if resolved.cancelsColdMushafRestore {
            coldLaunchRestoreTask?.cancel()
            coldLaunchRestoreTask = nil
            hasReceivedColdRestoreCancellingLink = true
            hasEvaluatedColdMushafRestore = true
        }
        if RootLinks.isConsumedShare(
            resolved.destination,
            hasPending: { collectionStore.hasPendingShareExtensionHandoff() }
        ) {
            return
        }
        if RootLinks.isUnknownRecitation(
            resolved.destination,
            hasReciter: { resolvedCatalogReciter(idOrSlug: $0).found }
        ) {
            return
        }
        // Dismiss any active root modal sheets so incoming deep links never collide or hide behind stale overlays (`D4-02`).
        sheetCoordinator.dismissAll()
        showAdhkarModal = false
        showRecitersModal = false
        coveredReciter = nil
        shareCardVerse = nil
        mushafShareCardVerse = nil

        let previousTransientTheme = transientDeepLinkTheme
        let previousTransientRewayah = transientDeepLinkRewayah
        transientDeepLinkTheme = nil
        transientDeepLinkRewayah = nil

        if let themeHint = resolved.themeHint {
            applyThemeHint(themeHint == .dark ? .dark : .light)
        }
        if let rewayahHint = resolved.rewayahHint {
            // Apply shared-link rewayah hint strictly via transient reader state without clobbering persisted preferences (`RC-12`, `D4-27`).
            transientDeepLinkRewayah = rewayahHint
        }

        switch resolved.destination {
        case .home:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            homeRoute = nil
            selectedTab = .home
        case .surahs:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedTab = .surahs
        case .search:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            // Only the keyboard command puts the cursor in the field (`TabletSidebar.tsx`).
            selectedTab = .search
        case .collection:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            returnToFirstScreen(of: .collection)
            selectedTab = .collection
        case .collectionDownloads:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedTab = .collection
            selectedTabletCollectionCategory = .downloads
            collectionInitialCategory = .downloads
            collectionResetToken &+= 1
        case .collectionPlaylists:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedTab = .collection
            selectedTabletCollectionCategory = .playlists
            collectionInitialCategory = .playlists
            collectionResetToken &+= 1
        case .settings:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            returnToFirstScreen(of: .settings)
            selectedTab = .settings
        case .player:
            openPlayerFromLink()
        case let .mushaf(page, edition):
            if showFullPlayer { closeFullPlayer(immediate: true) }
            if resolved.themeHint == nil, let edition {
                let lowered = edition.lowercased()
                if lowered == "dark" {
                    applyThemeHint(.dark)
                } else if lowered == "light" {
                    applyThemeHint(.light)
                }
            }
            let parsedAnchor = resolved.anchor.flatMap { MushafReaderView.parseAnchor($0) }
            let anchoredVerse = parsedAnchor?.verseKey
            let resolvedFocusWord = resolved.focusWord ?? parsedAnchor?.wordPosition
            let targetPage: UInt16? = page.map { UInt16(min(max(1, $0), Int(script.totalPages))) }
                ?? anchoredVerse.flatMap { try? engine.pageForVerse(script: script, verseKey: $0) }
            if let targetPage {
                currentPage = targetPage
            }
            mushafDeepLinkTarget = MushafDeepLinkTarget(
                page: targetPage,
                verseKey: anchoredVerse,
                anchor: resolved.anchor,
                focusWord: resolvedFocusWord,
                rewayahHint: resolved.rewayahHint
            )
            if showMushafModal
                && (transientDeepLinkTheme != previousTransientTheme || transientDeepLinkRewayah != previousTransientRewayah)
            {
                transientDeepLinkRevision &+= 1
            }
            #if os(iOS)
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            #endif
            // Single-instance Mushaf reuse: update `currentPage` / `mushafDeepLinkTarget` in-place if already presented.
            showMushafModal = true
        case let .quran(surah, ayah):
            if surah >= 1, surah <= 114 {
                if showFullPlayer { closeFullPlayer(immediate: true) }
                let targetVerse = VerseKey(surah: UInt16(surah), ayah: UInt16(max(1, ayah ?? 1)))
                let resolvedPage = try? engine.pageForVerse(script: script, verseKey: targetVerse)
                rememberAskedSurah(targetVerse.surah, page: resolvedPage)
                if let resolvedPage {
                    currentPage = resolvedPage
                }
                mushafDeepLinkTarget = MushafDeepLinkTarget(
                    page: resolvedPage,
                    verseKey: RootLinks.readerVerse(
                        targetVerse,
                        asSurahStart: ayah == nil,
                        page: resolvedPage,
                        readingMode: settingsStore.readingMode
                    ),
                    anchor: resolved.anchor,
                    focusWord: resolved.focusWord,
                    rewayahHint: resolved.rewayahHint,
                    surahId: ayah == nil ? targetVerse.surah : nil
                )
                if showMushafModal
                    && (transientDeepLinkTheme != previousTransientTheme || transientDeepLinkRewayah != previousTransientRewayah)
                {
                    transientDeepLinkRevision &+= 1
                }
                #if os(iOS)
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                #endif
                showMushafModal = true
            }
        case let .adhkar(category, dhikrId):
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            selectedAdhkarCategoryId = category
            selectedAdhkarDhikrId = dhikrId
            if slots.homeView != nil {
                showAdhkarModal = true
            } else {
                deepLinkNavigationNonce &+= 1
                selectedTab = .home
                homeRoute = .adhkar(
                    categoryId: category,
                    dhikrId: dhikrId,
                    openSaved: category == "saved",
                    navigationNonce: deepLinkNavigationNonce,
                    focusesDhikrInList: resolved.focusesDhikrInList
                )
            }
        case .adhkarPlaying:
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            let target = resolveActiveAdhkarTarget()
            let listId = target?.listId
            let dhikrId = target?.dhikrId
            selectedAdhkarCategoryId = listId
            selectedAdhkarDhikrId = dhikrId
            if slots.homeView != nil {
                showAdhkarModal = true
            } else {
                deepLinkNavigationNonce &+= 1
                selectedTab = .home
                homeRoute = .adhkar(
                    categoryId: listId,
                    dhikrId: dhikrId,
                    openSaved: listId == "saved",
                    navigationNonce: deepLinkNavigationNonce
                )
            }
        case let .reciter(slug, surah, rewayahFilter, timestampSec):
            dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            let trimmed = slug.trimmingCharacters(in: .whitespacesAndNewlines)
            if slots.homeView != nil || trimmed.isEmpty || trimmed == "browse" {
                selectedRawRewayatFilter = rewayahFilter
                if slots.homeView != nil {
                    showRecitersModal = true
                } else {
                    selectedTab = .home
                    homeRoute = .browseAllReciters(rewayahFilter)
                }
            } else {
                let resolvedReciter = resolvedCatalogReciter(idOrSlug: trimmed)
                deepLinkNavigationNonce &+= 1
                selectedTab = .home
                homeRoute = .reciterDetail(
                    resolvedReciter.reciter,
                    initialRewayatId: rewayahFilter,
                    initialSurahId: surah.map(UInt16.init),
                    initialTimestampSec: timestampSec,
                    isNotFoundSlug: !resolvedReciter.found,
                    navigationNonce: deepLinkNavigationNonce
                )
            }
        case let .shareExtensionHandoff(rawUrl):
            let wasMushafOpen = dismissMushafIfNeededForNonMushafDeepLink()
            if showFullPlayer { closeFullPlayer(immediate: true) }
            Task { @MainActor in
                let action = await collectionStore.pickupPendingShareExtensionImportsAsync(handoffUrl: rawUrl)
                openSharedImports(action, wasMushafOpen: wasMushafOpen)
            }
        case let .widgetAction(command):
            widgetSyncBridge.execute(command: command)
        case .devRecitationSpike:
            #if DEBUG
            showMushafModal = true
            #endif
        case .unknown:
            break
        }
    }

    /// `app/_layout.tsx` says it before the organize sheet opens.
    private var sharedFileNotice: AudioNoticeModel {
        AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: .done,
            title: BayaanLocalizedText.t(
                engine,
                "common:app.fileImported",
                language: language,
                en: "File imported",
                ar: "تم استيراد الملف"
            ),
            // Each share is a new notice, with its full time on screen.
            dedupeKey: "share-imported|\(UUID().uuidString)"
        )
    }

    private func openSharedImports(_ action: ShareExtensionPostImportActionModel, wasMushafOpen: Bool) {
        if case .none = action { return }
        // An Uploads list still mounted may have taken the count during the await, and the new token
        // below rebuilds it on iPad: hand the count to the list that stays.
        collectionStore.pendingShareExtensionAction = action
        switch action {
        case let .openOrganizeSheet(uploadId):
            selectedTab = .collection
            selectedTabletCollectionCategory = .uploads
            collectionInitialCategory = .uploads
            collectionResetToken &+= 1
            if let upload = collectionStore.uploads.first(where: { $0.id == uploadId }) {
                // The Uploads list would say it under the sheet, where nobody sees it.
                collectionStore.pendingShareExtensionAction = .none
                let presentOrganize: @MainActor () -> Void = {
                    player.postNotice(sharedFileNotice)
                    sheetCoordinator.present(
                        .organizeRecitation(
                            upload: upload,
                            onSaved: nil,
                            onDeleted: {
                                player.purgeDeletedUploads(
                                    uploadIds: [upload.id],
                                    filePaths: [collectionStore.localURL(for: upload).path]
                                )
                            }
                        ),
                        replaceActive: true
                    )
                }
                if wasMushafOpen {
                    // Allow UIKit to finish dismissing Mushaf `.fullScreenCover` before presenting `.sheet`.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        presentOrganize()
                    }
                } else {
                    presentOrganize()
                }
            }
        case .navigateToUploadsList:
            selectedTab = .collection
            selectedTabletCollectionCategory = .uploads
            collectionInitialCategory = .uploads
            collectionResetToken &+= 1
        case .none:
            break
        }
    }
}
