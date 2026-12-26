import BayaanCoreModels
import SwiftUI

/// Says why a start of the reader plays nothing, or that it plays without verse tracking. It hangs on the
/// reader, which stays mounted while the toolbar is hidden.
struct MushafPlaybackNoticeObserver: ViewModifier {
    let store: MushafReaderStore
    let isToolbarShown: Bool
    let language: LanguageCode

    /// One value, so that what changes together is said once.
    private struct Change: Equatable {
        /// The same refusal twice in a row keeps the same error.
        let start: UInt64
        let error: String?
        let ignoredStartVerseKey: String?
        let numberingMode: MushafPlaybackNumberingMode
    }

    func body(content: Content) -> some View {
        content.onChange(of: change) { _, _ in
            store.showPlaybackNoticeIfNeeded(
                toolbarShown: isToolbarShown,
                liquidGlass: MushafToolbarView.hasLiquidGlass,
                language: language
            )
        }
    }

    private var change: Change {
        Change(
            start: store.audioStartSerial,
            error: store.audioTimestampError,
            ignoredStartVerseKey: store.audioIgnoredStartVerseKey,
            // A surah asked for from verse 1 skips no verse. RN's player bar says it inline; its toolbar cannot.
            numberingMode: MushafPlaybackNoticeEvaluator.noticedNumberingMode(
                store.audioNumberingMode,
                ignoredStartVerseKey: store.audioIgnoredStartVerseKey,
                liquidGlass: MushafToolbarView.hasLiquidGlass
            )
        )
    }
}

extension MushafReaderStore {
    /// Also named while no verse is recited: during the basmala, before the timings arrive, without tracking.
    func playingSurahName(for language: LanguageCode) -> String? {
        let surahId = activePlayingVerse?.surah ?? player.mushafState.currentSurah
        guard let surah = surahs.first(where: { $0.id == surahId }) else { return nil }
        return (language == .ar && !surah.nameArabic.isEmpty) ? surah.nameArabic : surah.name
    }

    /// The toast a start of the reader calls for. A toolbar on screen words a lasting refusal itself.
    func showPlaybackNoticeIfNeeded(toolbarShown: Bool, liquidGlass: Bool, language: LanguageCode) {
        // The reader says why nothing plays: the player's general notice of the same failure goes.
        if audioTimestampError != nil, player.activeNotice?.kind == .playbackFailure {
            player.dismissActiveNotice()
            player.dismissPlaybackFailure()
        }
        if toolbarShown, MushafPlaybackErrorCode.shownInBar(audioTimestampError, liquidGlass: liquidGlass) != nil {
            return
        }
        let numberingMode = MushafPlaybackNoticeEvaluator.noticedNumberingMode(
            audioNumberingMode,
            ignoredStartVerseKey: audioIgnoredStartVerseKey,
            liquidGlass: liquidGlass
        )
        if let notice = MushafPlaybackNoticeEvaluator.evaluate(
            numberingMode: numberingMode,
            timestampError: audioTimestampError,
            ignoredStartVerseKey: audioIgnoredStartVerseKey,
            surahName: playingSurahName(for: language),
            rewayahLabel: MushafMetadata.shortRewayahLabel(rewayah),
            engine: engine,
            language: language
        ) {
            showToast(title: notice.title, message: notice.message, preset: notice.preset)
        }
    }
}
