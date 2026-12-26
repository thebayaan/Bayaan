import BayaanCoreModels
import Foundation

extension MushafReaderStore {
    // MARK: - Exact `origin/develop` Gesture & Selection Handlers

    /// Toggles reader immersive mode (chrome visibility). While a page is zoomed (`zoomScale > 1.02`),
    /// chrome stays cleanly hidden so floating overlays never overlap zoomed Arabic text.
    public func toggleImmersive() {
        if isPageZoomed {
            isChromeVisible = false
            return
        }
        isChromeVisible.toggle()
    }

    public func toggleChrome() {
        toggleImmersive()
    }

    /// Updates zoom state from `MushafPageCanvasView` / `MushafPageFrameView`, automatically hiding
    /// floating chrome while zoomed and restoring prior chrome visibility when zoom returns to `1.0x`.
    public func setPageZoomed(_ zoomed: Bool) {
        guard isPageZoomed != zoomed else { return }
        isPageZoomed = zoomed
        if zoomed {
            chromeWasVisibleBeforeZoom = isChromeVisible
            if isChromeVisible {
                isChromeVisible = false
            }
        } else {
            if chromeWasVisibleBeforeZoom && !isChromeVisible {
                isChromeVisible = true
            }
            chromeWasVisibleBeforeZoom = false
        }
    }

    /// Opens `VerseActionsSheetView` on the Actions Hub (invoked on Mushaf long-press+drag release
    /// or Reading List verse-card long-press / `...` tap).
    public func openVerseActionsHub(
        verseKey: VerseKey,
        rewayahUnitKeys: [String] = [],
        hafsKeys: [VerseKey] = [],
        rangeLabel: String? = nil
    ) {
        let shown = rewayahUnitKeys.isEmpty
            ? shownVerses(holding: hafsKeys.isEmpty ? [verseKey] : hafsKeys)
            : nil
        selectedHit = SelectedVerseHit(
            verseKey: verseKey,
            wordPosition: nil,
            initialScreen: .hub,
            wordStudyOnly: false,
            unitKeys: shown?.unitKeys ?? rewayahUnitKeys,
            hafsKeys: shown?.hafsKeys ?? hafsKeys,
            rangeLabel: shown?.rangeLabel ?? rangeLabel
        )
    }

