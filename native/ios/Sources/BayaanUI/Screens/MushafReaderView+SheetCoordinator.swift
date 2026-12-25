import BayaanCoreModels
import SwiftUI

extension MushafReaderView {
    func presentMushafSettingsSheet() {
        if let coordinator = sheetCoordinator {
            coordinator.present(
                .mushafLayout(
                    store: store,
                    hifzController: hifzController,
                    onOpenRecitationModels: hifzController != nil ? {
                        pendingStartAfterDownload = false
                        presentRecitationIntroSheet()
                    } : nil,
                    onSyncThemeMode: { mappedMode in
                        themeMode = mappedMode
                    },
                    onSyncReadingTheme: onSyncReadingTheme
                )
            )
        } else {
            showSettings = true
        }
    }

    func presentMushafAudioOptionsSheet() {
        if let coordinator = sheetCoordinator {
            coordinator.present(.mushafPlayerOptions(store: store), replaceActive: coordinator.activeSheet != nil)
        } else {
            showAudioOptions = true
        }
    }

    /// Play from Here of Which Ayah, to the end of the surah. Without a reciter chosen for the reader the
    /// playback options ask for one first (`openAt`, `WhichAyahSheet.tsx`).
    func playFoundAyah(_ verseKey: VerseKey) {
        guard store.rewayah == .hafs else { return }
        guard MushafReaderPlaybackRules.hasChosenReciter(in: engine) else {
            store.pendingPlaybackStart = PendingPlaybackStart(verseKey: verseKey, unit: nil)
            presentMushafAudioOptionsSheet()
            return
        }
        store.playMushafSelection(startVerse: verseKey)
    }

    /// Listen to This Ayah of a recitation mistake. Without a reciter chosen for the reader the playback
    /// options ask for one once the sheet has closed (`playAyah`, `RecitationMistakeSheet.tsx`).
    func listenToAyah(_ verseKey: VerseKey) {
        guard MushafReaderPlaybackRules.hasChosenReciter(in: engine) else {
            store.pendingPlaybackStart = PendingPlaybackStart(verseKey: verseKey, unit: nil)
            opensPlaybackOptionsNext = true
            return
        }
        store.playMushafSelection(startVerse: verseKey, endVerse: verseKey)
    }

    func presentAmbientSheet() {
        if let coordinator = sheetCoordinator {
            coordinator.present(
                .ambientSounds(
                    mixer: ambientMixer,
                    isMainActivelyPlaying: { store.isAudioPlaying }
                ),
                onDismiss: {
                    ambientMixer.stopSamplingIfMainIdle(isMainActivelyPlaying: store.isAnyRecitationPlaying)
                }
            )
        } else {
            showAmbientSheet = true
        }
    }

    func presentRecitationIntroSheet() {
        guard let ctrl = hifzController else { return }
        if let coordinator = sheetCoordinator {
            coordinator.present(
                .recitationIntro(
                    controller: ctrl,
                    onConfirmDownloadAndStart: {
                        handleConfirmRecitationModelDownload(ctrl: ctrl, dismissHandler: {
                            // Another sheet may be open by the time the download ends.
                            if coordinator.activeSheetId == .recitationIntro {
                                coordinator.dismissActive()
                            }
                        })
                    },
                    onNotNow: {
                        pendingStartAfterDownload = false
                        coordinator.dismissActive()
                    }
                ),
                replaceActive: coordinator.activeSheet != nil,
                onDismiss: {
                    pendingStartAfterDownload = false
                }
            )
        } else {
            showTilawaDownloadSheet = true
        }
    }

    func handleConfirmRecitationModelDownload(
        ctrl: IosRecitationController,
        dismissHandler: @escaping @MainActor () -> Void
    ) {
        if ctrl.modelManager.refresh().isV1BundleReady {
            pendingStartAfterDownload = false
            dismissHandler()
            startPreparedFollowAlongOnCurrentPage(ctrl: ctrl)
        } else {
            let shouldAutoStart = pendingStartAfterDownload
            ctrl.startModelDownload(includeJudge: true, autoStartAfter: shouldAutoStart) {
                // The microphone was tapped again meanwhile: its sheet now offers to start reciting.
                if !shouldAutoStart && pendingStartAfterDownload { return }
                pendingStartAfterDownload = false
                dismissHandler()
                if shouldAutoStart {
                    startPreparedFollowAlongOnCurrentPage(ctrl: ctrl)
                }
            }
        }
    }

