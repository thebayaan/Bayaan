import BayaanCoreModels
import SwiftUI

extension MushafReaderView {
    // MARK: - Live Recitation Tracking, Cross-Surah Passages, Auto-Turn & VoiceOver Marks

    /// Resolved Mushaf canvas text-hiding state shared by `MushafReaderView` and `MushafSpreadView`.
    public struct CanvasRecitationMask: Equatable, Sendable {
        public let hideText: Bool
        public let revealedWords: Set<String>
        public let revealedThrough: HifzRevealedThrough?

        public init(
            hideText: Bool,
            revealedWords: Set<String>,
            revealedThrough: HifzRevealedThrough?
        ) {
            self.hideText = hideText
            self.revealedWords = revealedWords
            self.revealedThrough = revealedThrough
        }
    }

    /// Resolves effective Mushaf canvas hidden-text state for any mounted page (`[p-1, p, p+1]` or dual spread).
    ///
    /// Strictly mirrors `origin/develop` `useRecitationHiddenText.ts:30-36`:
    /// - Text hiding is ONLY enabled during an active Hafs recitation take (`isRecitationActive && isRecitationAvailable && hideTextSetting`).
    /// - Idle Mushaf, post-stop, app relaunch with persisted `recitationHideText == true`, and all non-Hafs
    ///   rewayat NEVER blank out Mushaf pages.
    /// - During an active hidden-text take, `revealedWords` and `revealedThrough` stay intact across ALL
    ///   mounted pages so already-recited adjacent pages NEVER blank out after page turns or inside spreads.
    public nonisolated static func resolveCanvasRecitationMask(
        hideTextSetting: Bool,
        isRecitationActive: Bool,
        isRecitationAvailable: Bool,
        revealedWords: Set<String>,
        revealedThrough: HifzRevealedThrough?
    ) -> CanvasRecitationMask {
        let effectiveHide = hideTextSetting && isRecitationActive && isRecitationAvailable
        guard effectiveHide else {
            return CanvasRecitationMask(hideText: false, revealedWords: [], revealedThrough: nil)
        }
        return CanvasRecitationMask(
            hideText: true,
            revealedWords: revealedWords,
            revealedThrough: revealedThrough
        )
    }

    public nonisolated static func resolveCanvasRecitationMask(
        hideTextSetting: Bool,
        phase: HifzRecitationPhase?,
        isRecitationAvailable: Bool,
        revealedWords: Set<String>,
        revealedThrough: HifzRevealedThrough?
    ) -> CanvasRecitationMask {
        resolveCanvasRecitationMask(
            hideTextSetting: hideTextSetting,
            isRecitationActive: phase.map(isHearingRecitation) ?? false,
            isRecitationAvailable: isRecitationAvailable,
            revealedWords: revealedWords,
            revealedThrough: revealedThrough
        )
    }

    /// While the model loads nothing is heard yet, so the text stays readable (`isTakeActive` in RN's
    /// `recitationTrackingStore.ts`); the toolbar already counts that phase as an active take.
    nonisolated static func isHearingRecitation(_ phase: HifzRecitationPhase) -> Bool {
        phase == .listening || phase == .paused
    }

    /// For the hidden-text mask only.
    var canHideRecitationText: Bool {
        (hifzController?.uiState.phase).map(Self.isHearingRecitation) ?? false
    }

    var isRecitationListening: Bool {
        hifzController?.uiState.phase.isTakeActive ?? false
    }

    var recitationRevealedThrough: HifzRevealedThrough? {
        guard isRecitationListening else { return nil }
        return hifzController?.uiState.revealedThrough
    }

    /// The verse the take is on: banded on the pages and followed by the list, in the player's place.
    var recitedVerse: VerseKey? {
        guard let ui = hifzController?.uiState else { return nil }
        return RecitationFollow.recitedVerse(
            words: ui.words,
            revealedThrough: ui.revealedThrough,
            attempted: ui.summary.attempted,
            isLocked: ui.isLocked,
            isTakeActive: isRecitationListening
        )
    }

    /// The verse the toolbar names: the recited one, or the one expected before anything is heard.
    private func recitationPlace(_ ui: HifzUiState) -> VerseKey? {
        if let recitedVerse { return recitedVerse }
        let word = ui.words.first { $0.status == .current } ?? ui.words.first
        return word.map { VerseKey(surah: $0.surah, ayah: $0.ayah) }
    }