    /// The verses of a non-Hafs rewayah that hold `hafsKeys`, or the one holding `wordPosition` of the first
    /// of them. A Hafs key is not the number of a verse there. `nil` for Hafs and while they cannot be read.
    private func shownVerses(
        holding hafsKeys: [VerseKey],
        wordPosition: UInt16? = nil
    ) -> (unitKeys: [String], hafsKeys: [VerseKey], rangeLabel: String)? {
        guard rewayah != .hafs else { return nil }
        let keys = Set(hafsKeys.map(\.keyString))
        var units: [VerseUnitModel] = []
        for surah in Set(hafsKeys.map(\.surah)).sorted() {
            let surahUnits = (try? engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)) ?? []
            units += surahUnits.filter { !keys.isDisjoint(with: $0.hafsKeys) }
        }
        if let wordPosition, let verse = hafsKeys.first,
           let target = MushafSearchVerses.hitTarget(
               verseKey: verse,
               position: UInt32(wordPosition),
               rewayah: rewayah,
               units: units
           ) {
            units = units.filter { $0.key == target.displayKey }
        }
        guard let label = SelectedRewayahVerse.rangeLabel(of: units) else { return nil }
        var seen = Set<String>()
        let held = units.flatMap(\.hafsKeys).filter { seen.insert($0).inserted }
        return (units.map(\.key), held.compactMap { try? VerseKey.parse($0) }, label)
    }

    /// Opens `VerseActionsSheetView` directly on Word Study (invoked on Reading List word tap/long-press).
    /// Passes `wordStudyOnly: true` for unnumbered Fatiha Basmala (`1:0`) words so no verse menu is shown.
    public func openWordStudyFromReadingList(
        verseKey: VerseKey,
        wordPosition: UInt16,
        isUnnumberedBasmala: Bool = false,
        rewayahUnitKeys: [String] = []
    ) {
        let targetKey = isUnnumberedBasmala ? VerseKey(surah: 1, ayah: 1) : verseKey
        let shown = rewayahUnitKeys.isEmpty && !isUnnumberedBasmala
            ? shownVerses(holding: [targetKey], wordPosition: wordPosition)
            : nil
        selectedHit = SelectedVerseHit(
            verseKey: targetKey,
            wordPosition: wordPosition,
            initialScreen: .words,
            wordStudyOnly: isUnnumberedBasmala,
            unitKeys: isUnnumberedBasmala ? [] : (shown?.unitKeys ?? rewayahUnitKeys),
            hafsKeys: shown?.hafsKeys ?? [targetKey],
            rangeLabel: shown?.rangeLabel ?? targetKey.keyString
        )
    }

    /// Opens `recitation-mistake` sheet when single-tapping a marked recitation mistake (`markAtChar`).
    public func openRecitationMistake(_ mark: RecitationMistakeSelection) {
        activeRecitationMistake = mark
    }

    /// Legacy compatibility shim; delegates to `openVerseActionsHub`.
    public func selectVerse(_ verseKey: VerseKey, wordPosition: UInt16? = nil) {
        if let pos = wordPosition {
            openWordStudyFromReadingList(verseKey: verseKey, wordPosition: pos, isUnnumberedBasmala: false)
        } else {
            openVerseActionsHub(verseKey: verseKey)
        }
    }

    /// Normalized point tap (used only for programmatic hit-testing / tests; UI single-tap NEVER selects!).
    public func onCanvasTap(pageNumber: UInt16, normalizedX: Float, normalizedY: Float) {
        if let hit = try? engine.hitTestNormalized(
            script: script,
            rewayah: rewayah,
            pageNumber: pageNumber,
            normalizedX: normalizedX,
            normalizedY: normalizedY
        ) {
            openVerseActionsHub(verseKey: hit.verseKey)
        }
    }

    /// Mushaf Page Long-Press + Forward Drag START (`verseUnitDragSelect.ts:96-115` 1:1).
    /// Returns `true` if a valid verse unit started selection (`false` on empty space, pending, or unnumbered Fatiha 1:0).
    @discardableResult
    public func handleDragSelectStart(pageNumber: UInt16, wordId: UInt32, fallbackVerseKey: VerseKey? = nil) -> Bool {
        if isVerseUnitsPending {
            let title = translatedOrFallback("reader:verseUnits.preparing", fallback: "Preparing verses")
            let body = translatedOrFallback("reader:verseUnits.tryAgainShortly", fallback: "Try again in a moment.")
            showToast(title: title, message: body, preset: .none)
            dragStartWordId = nil
            activeDragSelection = nil
            return false
        }

        if let sel = dataSource?.selectVerseUnitsInRange(
            script: script,
            rewayah: rewayah,
            page: pageNumber,
            startWordId: wordId,
            currentWordId: nil
        ) {
            if sel.isUnnumberedFatihaBasmala || sel.isEmpty {
                // Unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Duri/Susi) selects NOTHING.
                dragStartWordId = nil
                lastDragUnitKeys = []
                activeDragSelection = nil
                return false
            }
            dragStartWordId = wordId
            lastDragUnitKeys = sel.units.map(\.key)
            activeDragSelection = sel
            #if os(iOS)
            BayaanHaptics.impact(.medium)
            #endif
            return true
        }

        // If `dataSource` isn't attached (unit test harness), check unnumbered Fatiha basmala explicitly.
        if let vk = fallbackVerseKey {
            if vk == VerseKey(surah: 1, ayah: 1) && !rendererResolution.countsFatihahBasmala {
                return false
            }
            let unit = VerseUnitModel(
                rewayah: rewayah,
                surah: vk.surah,
                ayah: vk.ayah,
                key: vk.keyString,
                index: 0,
                firstWordId: wordId,
                lastWordId: wordId,
                hafsKeys: [vk.keyString],
                anchorKey: vk.keyString
            )
            dragStartWordId = wordId
            lastDragUnitKeys = [vk.keyString]
            activeDragSelection = VerseUnitSelectionModel(
                rewayah: rewayah,
                pageNumber: pageNumber,
                units: [unit],
                hafsKeys: [vk.keyString],
                rangeLabel: vk.keyString,
                isUnnumberedFatihaBasmala: false,
                orderedPageUnitKeys: [vk.keyString]
            )
            #if os(iOS)
            BayaanHaptics.impact(.medium)
            #endif
            return true
        }
        return false
    }

    /// Mushaf Page Long-Press + Forward Drag UPDATE (`verseUnitDragSelect.ts:118-149` 1:1).
    public func handleDragSelectUpdate(pageNumber: UInt16, currentWordId: UInt32) {
        guard let startWordId = dragStartWordId else { return }
        guard let sel = dataSource?.selectVerseUnitsInRange(
            script: script,
            rewayah: rewayah,
            page: pageNumber,
            startWordId: startWordId,
            currentWordId: currentWordId
        ), !sel.isEmpty else {
            return
        }
        let nextKeys = sel.units.map(\.key)
        if nextKeys != lastDragUnitKeys {
            lastDragUnitKeys = nextKeys
            activeDragSelection = sel
            #if os(iOS)
            BayaanHaptics.impact(.light)
            #endif
        }
    }

    /// Mushaf Page Long-Press + Forward Drag END -> opens `verse-actions` on Actions Hub!
    public func handleDragSelectEnd() {
        defer {
            dragStartWordId = nil
            lastDragUnitKeys = []
            activeDragSelection = nil
        }
        guard let sel = activeDragSelection, !sel.isEmpty, !sel.isUnnumberedFatihaBasmala else {
            return
        }
        let hafsKeys = sel.parsedHafsVerseKeys
        guard let anchor = hafsKeys.first ?? sel.units.first.flatMap({ try? VerseKey.parse($0.anchorKey) }) else {
            return
        }
        openVerseActionsHub(
            verseKey: anchor,
            rewayahUnitKeys: sel.units.map(\.key),
            hafsKeys: hafsKeys,
            rangeLabel: sel.rangeLabel.isEmpty ? anchor.keyString : sel.rangeLabel
        )
    }

    public func handleDragSelectCancel() {
        dragStartWordId = nil
        lastDragUnitKeys = []
        activeDragSelection = nil
    }
}
