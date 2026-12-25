import BayaanCoreModels
import Foundation
import SwiftUI

extension MushafReaderStore {
    // MARK: - Derived Contract Properties

    public var script: MushafScript { rendererResolution.layoutScript }
    /// Canonical active script preserving all 4 renderers (`.madani1405`, `.madani1421`, `.indoPak`, `.qcfV2`)
    /// for settings persistence and Share Studio font resolution.
    public var activeSettingsScript: MushafScript { renderer.settingsScript }
    public var totalPages: UInt16 { rendererResolution.totalPages }
    public var drawsQcf: Bool { rendererResolution.usesQcfGlyphs }
    public var effectiveTajweedEnabled: Bool { tajweedEnabled && rendererResolution.tajweedAllowed }
    public var effectiveRewayahDiffsEnabled: Bool { showRewayahDiffs && rewayah != .hafs }
    public var isRecitationAvailable: Bool {
        #if os(iOS)
        return rewayah == .hafs
        #else
        return false
        #endif
    }

    /// Returns `true` iff hidden-text masking should actively hide unrevealed words on Mushaf pages:
    /// strictly gated on `recitationHideText`, an active Hafs recitation take (`isRecitationActive`),
    /// and Hafs recitation availability (`useRecitationHiddenText.ts:30-36`).
    public func effectiveRecitationHideText(isRecitationActive: Bool) -> Bool {
        recitationHideText && isRecitationActive && isRecitationAvailable
    }

    public var themeSpec: MushafReadingThemeSpec {
        if let def = readingThemeDefinitions.first(where: { $0.id == readingThemeId.rawValue }) {
            return MushafReadingThemeSpec.from(definition: def)
        }
        return MushafReadingThemeSpec.spec(for: readingThemeId)
    }

    public var language: LanguageCode { engine.currentLanguage() }

    /// Strictly true ONLY when the Mushaf audio channel owns active playback — never
    /// hijacked by outside `.main` Quran playback or `.adhkar` playback (`develop-ref` parity).
    public var isMushafAudioChannel: Bool {
        player.playbackState.activeSource == .mushaf
            || player.activeChannel == .mushaf
            || player.mushafState.active
    }

    public var activePlayingVerse: VerseKey? {
        guard isAudioActive else { return nil }
        guard player.mushafState.active else { return player.activeVerseKey }
        return Self.recitedVerse(
            in: player.mushafState,
            isInBasmalaIntro: player.isInBasmalaIntro && player.activeChannel == .mushaf
        )
    }

    /// First Hafs verse of the timing entry the reader's player is on. The player's own `activeVerseKey`
    /// lags behind it while paused, and still names the previous recitation while a surah loads.
    nonisolated static func recitedVerse(
        in state: MushafPlaybackSnapshotModel,
        isInBasmalaIntro: Bool
    ) -> VerseKey? {
        guard state.active, state.hasTimestamps, !isInBasmalaIntro,
              let first = state.currentVerseKeys.first
        else { return nil }
        return try? VerseKey.parse(first)
    }

    public var isAudioActive: Bool {
        (isMushafAudioChannel && player.playbackState.status != .idle)
            || player.mushafState.active
    }
    /// Whether ambient sound has a recitation to go with: the reader's, or the Quran player's behind it.
    var isAnyRecitationPlaying: Bool {
        isAudioPlaying || player.isActivelyPlaying || player.currentPlaybackStatus == .loading
    }

    public var isAudioPlaying: Bool {
        guard isMushafAudioChannel else { return false }
        if player.mushafState.active {
            return !player.mushafState.paused
        }
        return player.playbackState.status == .playing
    }
    public var isAudioLoading: Bool {
        guard isMushafAudioChannel else { return false }
        // The state is the main player's while it has taken over from a paused reader.
        if player.mushafState.active, player.activeChannel != .mushaf { return false }
        return player.playbackState.status == .loading || player.playbackState.status == .buffering
    }
    public var playbackRate: Float {
        player.mushafState.active ? player.mushafState.rate : savedPlaybackRate
    }

    public var audioNumberingMode: MushafPlaybackNumberingMode {
        let session = player.mushafState
        return session.active && session.numberingMode == .disabled ? .disabled : .tracked
    }

    /// The verse asked for, when the surah plays from its beginning instead.
    public var audioIgnoredStartVerseKey: String? {
        let session = player.mushafState
        return session.active ? session.ignoredStartVerseKey : nil
    }