    var recitationStatusBanner: String? {
        guard let ctrl = hifzController, isRecitationListening else { return nil }
        let ui = ctrl.uiState
        if ui.phase == .loadingEngine {
            return RecitationL10n.tr(
                "reader:recitation.gettingReady",
                engine: engine,
                language: language,
                en: "Getting ready…",
                ar: "جارٍ التجهيز…"
            )
        }
        if ui.phase == .paused {
            if ui.isHeld {
                return language == .ar ? "تم إيقاف التلاوة مؤقتًا" : "Recitation held"
            }
            return RecitationL10n.tr(
                "reader:recitation.paused",
                engine: engine,
                language: language,
                en: "Paused until the call or audio ends…",
                ar: "متوقف مؤقتًا حتى ينتهي الاتصال أو الصوت…"
            )
        }
        if ui.phase == .listening && !ui.isLocked {
            return RecitationL10n.tr(
                "reader:recitation.findingPlace",
                engine: engine,
                language: language,
                en: "Finding your place…",
                ar: "جارٍ تحديد موضعك…"
            )
        }
        let place = recitationPlace(ui)
        let positionLabel: String = {
            if let w = place {
                let surahMeta = store.surahs.first { $0.id == w.surah }
                let surahName: String = {
                    if let meta = surahMeta {
                        let candidate = language == .ar ? meta.nameArabic : meta.name
                        if !candidate.isEmpty { return candidate }
                    }
                    let num = RecitationL10n.formatNumber(Int(w.surah), engine: engine, language: language)
                    return language == .ar ? "سورة \(num)" : "Surah \(num)"
                }()
                let surahStr = RecitationL10n.formatNumber(Int(w.surah), engine: engine, language: language)
                let ayahStr = RecitationL10n.formatNumber(Int(w.ayah), engine: engine, language: language)
                return "\(surahName) \(surahStr):\(ayahStr)"
            }
            return RecitationL10n.tr(
                "sheets:whichAyah.following",
                engine: engine,
                language: language,
                en: "Following the recitation",
                ar: "يتابع التلاوة"
            )
        }()
        let markCount = activeRecitationMarks.count
        if markCount > 0 {
            let countStr = RecitationL10n.formatNumber(markCount, engine: engine, language: language)
            return language == .ar
                ? "\(positionLabel) · \(countStr) للمراجعة"
                : "\(positionLabel) · \(countStr) to check"
        }
        return positionLabel
    }

    func wireRecitationAutoPageTurn() {
        hifzController?.onAutoPageTurn = { [store, weak controller = hifzController] turn in
            guard store.currentPage != turn.toPage else { return }
            // Match RN `useMushafAutoPageTurn.ts:82-112`: live recitation always follows the
            // reader across pages, unless the recited ayah is already visible on the open page.
            if let layout = store.loadedPages[store.currentPage],
               layout.lines.contains(where: { line in
                   line.words.contains { $0.verseKey.surah == turn.surah && $0.verseKey.ayah == turn.ayah }
               }) {
                // The engine takes a turn it reports as done: name the page still open, so that it
                // reports the turn again once the recited ayah changes (`lastNavigatedPage`).
                controller?.setCurrentMushafPage(store.currentPage)
                return
            }
            store.onPageSettled(turn.toPage)
        }
    }

