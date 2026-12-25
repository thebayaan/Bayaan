import BayaanCoreModels
import SwiftUI

extension MushafReaderView {
    /// The toolbar's search and Command-F open with the cursor in the field; the title opens the lists.
    func openQuickJump(focusingSearch: Bool) {
        quickJumpFocusesSearch = focusingSearch
        if focusingSearch {
            quickJumpDetent = .large
        }
        showQuickJump = true
    }

    /// On iPad the search is the centred card of the other sheets (`TabletDialog`, `main.tsx`).
    @ViewBuilder
    private var quickJumpContent: some View {
        if MushafReaderLayout.isPad {
            let theme = store.themeSpec.chrome
            BayaanActionSheetContainer(
                backgroundColor: theme.background,
                textColor: theme.text,
                showDragIndicator: false,
                fixedHeightFraction: 1
            ) {
                QuickJumpSheetView(store: store, focusesSearch: $quickJumpFocusesSearch, closesWithIcon: true)
            }
        } else {
            QuickJumpSheetView(store: store, focusesSearch: $quickJumpFocusesSearch)
                .presentationDetents([.medium, .large], selection: $quickJumpDetent)
        }
    }

    func applyFallbackSheetModifiers<V: View>(_ content: V) -> some View {
        let resolvedLang: LanguageCode = language == .en ? store.language : language
        let resolvedReadingThemeID = BayaanReadingThemeID(rawValue: store.readingThemeId.rawValue) ?? .default
        let resolvedLayoutDirection: LayoutDirection = engine.isLanguageRTL(resolvedLang) ? .rightToLeft : .leftToRight
        let primary = content
            .sheet(isPresented: $showQuickJump) {
                quickJumpContent
                    .bayaanTheme(
                        readingTheme: resolvedReadingThemeID,
                        accent: bayaanTheme.primaryAccent,
                        language: resolvedLang,
                        appearanceMode: store.appearanceMode
                    )
                    .environment(\.bayaanLanguage, resolvedLang)
                    .environment(\.layoutDirection, resolvedLayoutDirection)
                    .preferredColorScheme(store.themeSpec.isDark ? .dark : .light)
            }
            .sheet(isPresented: sheetCoordinator == nil ? $showSettings : Binding<Bool>.constant(false)) {
                MushafSettingsSheetView(
                    store: store,
                    hifzController: hifzController,
                    onOpenRecitationModels: hifzController != nil ? {
                        showSettings = false
                        pendingStartAfterDownload = false
                        presentRecitationIntroSheet()
                    } : nil,
                    onSyncThemeMode: { mappedMode in
                        themeMode = mappedMode
                    },
                    onSyncReadingTheme: onSyncReadingTheme
                )
                .presentationDetents([.large])
            }
            .sheet(isPresented: sheetCoordinator == nil ? $showAudioOptions : Binding<Bool>.constant(false)) {
                MushafAudioOptionsSheetView(store: store)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: sheetCoordinator == nil ? $showAmbientSheet : Binding<Bool>.constant(false), onDismiss: {
                ambientMixer.stopSamplingIfMainIdle(isMainActivelyPlaying: store.isAnyRecitationPlaying)
            }) {
                NavigationStack {
                    AmbientSoundsPopoverContentView(
                        mixer: ambientMixer,
                        themeSpec: store.themeSpec.chrome,
                        onClose: { showAmbientSheet = false }
                    )
                    .background(store.themeSpec.chrome.background)
                    .navigationTitle(
                        RecitationL10n.tr(
                            "sheets:ambient.title",
                            engine: engine,
                            language: language,
                            en: "Ambient Sounds",
                            ar: "الأصوات المحيطة"
                        )
                    )
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(
                                RecitationL10n.tr(
                                    "common:actions.done",
                                    engine: engine,
                                    language: language,
                                    en: "Done",
                                    ar: "تم"
                                )
                            ) { showAmbientSheet = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }

        return primary
            // Sheet 1 of 5: Recitation Setup / Intro & Offline Model Manager (`recitation-intro`)
            .sheet(isPresented: sheetCoordinator == nil ? $showTilawaDownloadSheet : Binding<Bool>.constant(false), onDismiss: {
                pendingStartAfterDownload = false
            }) {
                if let ctrl = hifzController {
                    RecitationIntroSheetView(
                        controller: ctrl,
                        onConfirmDownloadAndStart: {
                            handleConfirmRecitationModelDownload(ctrl: ctrl, dismissHandler: { showTilawaDownloadSheet = false })
                        },
                        onNotNow: {
                            pendingStartAfterDownload = false
                            showTilawaDownloadSheet = false
                        },
                        engine: engine
                    )
                    .presentationDetents([.medium, .large])
                }
            }
            // Sheet 2 of 5: Recitation Mistake Sheet (`recitation-mistake`, single-tap `markAtChar`)
            .sheet(
                item: sheetCoordinator == nil ? $store.activeRecitationMistake : Binding<RecitationMistakeSelection?>.constant(nil),
                onDismiss: showVerseAskedFromSheet
            ) { mistake in
                RecitationMistakeSheetView(
                    mark: mistake,
                    controller: hifzController,
                    engine: engine,
                    studyService: store.dataSource,
                    onListenToAyah: { listenToAyah($0) },
                    onDismissMark: { mark in
                        hifzController?.dismissRecitationMark(mark)
                    }
                )
                .presentationDetents([.medium, .large])
            }
            // Sheet 3 of 5: Recitation Summary & History (`recitation-summary` + `RecitationLog` v4)
            .sheet(isPresented: sheetCoordinator == nil ? $store.showRecitationSummarySheet : Binding<Bool>.constant(false), onDismiss: {
                hifzController?.dismissSummarySheet()
            }) {
                if let ctrl = hifzController {
                    RecitationSummarySheetView(
                        controller: ctrl,
                        engine: engine,
                        initialTab: store.recitationSummaryInitialTab,
                        onShowVerse: { vk in
                            store.highlightSearchResult(verseKey: vk)
                        },
                        onRetryTarget: { target in
                            store.openPracticeTarget(target)
                        }
                    )
                    .presentationDetents([.medium, .large])
                }
            }
            // Sheet 4 of 5: Ayah Practice Sheet (`recitation-practice`)
            .sheet(item: sheetCoordinator == nil ? $store.activePracticeTarget : Binding<PracticeTargetModel?>.constant(nil)) { target in
                if let ctrl = hifzController {
                    RecitationPracticeSheetView(
                        controller: ctrl,
                        target: target,
                        engine: engine,
                        studyService: store.dataSource
                    )
                    .presentationDetents([.medium, .large])
                }
            }
            // Sheet 5 of 5: Which Ayah? Voice Identification Sheet (`which-ayah`)
            .sheet(isPresented: sheetCoordinator == nil ? $store.showWhichAyahSheet : Binding<Bool>.constant(false)) {
                if let ctrl = hifzController {
                    WhichAyahSheetView(
                        controller: ctrl,
                        engine: engine,
                        studyService: store.dataSource,
                        isHafsMushaf: store.rewayah == .hafs,
                        onOpenInMushaf: { vk, playFromHere in
                            store.highlightSearchResult(verseKey: vk)
                            if playFromHere { playFoundAyah(vk) }
                        }
                    )
                    .presentationDetents([.medium, .large])
                }
            }
            .sheet(
                item: sheetCoordinator == nil ? $store.selectedHit : Binding<SelectedVerseHit?>.constant(nil),
                onDismiss: handleSelectedHitDismiss
            ) { hit in
                makeVerseActionsSheet(for: hit)
            }
    }

    private func handleSelectedHitDismiss() {
        BayaanKeyCommandRegistry.shared.setVerseActionsSuppression(active: false)
        BayaanKeyCommandRegistry.shared.removeLayer(.wordStudy)
        store.refreshAnnotations()
        showVerseAskedFromSheet()
    }

    func playSheetSelection(from start: VerseKey) {
        if store.keepsSheetSelectionForReciterChoice(from: start) {
            opensPlaybackOptionsNext = true
        } else {
            store.playSheetSelection(from: start)
        }
    }

    func repeatSheetSelection(from start: VerseKey, to end: VerseKey) {
        if store.keepsSheetSelectionForReciterChoice(from: start, to: end) {
            opensPlaybackOptionsNext = true
        } else {
            store.repeatSheetSelection(from: start, to: end)
        }
    }

    /// A verse or word picked in the verse sheet is lit on its page; the sheet stays closed, as in RN.
    func showVerseAskedFromSheet() {
        if opensPlaybackOptionsNext {
            opensPlaybackOptionsNext = false
            Task { @MainActor in
                presentMushafAudioOptionsSheet()
            }
        }
        if let target = pendingJumpVerseTarget {
            pendingJumpVerseTarget = nil
            Task { @MainActor in
                store.highlightSearchResult(verseKey: target)
            }
        }
        if let target = pendingWordTarget {
            pendingWordTarget = nil
            Task { @MainActor in
                // As a link does: in another rewayah, the verse holding the first of the words.
                store.openLink(MushafDeepLinkTarget(verseKey: target.verseKey, flashWords: target.words))
            }
        }
    }

    private func makeVerseActionsSheet(for hit: SelectedVerseHit) -> some View {
        let payload = VerseSelectionPayload(
            verseKey: hit.verseKey,
            wordPosition: hit.wordPosition,
            rewayah: store.rewayah,
            unitKeys: hit.unitKeys,
            hafsKeys: hit.hafsKeys,
            rangeLabel: hit.rangeLabel,
            initialScreen: hit.initialScreen,
            wordStudyOnly: hit.wordStudyOnly
        )
        return VerseActionsSheetView(
            payload: payload,
            engine: engine,
            player: player,
            pageNumber: store.currentPage,
            studyService: store.dataSource,
            themeSpec: store.themeSpec,
            selectedTranslationIds: store.selectedTranslationIds,
            tajweedEnabled: store.effectiveTajweedEnabled,
            mushafScript: store.renderer.settingsScript,
            onJumpToVerse: { target in
                pendingJumpVerseTarget = target
                store.selectedHit = nil
            },
            // Play goes on to the end of the surah (RN `startPlaybackForSelection`); Repeat keeps the end.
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
                store.selectedHit = nil
            }
        )
        .presentationDetents([.fraction(0.85), .large])
    }
}
