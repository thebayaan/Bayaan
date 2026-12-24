import BayaanCoreModels
import SwiftUI

extension MushafReaderView {
    // MARK: - Layer 3 Keyboard Shortcuts (`ReaderKeyCommands.tsx` 1:1) & Sheet Coordinator Wiring (`M9-M1`, `M9-M6`)

    private var hasAnyLocalModalSheetOpen: Bool {
        showSettings
            || showAudioOptions
            || showAmbientSheet
            || showTilawaDownloadSheet
            || store.selectedHit != nil
            || store.activeRecitationMistake != nil
            || store.showRecitationSummarySheet
            || store.activePracticeTarget != nil
            || store.showWhichAyahSheet
            || (sheetCoordinator?.hasActiveSheet ?? false)
    }

    func syncReaderKeyboardLayer() {
        let registry = BayaanKeyCommandRegistry.shared
        // Layer 3 `.reader` must yield cleanly whenever `FullPlayer` overlays Mushaf (`[M9-M1]`).
        if isFullPlayerPresented {
            registry.removeLayer(.reader)
            return
        }
        registry.bindEngine(engine)
        let pageStep: Int = isDualSpreadVisible ? 2 : 1
        let canTurnPage = !showQuickJump && !store.isSearchMode && !hasAnyLocalModalSheetOpen
        let nextTitle = registry.localizedKeyTitle("common:keyboard.nextPage", fallback: "Next Page")
        let prevTitle = registry.localizedKeyTitle("common:keyboard.previousPage", fallback: "Previous Page")
        let playPauseTitle = registry.localizedKeyTitle("common:keyboard.playPauseRecitation", fallback: "Play / Pause Recitation")
        let searchTitle = registry.localizedKeyTitle("common:keyboard.search", fallback: "Search")
        let closeTitle = registry.localizedKeyTitle("common:keyboard.close", fallback: "Close")

        let bindings: [BayaanKeyBinding] = [
            BayaanKeyBinding(key: .space, title: nextTitle, menu: .reader, enabled: canTurnPage) {
                turnPage(delta: pageStep)
            },
            BayaanKeyBinding(key: .shiftSpace, title: prevTitle, menu: .reader, enabled: canTurnPage) {
                turnPage(delta: -pageStep)
            },
            BayaanKeyBinding(key: .optionSpace, title: playPauseTitle, menu: .reader, enabled: true) {
                toggleReaderRecitation()
            },
            BayaanKeyBinding(key: .left, title: nextTitle, menu: .reader, enabled: canTurnPage) {
                turnPage(delta: pageStep)
            },
            BayaanKeyBinding(key: .right, title: prevTitle, menu: .reader, enabled: canTurnPage) {
                turnPage(delta: -pageStep)
            },
            BayaanKeyBinding(key: .cmdF, title: searchTitle, menu: .reader, enabled: true) {
                showQuickJump = true
            },
            BayaanKeyBinding(key: .escape, title: closeTitle, menu: .reader, enabled: true) {
                handleReaderEscape()
            },
        ]
        registry.setLayer(.reader, bindings: bindings, owner: keyboardLayerOwner)
    }

    private func turnPage(delta: Int) {
        let total = max(1, Int(store.totalPages))
        let next = min(total, max(1, Int(store.currentPage) + delta))
        guard UInt16(next) != store.currentPage else { return }
        store.onPageSettled(UInt16(next))
    }

    /// Exact `keyActions.ts:71-89` `toggleRecitation(currentPage)`:
    /// pauses if playing, resumes if paused, opens `mushaf-player-options` when idle, no-ops while loading.
    private func toggleReaderRecitation() {
        switch player.playbackState.status {
        case .playing:
            player.dispatch(.pause)
        case .paused:
            player.dispatch(.play)
        case .loading, .buffering:
            break
        case .idle, .ended, .error:
            presentMushafAudioOptionsSheet()
        }
    }

    /// Layered `Escape` matching `ReaderKeyCommands.tsx:20`:
    /// topmost sheet overlay -> search/quick jump -> exit immersive mode -> exit Mushaf.
    private func handleReaderEscape() {
        if sheetCoordinator?.dismissTopSheet() == true {
            return
        }
        if store.selectedHit != nil {
            store.selectedHit = nil
            return
        }
        if showSettings {
            showSettings = false
            return
        }
        if showAudioOptions {
            showAudioOptions = false
            return
        }
        if showAmbientSheet {
            showAmbientSheet = false
            return
        }
        if showTilawaDownloadSheet {
            showTilawaDownloadSheet = false
            return
        }
        if showQuickJump || store.isSearchMode {
            showQuickJump = false
            store.isSearchMode = false
            return
        }
        if store.isImmersive {
            withAnimation(.easeInOut(duration: 0.30)) {
                store.isImmersive = false
            }
            return
        }
        onNavigateBack?()
    }

    /// Parses a Mushaf deep-link anchor in either 2-part `"S:A"` or 3-part `"S:A:W"` form.
    public nonisolated static func parseAnchor(_ raw: String) -> (verseKey: VerseKey, wordPosition: UInt16?)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              let verseKey = try? VerseKey.parse("\(parts[0]):\(parts[1])")
        else {
            return nil
        }
        if parts.count == 3 {
            guard let wordPos = UInt16(parts[2]), wordPos >= 1 else {
                return nil
            }
            return (verseKey, wordPos)
        }
        return (verseKey, nil)
    }
}
