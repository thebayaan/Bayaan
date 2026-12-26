import BayaanCoreModels
import Foundation

extension VerseStudyStore {
    // MARK: - Drill-In & Exact `origin/develop` Back Navigation

    public func openScreen(_ screen: VerseSheetScreen, wordPosition: UInt16? = nil, fromWbw: Bool = false) {
        if wordStudyOnly && screen != .wordStudy && screen != .rootSearch {
            return
        }
        if let wordPosition {
            selectedWordPosition = wordPosition
        }
        if screen == .wordStudy {
            wordStudyFromWbw = fromWbw
        } else if screen != .rootSearch {
            wordStudyFromWbw = false
        }
        activeScreen = screen
        updatePager()

        switch screen {
        case .note:
            startNewNoteDraft()
        case .wordStudy:
            startWordStudy(at: wordPosition)
        case .similarVerses:
            if similarVerseMatches.isEmpty {
                loadSimilarVerses()
            }
        case .sharedPhrases:
            if sharedPhraseGroups.isEmpty {
                loadSharedPhrases()
            }
        default:
            break
        }
    }

    /// Word Study opens anew each time (`WordStudyContent` is mounted with its screen): on the Words tab,
    /// one word at a time, on the given word or else the selection's first.
    private func startWordStudy(at position: UInt16?) {
        wordStudyTab = .words
        wordStudyShowAll = false
        if let position, hasStudyWord(position) { return }
        if let first = hafsKeys.first, first != verseKey {
            selectStudyVerse(first)
        }
        selectedWordPosition = orderedWordPositions.first
    }

    /// Whether `position` is a word of `verseKey` that Word Study shows; any is while none are loaded.
    private func hasStudyWord(_ position: UInt16) -> Bool {
        orderedWordPositions.isEmpty || orderedWordPositions.contains(position)
    }

    public func selectWordStudyTab(_ tab: WordStudyInternalTab) {
        wordStudyTab = tab
        if tab == .books {
            loadBooksTabIfNeeded()
        }
    }

    /// Exact `origin/develop` back rules (`mushaf_contract_reference.json:1002-1007`):
    /// 1. `rootSearch` -> `wordStudy` (restoring word)
    /// 2. `wordStudy && wordStudyFromWbw` -> `wordByWord`
    /// 3. `wordStudyOnly` -> returns `false` (dismisses sheet; menu is NEVER shown)
    /// 4. any other sub-screen -> `.menu` (hub)
    /// 5. `.menu` -> returns `false` (dismisses sheet)
    @discardableResult
    public func navigateBack() -> Bool {
        if activeScreen == .rootSearch {
            if let retPos = rootTarget?.returnWordPosition {
                selectedWordPosition = retPos
            }
            activeScreen = .wordStudy
            return true
        }
        if activeScreen == .wordStudy && wordStudyFromWbw {
            wordStudyFromWbw = false
            activeScreen = .wordByWord
            return true
        }
        if wordStudyOnly {
            return false
        }
        if activeScreen != .menu {
            activeScreen = .menu
            updatePager()
            // Word Study steps through the Hafs verses of the selection; the menu stays on its first.
            if hafsKeys.count > 1 {
                selectStudyVerse(selectionStartVerse)
            }
            return true
        }
        return false
    }

    /// Opens Word Study on a word of the Word by Word screen, which may belong to another Hafs verse of
    /// the selected verse.
    /// The words of `key` that Word Study shows: another rewayah's verse can be a part of a Hafs verse, whose
    /// words Word by Word lists all.
    func studyPositions(of key: VerseKey) -> Set<UInt16> {
        Set(steppedWords.filter { $0.verseKey == key }.map(\.position))
    }

    func openWordStudy(fromWordByWord position: UInt16, of key: VerseKey) {
        selectStudyVerse(key)
        openScreen(.wordStudy, wordPosition: position, fromWbw: true)
    }

    public func navigateBackToMenu() {
        _ = navigateBack()
    }

    public func setFontScale(_ scale: Float) {
        fontScale = min(max(0.8, scale), 1.6)
    }

    public func selectWord(position: UInt16) {
        // A quoted word outside the selected verse has no card.
        if hasStudyWord(position) {
            selectedWordPosition = position
        }
        wordStudyShowAll = false
    }

    /// The words Next and Previous go through: those of every selected verse.
    private var steppedWords: [StudyWordPosition] {
        guard selectionStudyWords.isEmpty else { return selectionStudyWords }
        return orderedWordPositions.map { StudyWordPosition(verseKey: verseKey, position: $0) }
    }

    private func stepIndex(in words: [StudyWordPosition]) -> Int {
        let position = selectedWordPosition ?? orderedWordPositions.first
        return words.firstIndex { $0.verseKey == verseKey && $0.position == position } ?? 0
    }

    /// The shown word's place in the selection, for the stepper's buttons and counter.
    var wordStepPosition: WordStepPosition {
        let words = steppedWords
        return WordStepPosition(number: stepIndex(in: words) + 1, total: max(words.count, 1))
    }

    /// Steps current word in reading order (`+1` = next word / physical Left arrow in RTL;
    /// `-1` = previous word / physical Right arrow in RTL), on into the neighbouring verse of the
    /// selection. Returns newly selected `WbwWord` if moved.
    @discardableResult
    public func stepWord(delta: Int) -> WbwWord? {
        let words = steppedWords
        guard !words.isEmpty else { return nil }
        let target = stepIndex(in: words) + delta
        guard words.indices.contains(target) else { return nil }
        let next = words[target]
        selectStudyVerse(next.verseKey)
        selectedWordPosition = next.position
        return wbwWords.first { $0.position == next.position }
    }

    /// Switches active verse chip inside a multi-verse Word Study selection.
    public func selectStudyVerse(_ target: VerseKey) {
        guard target != verseKey else { return }
        selectedWordPosition = nil
        loadForVerse(target, rewayah: rewayah)
    }
}