    #if DEBUG
    func applyDebugRecitationSheetLaunchArgIfPresent() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-BayaanResetRecitationModels") {
            hifzController?.modelManager.deleteDownloadedModels()
        }
        guard let idx = args.firstIndex(of: "-BayaanOpenRecitationSheet"),
              idx + 1 < args.count
        else {
            return
        }
        switch args[idx + 1].lowercased() {
        case "intro":
            presentRecitationIntroSheet()
        case "mistake":
            store.openRecitationMistake(
                RecitationMistakeSelection(
                    surah: 1,
                    ayah: 1,
                    wordPosition: 2,
                    arabicText: "ٱللَّهِ",
                    kind: .wrong,
                    status: .mistake
                )
            )
        case "mistake-added":
            store.openRecitationMistake(
                RecitationMistakeSelection(
                    surah: 1,
                    ayah: 1,
                    wordPosition: 3,
                    arabicText: "",
                    kind: .added,
                    status: .mistake
                )
            )
        case "summary":
            store.openRecitationSummary(initialTab: .currentTake)
        case "history":
            store.openRecitationSummary(initialTab: .history)
        case "practice":
            store.openPracticeTarget(.singleAyah(VerseKey(surah: 1, ayah: 1), mode: .correction))
        case "which-ayah", "whichayah":
            store.openWhichAyah()
        default:
            break
        }
    }
    #endif

    func handleToggleRecitation() {
        guard let ctrl = hifzController, store.isRecitationAvailable else { return }
        if isRecitationListening {
            handleStopRecitation()
            return
        }
        let modelState = ctrl.modelManager.refresh()
        if !modelState.isV1BundleReady {
            pendingStartAfterDownload = true
            presentRecitationIntroSheet()
            return
        }
        startPreparedFollowAlongOnCurrentPage(ctrl: ctrl)
    }

    func handleStopRecitation() {
        hifzController?.stopRecitation(reason: .user)
    }

    var recitationWordStatuses: [String: HifzWordStatus] {
        guard let ui = hifzController?.uiState else { return [:] }
        return RecitationFollow.wordStatuses(
            words: ui.words,
            recitedVerse: recitedVerse,
            isLocked: ui.isLocked,
            isTakeActive: isRecitationListening,
            checksMistakes: ui.activeTakeChecksMistakes
        )
    }

    /// Pure visibility resolver strictly mirroring Rust `HifzSession::visibility_of` (`session.rs:284-296`):
    /// NEVER reveals unrecited `.current` or `.pending` words when `recitationHideText` is active!
    public nonisolated static func computeRecitationRevealedWords(
        words: [HifzWordState],
        revealedThrough: HifzRevealedThrough?
    ) -> Set<String> {
        var set: Set<String> = []
        for w in words {
            let pos1 = w.wordPosition1Based
            let revealedByCursor: Bool = {
                guard let t = revealedThrough else { return false }
                if w.surah != t.surah { return w.surah < t.surah }
                if w.ayah != t.ayah { return w.ayah < t.ayah }
                return pos1 <= t.position
            }()
            if revealedByCursor || w.peeked || w.visibility == .visible || w.status == .revealed || w.status == .mistake || w.status == .skipped {
                set.insert("\(w.surah):\(w.ayah):\(pos1)")
            }
        }
        return set
    }

    var recitationRevealedWords: Set<String> {
        guard let ctrl = hifzController else { return [] }
        let ui = ctrl.uiState
        return Self.computeRecitationRevealedWords(words: ui.words, revealedThrough: ui.revealedThrough)
    }

    var activeRecitationMarks: [RecitationMistakeSelection] {
        guard let ctrl = hifzController else { return [] }
        let ui = ctrl.uiState
        guard ui.activeTakeChecksMistakes else { return [] }
        guard isRecitationListening || ui.summary.attempted > 0 || !ui.activeMarks.isEmpty else { return [] }
        var marks: [RecitationMistakeSelection] = []

        // Prefer canonical Rust `active_marks()` (supports Missed, Wrong, AND Added marks with lifecycle status)
        for m in ui.activeMarks {
            let pos1 = m.wordPosition1Based
            let wordState = ui.words.first {
                $0.surah == m.surah && $0.ayah == m.ayah && $0.wordPosition1Based == pos1
            }
            marks.append(
                RecitationMistakeSelection(
                    surah: m.surah,
                    ayah: m.ayah,
                    wordPosition: pos1,
                    arabicText: m.kind == .added ? "" : (wordState?.arabicText ?? ""),
                    kind: m.kind,
                    status: m.status,
                    wordIndex: wordState?.index,
                    totalWords: m.totalWords,
                    takeId: ui.lastTakeId
                )
            )
        }

        // Supplement with word-level mistake/skipped statuses if not already present in `activeMarks`
        for w in ui.words where w.status == .mistake || w.status == .skipped {
            let kind: RecitationMarkKind = w.status == .skipped ? .missed : .wrong
            let pos1 = w.wordPosition1Based
            let sel = RecitationMistakeSelection(
                surah: w.surah,
                ayah: w.ayah,
                wordPosition: pos1,
                arabicText: w.arabicText,
                kind: kind,
                status: .mistake,
                wordIndex: w.index,
                takeId: ui.lastTakeId
            )
            if !marks.contains(where: { $0.id == sel.id }) {
                marks.append(sel)
            }
        }

        return marks
    }

    /// Whole-ayah recitation flags (`skippedAyah` / `similarAyah`, `useRecitationLineHighlights.ts:44-55`).
    var recitationFlaggedAyahs: Set<VerseKey> {
        guard let ctrl = hifzController, isRecitationListening else { return [] }
        let ui = ctrl.uiState
        guard ui.activeTakeChecksMistakes else { return [] }
        return Set(ui.skippedAyahFlags.map { VerseKey(surah: $0.surah, ayah: $0.ayah) })
    }

    func observeActiveTrackRewayahChange() {
        guard store.isAudioActive else {
            store.observePlayingTrackRewayah(resolvedRewayah: nil, isFallbackToHafs: false)
            return
        }
        let playing = playingRewayah
        store.observePlayingTrackRewayah(resolvedRewayah: playing.rewayah, isFallbackToHafs: playing.isFallback)
    }

    /// The reader's own player has no `currentTrack`: it names its catalogue stream instead.
    var playingRecitationId: String? {
        player.mushafState.active ? player.mushafState.rewayatId : player.playbackState.currentTrack?.id
    }

    /// `rewayatId` and a track's `rewayahId` are the id of a catalogue stream, not a rewayah name.
    private var playingRewayah: (rewayah: RewayahId, isFallback: Bool) {
        let mushaf = player.mushafState
        let track = mushaf.active ? nil : player.playbackState.currentTrack
        let reciterId = mushaf.active ? (mushaf.reciterId ?? store.activeReciterId) : track?.reciterId
        let streamId = mushaf.active ? mushaf.rewayatId : track?.rewayahId
        if let reciterId, let streamId,
           let reciter = try? engine.reciter(id: reciterId),
           let stream = reciter.rewayat.first(where: { $0.id == streamId }) {
            return Self.shownRewayah(of: stream)
        }
        let resolved = player.resolvedRewayah(for: track)
        return (resolved.rewayah, resolved.isFallback)
    }

    /// The mushaf text a recitation is read with: Hafs when its own rewayah has none.
    nonisolated static func shownRewayah(of stream: CatalogRewayatStream) -> (rewayah: RewayahId, isFallback: Bool) {
        (stream.mushafRewayah ?? .hafs, stream.mushafRewayah == nil)
    }
}
