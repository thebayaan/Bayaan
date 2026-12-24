import BayaanCoreModels
import SwiftUI

extension BayaanRootView {
    // MARK: - 6-Layer Keyboard Shortcut Registry (`AppKeyCommands` / `TabletSidebar` / `ReaderKeyCommands` / `PlayerKeyCommands`)

    func syncKeyboardShortcutLayers() {
        let registry = BayaanKeyCommandRegistry.shared
        registry.bindEngine(engine)

        let playbackState = player.playbackState
        let hasTrack = playbackState.currentTrack != nil
        let canSkipNext = hasTrack && (
            playbackState.repeatMode == .all
            || playbackState.queueIndex + 1 < playbackState.queueLen
        )
        let canDismissSomething = whatsNewController.isPresented
            || sheetCoordinator.hasActiveSheet
            || showFullPlayer
            || showMushafModal
            || showAdhkarModal
            || showRecitersModal
            || coveredReciter != nil

        // Layer 1: AppKeyCommands (`base: true`) — `components/keyboard/AppKeyCommands.tsx:20-73`
        let appBaseCommands: [BayaanKeyBinding] = [
            BayaanKeyBinding(
                key: .space,
                title: BayaanLocalizedText.t(
                    engine,
                    "common:keyboard.playPause",
                    language: language,
                    en: "Play/Pause",
                    ar: "تشغيل/إيقاف مؤقت"
                ),
                menu: .playback,
                enabled: hasTrack
            ) {
                player.dispatch(.togglePlayPause)
            },
            BayaanKeyBinding(
                key: .cmdLeft,
                title: BayaanLocalizedText.t(
                    engine,
                    "common:keyboard.previousTrack",
                    language: language,
                    en: "Previous Track",
                    ar: "المقطع السابق"
                ),
                menu: .playback,
                enabled: hasTrack
            ) {
                player.dispatch(.skipPrevious)
            },
            BayaanKeyBinding(
                key: .cmdRight,
                title: BayaanLocalizedText.t(
                    engine,
                    "common:keyboard.nextTrack",
                    language: language,
                    en: "Next Track",
                    ar: "المقطع التالي"
                ),
                menu: .playback,
                enabled: canSkipNext
            ) {
                player.dispatch(.skipNext)
            },
            BayaanKeyBinding(
                key: .escape,
                title: BayaanLocalizedText.t(
                    engine,
                    "common:keyboard.close",
                    language: language,
                    en: "Close",
                    ar: "إغلاق"
                ),
                menu: .go,
                enabled: canDismissSomething
            ) {
                if whatsNewController.isPresented {
                    whatsNewController.dismiss()
                    return
                }
                if sheetCoordinator.dismissTopSheet() {
                    return
                }
                if showFullPlayer {
                    closeFullPlayer()
                } else if showMushafModal {
                    showMushafModal = false
                } else if showAdhkarModal {
                    showAdhkarModal = false
                } else if coveredReciter != nil {
                    coveredReciter = nil
                } else if showRecitersModal {
                    showRecitersModal = false
                }
            },
        ]
        registry.setLayer(.appBase, bindings: appBaseCommands)

        // Layer 2: TabletSidebar (`components/tablet/TabletSidebar.tsx:274-321`)
        // Active when tabs are visible and FullPlayer/Mushaf are closed; blocked at press time when a sheet is open.
        if !showFullPlayer && !showMushafModal {
            let tabShortcuts: [BayaanKeyBinding] = [
                BayaanKeyBinding(key: .cmd1, title: tabTitle(for: .home), menu: .go) {
                    selectTabFromKey(.home)
                },
                BayaanKeyBinding(key: .cmd2, title: tabTitle(for: .surahs), menu: .go) {
                    selectTabFromKey(.surahs)
                },
                BayaanKeyBinding(key: .cmd3, title: tabTitle(for: .search), menu: .go) {
                    selectTabFromKey(.search)
                },
                BayaanKeyBinding(key: .cmd4, title: tabTitle(for: .adhkar), menu: .go) {
                    selectTabFromKey(.adhkar)
                },
                BayaanKeyBinding(key: .cmd5, title: tabTitle(for: .collection), menu: .go) {
                    selectTabFromKey(.collection)
                },
                BayaanKeyBinding(
                    key: .cmdF,
                    title: BayaanLocalizedText.t(
                        engine,
                        "common:keyboard.findSurahOrReciter",
                        language: language,
                        en: "Find a Surah or Reciter",
                        ar: "البحث عن سورة أو قارئ"
                    ),
                    menu: .go
                ) {
                    openSearchFromKey()
                },
            ]
            registry.setLayer(.tabletSidebar, bindings: tabShortcuts)
        } else {
            registry.removeLayer(.tabletSidebar)
        }

        // Layer 3: ReaderKeyCommands is owned and registered by `MushafReaderView` while mounted.
        // Clear `.reader` whenever Mushaf is closed OR `FullPlayer` is open over Mushaf (`[M9-M1]`).
        if !showMushafModal || showFullPlayer {
            registry.removeLayer(.reader)
        }

        // Layer 4: PlayerKeyCommands (`components/keyboard/PlayerKeyCommands.tsx:16-58`)
        // `covers` suppresses Reader screen-layer keys beneath (including `.escape`) while allowing
        // Layer 1 base `space`/`escape` through so `Escape` closes `FullPlayer` cleanly (`[M9-M1]`).
        if showFullPlayer {
            let seconds15 = engine.formatNumber(15)
            let playerCommands: [BayaanKeyBinding] = [
                BayaanKeyBinding(
                    key: .left,
                    title: BayaanLocalizedText.tWith(
                        engine,
                        "common:keyboard.skipBack",
                        params: [TranslationParam(key: "seconds", value: seconds15)],
                        language: language,
                        en: "Back 15 Seconds",
                        ar: "رجوع 15 ثانية"
                    ),
                    menu: .playback,
                    enabled: hasTrack,
                    repeatable: true
                ) {
                    player.seekBy(seconds: -15)
                },
                BayaanKeyBinding(
                    key: .right,
                    title: BayaanLocalizedText.tWith(
                        engine,
                        "common:keyboard.skipForward",
                        params: [TranslationParam(key: "seconds", value: seconds15)],
                        language: language,
                        en: "Forward 15 Seconds",
                        ar: "تقديم 15 ثانية"
                    ),
                    menu: .playback,
                    enabled: hasTrack,
                    repeatable: true
                ) {
                    player.seekBy(seconds: 15)
                },
                BayaanKeyBinding(
                    key: .cmdL,
                    title: BayaanLocalizedText.t(
                        engine,
                        "common:keyboard.followAlong",
                        language: language,
                        en: "Follow Along",
                        ar: "المتابعة مع التلاوة"
                    ),
                    menu: .playback,
                    enabled: hasTrack
                ) {
                    // The player runs its button's action: relock, toggle, or say why it cannot.
                    followAlongKeyPresses &+= 1
                },
            ]
            registry.setLayer(
                .player,
                bindings: playerCommands,
                covers: [.space, .shiftSpace, .optionSpace, .cmdF, .escape]
            )
        } else {
            registry.removeLayer(.player)
        }
    }
}