    /// Why the reader's last start plays nothing (a `MushafPlaybackErrorCode`).
    public var audioTimestampError: String? {
        // A later start on another screen has its own failures, and its own notice.
        guard player.mushafStartedByReader, !player.mushafState.active, let start = readerStart else { return nil }
        let onDevice = engine.timestampsLocalSurahStatus(rewayatId: start.rewayatId, surah: start.surah).isCached
        // The catalogue is only asked when the timings are not here, not on every redraw after a playback.
        return MushafReaderPlaybackRules.startError(
            reported: player.lastMushafErrorMessage,
            timingsOnDevice: onDevice,
            reciterHasTimings: !onDevice && recordingHasTimings(start)
        )?.rawValue
    }

    private func recordingHasTimings(_ start: ReaderStart) -> Bool {
        let reciter = try? engine.reciter(id: start.reciterId)
        guard let stream = reciter?.rewayat.first(where: { $0.id == start.rewayatId }), stream.hasTimestamps
        else { return false }
        return stream.timestampsSurahList.isEmpty || stream.timestampsSurahList.contains(start.surah)
    }

    public func clearAudioTimestampError() {
        readerStart = nil
    }
    public var activeReciterName: String {
        activeReciterName(for: language)
    }

    /// Resolves the localized display name for any Mushaf reciter dynamically for `language`
    /// so toolbar pills, playback options sheets, and player metadata update immediately on language switch.
    public func reciterDisplayName(
        for reciterId: String,
        fallbackName: String? = nil,
        language: LanguageCode? = nil
    ) -> String {
        let resolvedLang = language ?? self.language
        let isArabic = resolvedLang == .ar || engine.isLanguageRTL(resolvedLang)
        if !reciterId.isEmpty,
           let localized = try? engine.reciterDisplayName(reciterId: reciterId, arabic: isArabic) {
            let trimmed = localized.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if let fallbackName {
            let trimmed = fallbackName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if !reciterId.isEmpty,
           let cached = availableReciters.first(where: { $0.reciterId == reciterId })?.name {
            let trimmed = cached.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return translatedOrFallback(
            "settings:credits.items.alafasyTitle",
            fallback: isArabic ? "مشاري راشد العفاسي" : "Mishary Rashid Alafasy"
        )
    }

    public func reciterDisplayName(
        _ reciter: ReciterOptionModel,
        language: LanguageCode? = nil
    ) -> String {
        reciterDisplayName(for: reciter.reciterId, fallbackName: reciter.name, language: language)
    }

    public func activeReciterName(for language: LanguageCode) -> String {
        let cached = availableReciters.first(where: { $0.reciterId == activeReciterId })?.name
        return reciterDisplayName(for: activeReciterId, fallbackName: cached, language: language)
    }

    /// The note under a translation of a Hafs verse that the shown rewayah divides.
    public func sharedTranslationNote(_ verse: SharedHafsVerse) -> String {
        BayaanPlayerStudyL10n.tWith(
            "native:verseUnits.sharedTranslation",
            params: [
                TranslationParam(key: "hafs", value: verse.hafsKey.keyString),
                TranslationParam(key: "rewayah", value: localizedShortRewayahLabel(rewayah)),
                TranslationParam(key: "verses", value: SharedHafsVerse.list(verse.unitKeys, language: language)),
            ],
            engine: engine,
            language: language,
            en: "Translation of all of Hafs {{hafs}}, which {{rewayah}} divides between verses {{verses}}.",
            ar: "ترجمة الآية {{hafs}} برواية حفص كاملةً، وهي في رواية {{rewayah}} مقسومة بين {{verses}}."
        )
    }

    /// Resolves the localized short label for a bundled rewayah using bundled `content:rewayah.short.*` keys.
    public func localizedShortRewayahLabel(_ id: RewayahId) -> String {
        let keySlug: String
        switch id {
        case .hafs: keySlug = "hafs"
        case .warsh: keySlug = "warsh"
        case .qalun: keySlug = "qalun"
        case .shubah: keySlug = "shubah"
        case .duri: keySlug = "al-duri-abi-amr"
        case .susi: keySlug = "al-susi"
        case .bazzi: keySlug = "al-bazzi"
        case .qunbul: keySlug = "qunbul"
        }
        let key = "content:rewayah.short.\(keySlug)"
        let translated = engine.translateLocalized(key, localizeDigits: true)
        if !translated.isEmpty && translated != key {
            return translated
        }
        if engine.isLanguageRTL(language) {
            if let entry = rewayahTaxonomy.first(where: { $0.bundledId == id }), !entry.shortNameArabic.isEmpty {
                return entry.shortNameArabic
            }
            switch id {
            case .hafs: return "حفص"
            case .warsh: return "ورش"
            case .qalun: return "قالون"
            case .shubah: return "شعبة"
            case .duri: return "الدوري (أبو عمرو)"
            case .susi: return "السوسي"
            case .bazzi: return "البزي"
            case .qunbul: return "قنبل"
            }
        }
        return MushafMetadata.shortRewayahLabel(id)
    }
    public var hasActiveAbRepeat: Bool {
        isAbRepeatActive && repeatRangeStart != nil && repeatRangeEnd != nil
    }

    /// Anchor verse highlighted on canvas / Reading List; strictly `nil` when opened in
    /// `wordStudyOnly` mode (e.g. Warsh unnumbered Fatiha Basmala `1:0`).
    public var selectedVerseForHighlight: VerseKey? {
        guard let hit = selectedHit, !hit.wordStudyOnly else { return nil }
        return hit.verseKey
    }

    public var selectedVerseKeysOnCanvas: Set<VerseKey> {
        if let drag = activeDragSelection, !drag.isEmpty {
            return Set(drag.parsedHafsVerseKeys)
        }
        if let payload = activeSelectionPayload, !payload.wordStudyOnly {
            return Set(payload.hafsKeys)
        }
        if let hit = selectedHit, !hit.wordStudyOnly {
            return Set(hit.hafsKeys)
        }
        return []
    }

    /// Selection, playback and saved marks in the verses the shown rewayah counts.
    public var verseBands: MushafVerseBands {
        // Between a rewayah switch and its first loaded page no verse of the new text is known.
        let isCurrent = verseUnits.rewayah == rewayah
        let units = isCurrent ? verseUnits : MushafShownVerses(rewayah: rewayah)
        return MushafVerseBands(
            selected: selectedBand(units),
            playing: playingBand(units),
            bookmarked: isCurrent ? bookmarkedBand : .empty,
            highlighted: isCurrent ? highlightedBands : [:]
        )
    }

    private func selectedBand(_ units: MushafShownVerses) -> MushafVerseBand {
        if let drag = activeDragSelection, !drag.isEmpty { return units.selected(drag) }
        guard let payload = activeSelectionPayload, !payload.wordStudyOnly else { return .empty }
        return units.selected(unitKeys: payload.unitKeys, hafsKeys: payload.hafsKeys)
    }

    /// The player's verse timings while they belong to what the reader plays: they are the main player's
    /// while it has taken over from a paused reader.
    var readerTimingMapping: SurahTimingMappingModel? {
        player.mushafState.active && player.activeChannel != .mushaf ? nil : player.currentSurahMapping
    }

    private func playingBand(_ units: MushafShownVerses) -> MushafVerseBand {
        let session = player.mushafState
        let mapping = readerTimingMapping
        let entry = session.active
            ? MushafShownVerses.recitedEntry(in: session, mapping: mapping)
            : player.currentMappedAyah
        // The entry is ahead of `activePlayingVerse` when the reader skips a verse while paused.
        let recited = entry.flatMap { $0.primaryHafsAyah > 0 ? VerseKey(surah: $0.surah, ayah: $0.primaryHafsAyah) : nil }
        return units.playing(
            activePlayingVerse.map { recited ?? $0 },
            entry: entry,
            mapping: mapping,
            sessionVerseKeys: session.active ? session.currentVerseKeys : []
        )
    }

    /// The surah whose opening basmala the reader's player is reciting: its basmala line is lit instead of a verse.
    public var playingBasmalaSurah: UInt16? {
        guard isAudioActive else { return nil }
        guard player.mushafState.active else {
            return player.isInBasmalaIntro ? player.playbackState.currentTrack?.surah : nil
        }
        return Self.recitedBasmalaSurah(
            in: player.mushafState,
            isInBasmalaIntro: player.isInBasmalaIntro && player.activeChannel == .mushaf
        )
    }

    nonisolated static func recitedBasmalaSurah(
        in state: MushafPlaybackSnapshotModel,
        isInBasmalaIntro: Bool
    ) -> UInt16? {
        guard state.active, state.numberingMode != .disabled, isInBasmalaIntro, state.currentSurah > 0 else { return nil }
        return state.currentSurah
    }

    /// The surah the header names on the current page.
    public var headerSurah: SurahMeta? {
        MushafMetadata.headerSurah(page: currentPage, asked: askedSurah, surahs: surahs, script: script)
    }

    public var headerSurahId: UInt16? { headerSurah?.id }
}
