import BayaanCoreModels
import SwiftUI

extension FullPlayerView {
    /// Repeat on a verse pauses, leaves the player and opens the Mushaf's playback options for it, or
    /// offers Follow Along when the reciter has no timings (`VerseActionsSheet.tsx`
    /// `handlePlayerRepeat`, `handleShowFollowAlong`).
    @MainActor
    func openRepeatOptions(from start: VerseKey, to end: VerseKey, payload: VerseSelectionPayload) {
        let canRepeat = VerseRepeatStudioSheet.canRepeat(surah: start.surah, player: player, engine: engine)
        sheetCoordinator?.dismissActive()
        selectedVerseStudyPayload = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if !canRepeat {
                presentPlayerSheet(.followAlongExplainer)
            } else if let onOpenMushafPlayerOptions {
                let status = player.playbackState.status
                if status == .playing || status == .loading {
                    player.dispatch(.pause)
                }
                closePlayer()
                onOpenMushafPlayerOptions(start, end, payload.rewayah == .hafs ? nil : payload.unitKeys.first)
            } else {
                presentPlayerSheet(.repeatStudio, repeatVerses: (start: start, end: end))
            }
        }
    }

    /// Play from Here moves the playing recitation to the verse and never starts another one
    /// (`VerseActionsSheet.tsx` `handlePlayerPlayFromHere`). False when the reciter has no verse
    /// timings, so Follow Along is to be offered. Timings still loading or unusable for this surah
    /// are not that: the player says why it cannot start there.
    @MainActor
    static func playFromHere(
        _ start: VerseKey,
        payload: VerseSelectionPayload,
        player: BayaanAudioPlayer
    ) -> Bool {
        let track = player.playbackState.currentTrack
        guard player.isFollowAlongAvailable
            || hasFollowAlongTimings(track: track, engine: player.engine)
        else {
            // RN retries a failed timing load when asked to play from a verse; a refused seek does too.
            player.retryFailedTimestampsIfNeeded()
            return false
        }
        // The queue can move on while the sheet is open.
        guard track?.surah == start.surah else {
            postOtherSurahNotice(player)
            return true
        }
        // A refused seek posts a notice and nothing may play from the old position.
        let notice = player.activeNotice?.id
        if payload.rewayah != .hafs, payload.hafsKeys.contains(start), let unit = payload.unitKeys.first {
            player.seekToRewayahUnit(unit, rewayah: payload.rewayah, fallbackHafsAyah: start.ayah)
        } else {
            player.seekToAyah(start.ayah)
        }
        guard player.activeNotice?.id == notice else { return true }
        if player.playbackState.status != .playing {
            player.dispatch(.play)
        }
        return true
    }

    /// Not for an own recording that got another surah: the repeat works on the queue's track, so it would loop
    /// the old surah's verses, or put the reciter's recitation in place of the recording. Says so.
    @MainActor
    static func mayRepeatVerses(of shown: AudioTrack?, player: BayaanAudioPlayer) -> Bool {
        guard !verseTimesFit(shown, player: player) else { return true }
        postOtherSurahNotice(player)
        return false
    }

    @MainActor
    static func postOtherSurahNotice(_ player: BayaanAudioPlayer) {
        let engine = player.engine
        let language = engine.currentLanguage()
        player.postNotice(AudioNoticeModel(
            kind: .mushafUntrackedSurah,
            preset: .error,
            title: BayaanLocalizedText.t(
                engine,
                "native:playFromHere.unavailable",
                language: language,
                en: "Can't start at this verse",
                ar: "تعذّر البدء من هذه الآية"
            ),
            message: BayaanLocalizedText.t(
                engine,
                "native:playFromHere.otherSurah",
                language: language,
                en: "The player is now on another surah.",
                ar: "المشغّل الآن على سورة أخرى."
            ),
            dedupeKey: "play-from-here|\(UUID().uuidString)"
        ))
    }

    @MainActor
    func playFromVerseSheet(_ start: VerseKey, payload: VerseSelectionPayload) {
        guard !Self.playFromHere(start, payload: payload, player: player) else { return }
        sheetCoordinator?.dismissActive()
        selectedVerseStudyPayload = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            presentPlayerSheet(.followAlongExplainer)
        }
    }

    /// The rule of the verse sheet's own list (`VerseStudyStore`): the last edition stays selected.
    static func togglingTranslation(_ id: String, in ids: [String]) -> [String] {
        guard ids.contains(id) else { return ids + [id] }
        return ids.count > 1 ? ids.filter { $0 != id } : ids
    }

    static func movingTranslation(from: Int, to: Int, in ids: [String]) -> [String] {
        guard from != to, ids.indices.contains(from), ids.indices.contains(to) else { return ids }
        var moved = ids
        let id = moved.remove(at: from)
        moved.insert(id, at: to)
        return moved
    }

    /// Read anew: the settings page behind the sheet's gear can have changed the choice meanwhile.
    @MainActor
    private var savedTranslationIds: [String] {
        let saved = (try? engine.getAppSettings())?.activeTranslationIds.filter { !$0.isEmpty } ?? []
        return saved.isEmpty ? activeTranslationIdsForDisplay : saved
    }

    @MainActor
    private func saveTranslations(_ ids: [String]) {
        _ = try? engine.updateAppSettings(AppSettingsPatchModel(activeTranslationIds: ids))
        refreshCachedMushafScript()
    }

    @MainActor
    func toggleTranslation(_ id: String) {
        saveTranslations(Self.togglingTranslation(id, in: savedTranslationIds))
    }

    @MainActor
    func moveTranslation(from: Int, to: Int) {
        saveTranslations(Self.movingTranslation(from: from, to: to, in: savedTranslationIds))
    }

    /// Nil when the host cannot mark words: the sheet then opens the verse alone.
    func openVerseWordsAction(dismissingSheet: @escaping () -> Void) -> ((VerseKey, [UInt32]) -> Void)? {
        guard let onJumpToVerseWords else { return nil }
        return { key, positions in
            dismissingSheet()
            closePlayer()
            onJumpToVerseWords(key, positions)
        }
    }

    @MainActor
    func presentVerseStudy(_ payload: VerseSelectionPayload) {
        studiedWord = payload
        let themeSpec = MushafReadingThemeSpec.spec(
            for: ReadingThemeId(rawValue: theme.readingThemeID.rawValue) ?? .cream
        )
        if let sheetCoordinator {
            sheetCoordinator.present(
                .verseActions(
                    verseKey: payload.verseKey,
                    tappedWordPosition: payload.wordPosition,
                    pageNumber: nil,
                    studyService: studyService,
                    themeSpec: themeSpec,
                    selectedTranslationIds: activeTranslationIdsForDisplay,
                    tajweedEnabled: cachedTajweedEnabled,
                    rewayah: payload.rewayah,
                    mushafScript: activeMushafScript,
                    initialScreen: payload.initialScreen,
                    wordStudyOnly: payload.wordStudyOnly,
                    unitKeys: payload.unitKeys,
                    hafsKeys: payload.hafsKeys,
                    rangeLabel: payload.rangeLabel,
                    onJumpToVerse: { key in
                        sheetCoordinator.dismissActive()
                        closePlayer()
                        onJumpToVerse(key)
                    },
                    onPlaySelection: { start, _ in
                        playFromVerseSheet(start, payload: payload)
                    },
                    onRepeatRange: { start, end in
                        openRepeatOptions(from: start, to: end, payload: payload)
                    },
                    onToggleTranslationEdition: { toggleTranslation($0) },
                    onReorderTranslationEdition: { moveTranslation(from: $0, to: $1) },
                    onOpenVerseWords: openVerseWordsAction { sheetCoordinator.dismissActive() }
                )
            )
            return
        }
        selectedVerseStudyPayload = payload
    }

    func handleFollowAlongTap() {
        guard supportsSurahControls else { return }
        if !isFollowAlongSupported {
            presentPlayerSheet(.followAlongExplainer)
            return
        }
        if followAlongUserScrolled {
            followAlongUserScrolled = false
            player.followAlongEnabled = true
        } else {
            player.followAlongEnabled.toggle()
        }
    }

    /// The mushaf layout sheet edits the settings the player reads (`PlayerBody.tsx:89`).
    var openMushafLayoutAction: (() -> Void)? {
        if let onOpenMushafLayout { return onOpenMushafLayout }
        guard let sheetCoordinator else { return nil }
        return { sheetCoordinator.present(.mushafLayout(store: nil)) }
    }

    func canShare(_ track: AudioTrack?) -> Bool {
        guard let track else { return false }
        return Self.recitationShareURL(for: track, positionMs: 0, engine: engine) != nil
    }

    func shareAction(of track: AudioTrack?, closingSheet: @escaping () -> Void) -> (() -> Void)? {
        guard canShare(track) else { return nil }
        return {
            closingSheet()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                presentShare(of: track)
            }
        }
    }

    func presentShare(of track: AudioTrack?) {
        guard let track,
              let url = Self.recitationShareURL(
                  for: track,
                  // The place belongs to what plays now.
                  positionMs: currentTrack?.id == track.id ? player.playbackState.positionMs : 0,
                  engine: engine
              )
        else { return }
        BayaanAnalytics.track(.shareCreated(url: url.absoluteString))
        shareActivityURL = url
    }

    /// Nil for adhkar, uploads and anything else that is not a recitation of the catalogue
    /// (`playerOptions.tsx:177`).
    static func recitationShareURL(
        for track: AudioTrack,
        positionMs: UInt64,
        engine: any BayaanEngineProtocol
    ) -> URL? {
        // An upload can be tagged with a reciter of the catalogue, whose own recording the link would name.
        guard track.source != .adhkar,
              !track.id.hasPrefix("upload-"),
              let surah = track.surah,
              let reciterId = track.reciterId,
              let rewayatId = track.rewayahId,
              let reciter = try? engine.reciter(id: reciterId),
              !reciter.slug.isEmpty,
              reciter.rewayat.contains(where: { $0.id == rewayatId })
        else { return nil }
        let seconds = positionMs / 1000
        return URL(
            string: engine.shareRecitationUrl(
                reciterSlug: reciter.slug,
                surahNum: surah,
                rewayahId: rewayatId,
                timestampSec: seconds > 0 ? seconds : nil
            )
        )
    }
}
