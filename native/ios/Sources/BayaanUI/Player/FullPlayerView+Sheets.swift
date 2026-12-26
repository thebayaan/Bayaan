import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

extension FullPlayerView {
    @MainActor
    var isPhoneIdiom: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom != .pad
        #else
        false
        #endif
    }

    @MainActor
    func dismissActiveSheet() {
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
    func presentPlayerSheet(
        _ sheet: ActivePlayerSheet,
        replaceActive: Bool = false,
        repeatVerses: (start: VerseKey, end: VerseKey)? = nil
    ) {
        if (sheet == .reciterSwitcher || sheet == .repeatStudio) && !supportsSurahControls {
            return
        }
        if sheet == .repeatStudio && !Self.mayRepeatVerses(of: currentTrack, player: player) {
            return
        }
        if sheet == .surahInfo && currentSurahMeta == nil {
            return
        }
        repeatStudioVerses = repeatVerses
        if sheet == .options || sheet == .surahInfo {
            optionsSubject = currentTrack.map { ($0, currentSurahMeta) }
        }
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
                    onShare: shareAction(of: currentTrack, closingSheet: { sheetCoordinator.dismissActive() }),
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
                    onShare: shareAction(of: currentTrack, closingSheet: { sheetCoordinator.dismissActive() }),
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

    func transitionSheet(to next: ActivePlayerSheet) {
        presentPlayerSheet(next, replaceActive: true)
    }

    // MARK: - Sheet Router

    @ViewBuilder
    func sheetContent(for sheet: ActivePlayerSheet) -> some View {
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
                surah: optionsSubject?.surah,
                payload: playerOptionsPayload(for: optionsSubject?.track, surah: optionsSubject?.surah),
                initialShowInfo: false,
                onShare: shareAction(of: optionsSubject?.track, closingSheet: { dismissActiveSheet() }),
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
                surah: optionsSubject?.surah,
                payload: playerOptionsPayload(for: optionsSubject?.track, surah: optionsSubject?.surah),
                initialShowInfo: true,
                onShare: shareAction(of: optionsSubject?.track, closingSheet: { dismissActiveSheet() }),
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

    func detents(for sheet: ActivePlayerSheet) -> Set<PresentationDetent> {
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
}