    func presentVerseActionsThroughCoordinator(
        hit: SelectedVerseHit,
        coordinator: BayaanSheetCoordinator
    ) {
        coordinator.present(
            .verseActions(
                verseKey: hit.verseKey,
                tappedWordPosition: hit.wordPosition,
                pageNumber: store.currentPage,
                studyService: store.dataSource,
                themeSpec: store.themeSpec,
                selectedTranslationIds: store.selectedTranslationIds,
                tajweedEnabled: store.effectiveTajweedEnabled,
                rewayah: store.rewayah,
                mushafScript: store.renderer.settingsScript,
                initialScreen: hit.initialScreen,
                wordStudyOnly: hit.wordStudyOnly,
                unitKeys: hit.unitKeys,
                hafsKeys: hit.hafsKeys,
                rangeLabel: hit.rangeLabel,
                onJumpToVerse: { target in
                    pendingJumpVerseTarget = target
                    coordinator.dismissActive()
                },
                onPlaySelection: { start, _ in
                    playSheetSelection(from: start)
                },
                onRepeatVerse: { vk in
                    repeatSheetSelection(from: vk, to: vk)
                },
                onRepeatRange: { start, end in
                    repeatSheetSelection(from: start, to: end)
                },
                onToggleTranslationEdition: { id in
                    store.toggleTranslationEdition(id)
                },
                onReorderTranslationEdition: { from, to in
                    store.reorderTranslationEdition(fromIndex: from, toIndex: to)
                },
                onShareVerseCard: onShareVerseCard,
                onTranslationsChanged: { ids in
                    store.applySavedTranslationIds(ids)
                },
                onOpenVerseWords: { target, positions in
                    pendingWordTarget = (target, positions.compactMap { UInt16(exactly: $0) })
                    coordinator.dismissActive()
                }
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.selectedHit = nil
                store.refreshAnnotations()
                showVerseAskedFromSheet()
            }
        )
    }

    func presentRecitationMistakeThroughCoordinator(
        mistake: RecitationMistakeSelection,
        coordinator: BayaanSheetCoordinator
    ) {
        coordinator.present(
            .recitationMistake(
                mark: mistake,
                controller: hifzController,
                studyService: store.dataSource,
                onListenToAyah: { listenToAyah($0) },
                onDismissMark: { mark in
                    hifzController?.dismissRecitationMark(mark)
                }
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.activeRecitationMistake = nil
                showVerseAskedFromSheet()
            }
        )
    }

    func presentRecitationSummaryThroughCoordinator(
        coordinator: BayaanSheetCoordinator
    ) {
        guard let ctrl = hifzController else { return }
        coordinator.present(
            .recitationSummary(
                controller: ctrl,
                initialSummary: nil,
                initialTab: store.recitationSummaryInitialTab,
                onShowVerse: { vk in
                    coordinator.dismissActive()
                    store.highlightSearchResult(verseKey: vk)
                },
                onRetryTarget: { target in
                    coordinator.dismissActive()
                    store.openPracticeTarget(target)
                }
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.showRecitationSummarySheet = false
                hifzController?.dismissSummarySheet()
            }
        )
    }

    func presentRecitationPracticeThroughCoordinator(
        target: PracticeTargetModel,
        coordinator: BayaanSheetCoordinator
    ) {
        guard let ctrl = hifzController else { return }
        coordinator.present(
            .recitationPractice(
                controller: ctrl,
                target: target,
                studyService: store.dataSource,
                autoStart: true
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.activePracticeTarget = nil
            }
        )
    }

    func presentWhichAyahThroughCoordinator(
        coordinator: BayaanSheetCoordinator
    ) {
        guard let ctrl = hifzController else { return }
        coordinator.present(
            .whichAyah(
                controller: ctrl,
                studyService: store.dataSource,
                isHafsMushaf: store.rewayah == .hafs,
                onOpenInMushaf: { vk, playFromHere in
                    coordinator.dismissActive()
                    store.highlightSearchResult(verseKey: vk)
                    if playFromHere { playFoundAyah(vk) }
                }
            ),
            replaceActive: coordinator.activeSheet != nil,
            onDismiss: {
                store.showWhichAyahSheet = false
            }
        )
    }
}
