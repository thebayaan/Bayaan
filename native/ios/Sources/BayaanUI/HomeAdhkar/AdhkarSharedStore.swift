import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

// MARK: - Thin Display Helpers (100% Delegated to Rust `BayaanEngineProtocol`)

/// Zero-duplication Adhkar display helpers backed strictly by Rust (`BayaanEngineProtocol`).
/// All ordering, audio override resolution, Play-All queues, Arabic segment parsing, Quran passage
/// ranges, short category titles, tasbeeh count keys, and session state transitions execute in Rust.
public enum AdhkarMetadataLookup {
    /// Exact `getSuperCategoryDisplayTitle` (`utils/adhkarUtils.ts:223-231`).
    public static func superCategoryDisplayTitle(
        _ category: AdhkarSuperCategoryModel,
        language: LanguageCode
    ) -> String {
        if language == .ar, !category.arabicTitle.isEmpty {
            return category.arabicTitle
        }
        return category.title
    }

    /// Delegates to Rust `engine.adhkarCountKey(dhikrId:superCategoryId:)`.
    public static func countKey(
        dhikrId: String,
        superCategory: AdhkarSuperCategoryModel?,
        engine: any BayaanEngineProtocol
    ) -> String {
        (try? engine.adhkarCountKey(dhikrId: dhikrId, superCategoryId: superCategory?.id))
            ?? (superCategory?.dhikrIds != nil ? "\(superCategory!.id):\(dhikrId)" : dhikrId)
    }

    /// Delegates to Rust `engine.adhkarShortenCategoryTitle(_:)`.
    public static func shortenCategoryTitle(
        _ title: String,
        engine: any BayaanEngineProtocol
    ) -> String {
        engine.adhkarShortenCategoryTitle(title)
    }

    /// Translates an i18n key via Rust `engine.translate(_:)` with clean fallback if missing.
    public static func t(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        fallback: String
    ) -> String {
        let translated = engine.translate(key)
        if isMissingTranslation(translated, key: key) {
            return fallback
        }
        return translated
    }

    /// Translates a parameterized i18n key via Rust `engine.translateWith(key:params:)`.
    public static func tWith(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        params: [TranslationParam],
        fallback: String
    ) -> String {
        let translated = engine.translateWith(key: key, params: params)
        if isMissingTranslation(translated, key: key) {
            return fallback
        }
        return translated
    }

    /// Translates a pluralized i18n key via Rust `engine.translatePlural(key:count:params:)`.
    public static func tPlural(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        count: Int64,
        params: [TranslationParam] = [],
        fallback: String
    ) -> String {
        let translated = engine.translatePlural(key: key, count: count, params: params)
        if isMissingTranslation(translated, key: key) {
            return fallback
        }
        return translated
    }

    private static func isMissingTranslation(_ translated: String, key: String) -> Bool {
        translated.isEmpty
            || translated == key
            || (translated.contains(":") && translated.contains(".") && !translated.contains(" "))
    }
}

// MARK: - Adhkar Layout Settings Store (`store/adhkarSettingsStore.ts` 1:1, Persisted in Rust UserDb)

@MainActor
@Observable
public final class AdhkarLayoutSettingsStore {
    public static let shared = AdhkarLayoutSettingsStore()

    public static let displayMin: Int = 1
    public static let displayMax: Int = 10
    public static let actualMinFontSize: CGFloat = 10
    public static let actualFontStep: CGFloat = 4
    private static let preferenceKey = "adhkar-settings-v1"

    public static func actualFontSize(forDisplayValue step: Int) -> CGFloat {
        let clamped = min(displayMax, max(displayMin, step))
        return actualMinFontSize + CGFloat(clamped - 1) * actualFontStep
    }

    public static func displayValue(forActualFontSize size: CGFloat) -> Int {
        let raw = Int(((size - actualMinFontSize) / actualFontStep).rounded()) + 1
        return min(displayMax, max(displayMin, raw))
    }

    private struct ReadingAidsPrefs: Codable, Equatable {
        var showTranslation: Bool
        var showTransliteration: Bool
    }

    private struct PersistedPayload: Codable {
        var readingAidsByLanguage: [String: ReadingAidsPrefs]?
        // Legacy v0/v1 fields kept for backwards-compatible migration only:
        var showTranslation: Bool?
        var showTransliteration: Bool?
        var arabicReadingAids: ReadingAidsPrefs?
        var otherReadingAids: ReadingAidsPrefs?
        var arabicFontSize: Double
        var translationFontSize: Double
        var transliterationFontSize: Double
    }

    /// Default reading-aid visibility per UI language (`i18n/language.ts:80-85`):
    /// - Arabic (`ar`): readers understand Arabic -> both translation and transliteration start off.
    /// - Arabic-script non-Arabic (`ur`, `fa`): translation starts on, Latin transliteration starts off.
    /// - All other languages (`en`, etc.): both start on.
    private static func defaultReadingAids(for language: LanguageCode) -> ReadingAidsPrefs {
        let understandsArabic = (language == .ar)
        let isArabicScript = (language == .ar || language == .ur || language == .fa)
        let showEnglishReadingAids = !understandsArabic
        let showTransliteration = showEnglishReadingAids && !isArabicScript
        return ReadingAidsPrefs(
            showTranslation: showEnglishReadingAids,
            showTransliteration: showTransliteration
        )
    }

    public var showTranslation: Bool = true
    public var showTransliteration: Bool = true
    public var arabicFontSize: CGFloat = AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: 5) // 26pt
    public var translationFontSize: CGFloat = AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: 3) // 18pt
    public var transliterationFontSize: CGFloat = AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: 2) // 14pt

    @ObservationIgnored private var hasHydrated = false
    @ObservationIgnored private var activeLanguage: LanguageCode = .en
    @ObservationIgnored private var readingAidsByLanguage: [String: ReadingAidsPrefs] = [:]

    public init() {}

    public func hydrate(engine: any BayaanEngineProtocol, language: LanguageCode) {
        if !hasHydrated {
            hasHydrated = true
            if let raw = try? engine.getPreference(key: Self.preferenceKey),
               let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(PersistedPayload.self, from: data)
            {
                arabicFontSize = CGFloat(decoded.arabicFontSize)
                translationFontSize = CGFloat(decoded.translationFontSize)
                transliterationFontSize = CGFloat(decoded.transliterationFontSize)
                if let byLang = decoded.readingAidsByLanguage {
                    readingAidsByLanguage = byLang
                } else {
                    if let ar = decoded.arabicReadingAids {
                        readingAidsByLanguage[LanguageCode.ar.rawValue] = ar
                    }
                    if let other = decoded.otherReadingAids {
                        readingAidsByLanguage[LanguageCode.en.rawValue] = other
                    } else if let legacyTrans = decoded.showTranslation,
                              let legacyTranslit = decoded.showTransliteration
                    {
                        readingAidsByLanguage[LanguageCode.en.rawValue] = ReadingAidsPrefs(
                            showTranslation: legacyTrans,
                            showTransliteration: legacyTranslit
                        )
                    }
                }
            }
        }
        applyLanguage(language)
    }

    public func applyLanguage(_ language: LanguageCode) {
        activeLanguage = language
        let scoped = readingAidsByLanguage[language.rawValue] ?? Self.defaultReadingAids(for: language)
        showTranslation = scoped.showTranslation
        showTransliteration = scoped.showTransliteration
    }

    public func persist(engine: any BayaanEngineProtocol) {
        readingAidsByLanguage[activeLanguage.rawValue] = ReadingAidsPrefs(
            showTranslation: showTranslation,
            showTransliteration: showTransliteration
        )
        let payload = PersistedPayload(
            readingAidsByLanguage: readingAidsByLanguage,
            showTranslation: nil,
            showTransliteration: nil,
            arabicReadingAids: nil,
            otherReadingAids: nil,
            arabicFontSize: Double(arabicFontSize),
            translationFontSize: Double(translationFontSize),
            transliterationFontSize: Double(transliterationFontSize)
        )
        guard let data = try? JSONEncoder().encode(payload),
              let json = String(data: data, encoding: .utf8)
        else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.preferenceKey, value: json, updatedAtMs: nowMs)
    }

    public func toggleTranslation(engine: any BayaanEngineProtocol) {
        showTranslation.toggle()
        persist(engine: engine)
    }

    public func toggleTransliteration(engine: any BayaanEngineProtocol) {
        showTransliteration.toggle()
        persist(engine: engine)
    }

    public func setArabicFontSize(_ size: CGFloat, engine: any BayaanEngineProtocol) {
        arabicFontSize = size
        persist(engine: engine)
    }

    public func setTranslationFontSize(_ size: CGFloat, engine: any BayaanEngineProtocol) {
        translationFontSize = size
        persist(engine: engine)
    }

    public func setTransliterationFontSize(_ size: CGFloat, engine: any BayaanEngineProtocol) {
        transliterationFontSize = size
        persist(engine: engine)
    }
}

// MARK: - Rust-Backed Adhkar Playback Session Coordinator (425 Bundled MP3s + Evening Overrides)

/// Thin MainActor coordinator synchronizing Rust's pure `adhkarReduceSession` state machine
/// with unified M4 `BayaanAudioPlayer` (`startAdhkarSession`) and Rust `UserDb` persistence.
@MainActor
@Observable
public final class AdhkarPlaybackCoordinator {
    public static let shared = AdhkarPlaybackCoordinator()
    private static let sessionPrefKey = "adhkar-session-v1"

    public private(set) var session: AdhkarPlaybackSessionModel?
    /// Per-dhikr pre-armed repeat flags when user taps Repeat before starting single playback.
    public private(set) var armedRepeatDhikrIds: Set<String> = []
    /// Revision counter incremented on session transitions so screens can refresh cleanly.
    public private(set) var sessionRevision: Int = 0

    @ObservationIgnored private var hasHydrated = false
    @ObservationIgnored private var lastObservedStatus: PlaybackStatus = .idle
    @ObservationIgnored private var lastObservedTrackId: String?
    @ObservationIgnored private var lastObservedChannel: AudioChannelKind = .idle
    @ObservationIgnored private var activeTrackToken: UInt64 = 0
    @ObservationIgnored private var lastSkipResumeToken: UInt64 = 0
    @ObservationIgnored private weak var boundPlayer: BayaanAudioPlayer?

    public init() {}

    /// Attaches a global observer to the unified M4 `BayaanAudioPlayer` so background Play-All
    /// auto-advance, Lock-Screen Next/Prev skips, and other-audio interruptions always stay in sync
    /// regardless of which screen is currently mounted.
    public func bindGlobalPlayer(_ player: BayaanAudioPlayer, engine: any BayaanEngineProtocol) {
        guard boundPlayer !== player else { return }
        boundPlayer = player
        hydrateIfNeeded(engine: engine)
        let prevHandler = player.onUnifiedStateChanged
        player.onUnifiedStateChanged = { [weak self] updatedPlayer in
            prevHandler?(updatedPlayer)
            self?.syncFromPlayer(player: updatedPlayer, engine: engine)
        }
    }

    public var activeSessionSummary: ActiveAdhkarSessionSummaryModel? {
        guard let session, !session.items.isEmpty else { return nil }
        let idx = min(Int(session.index), session.items.count - 1)
        return ActiveAdhkarSessionSummaryModel(
            listId: session.listId,
            listTitle: session.listTitle,
            dhikrId: session.items[idx].dhikrId,
            currentIndex: UInt32(idx),
            totalItems: UInt32(session.items.count),
            isPlaying: session.status == .playing
        )
    }

    public var currentItem: AdhkarPlayAllItemModel? {
        guard let session, !session.items.isEmpty else { return nil }
        let idx = min(Int(session.index), session.items.count - 1)
        return session.items[idx]
    }

    public func isDhikrCurrent(listId: String, dhikrId: String) -> Bool {
        guard let session, session.listId == listId, let item = currentItem else { return false }
        return item.dhikrId == dhikrId
    }

    public func isDhikrPlaying(listId: String, dhikrId: String) -> Bool {
        guard isDhikrCurrent(listId: listId, dhikrId: dhikrId), let session else { return false }
        return session.status == .playing || session.status == .loading
    }

    public func isRepeatActive(listId: String, dhikrId: String) -> Bool {
        if let session, session.listId == listId, currentItem?.dhikrId == dhikrId {
            return session.mode == .single && session.loopSingle
        }
        return armedRepeatDhikrIds.contains(dhikrId)
    }

    public func playAllButtonState(listId: String, engine: any BayaanEngineProtocol) -> PlayAllButtonStateModel {
        engine.adhkarPlayAllButtonState(session: session, listId: listId)
    }

    // MARK: - Persistence Hydration (Rust UserDb + Live Catalog Validation)

    public func hydrateIfNeeded(engine: any BayaanEngineProtocol) {
        guard !hasHydrated else { return }
        hasHydrated = true
        guard let raw = try? engine.getPreference(key: Self.sessionPrefKey),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(AdhkarPlaybackSessionModel.self, from: data)
        else {
            return
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let tzOffset = Int32(TimeZone.current.secondsFromGMT())
        if let restored = try? engine.adhkarRestoreSession(
            decoded,
            tzOffsetSeconds: tzOffset,
            nowMs: nowMs
        ) {
            session = restored
            sessionRevision += 1
        } else {
            _ = try? engine.deletePreference(key: Self.sessionPrefKey)
            session = nil
        }
    }

    private func persistSession(engine: any BayaanEngineProtocol) {
        guard let session else {
            _ = try? engine.deletePreference(key: Self.sessionPrefKey)
            return
        }
        guard let data = try? JSONEncoder().encode(session),
              let json = String(data: data, encoding: .utf8)
        else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.sessionPrefKey, value: json, updatedAtMs: nowMs)
    }

    // MARK: - Intents -> Rust Reducer -> Unified M4 Audio Player

    private func buildQueue(listId: String, engine: any BayaanEngineProtocol) -> AdhkarPlayAllQueueModel? {
        if listId == "saved" {
            return try? engine.adhkarBuildPlayAllQueueForSaved()
        }
        return try? engine.adhkarBuildPlayAllQueueForSuperCategory(listId)
    }

    public func pressPlayAll(
        listId: String,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer
    ) {
        guard let queue = buildQueue(listId: listId, engine: engine), queue.playableCount > 0 else {
            return
        }
        let previous = session
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let next = engine.adhkarReduceSession(
            state: previous,
            event: .pressPlayAll(queue: queue),
            nowMs: nowMs
        )
        applyReduction(previous: previous, next: next, engine: engine, player: player)
    }

    public func pressCard(
        listId: String,
        dhikrId: String,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer
    ) {
        guard let queue = buildQueue(listId: listId, engine: engine),
              let itemIndex = queue.items.firstIndex(where: { $0.dhikrId == dhikrId })
        else {
            return
        }
        let loopSingle = armedRepeatDhikrIds.contains(dhikrId)
        let previous = session
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let next = engine.adhkarReduceSession(
            state: previous,
            event: .pressCard(queue: queue, index: UInt32(itemIndex), loopSingle: loopSingle),
            nowMs: nowMs
        )
        applyReduction(previous: previous, next: next, engine: engine, player: player)
    }

    public func toggle(engine: any BayaanEngineProtocol, player: BayaanAudioPlayer) {
        guard let previous = session else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let next = engine.adhkarReduceSession(state: previous, event: .toggle, nowMs: nowMs)
        applyReduction(previous: previous, next: next, engine: engine, player: player, resumeRestored: true)
    }

    public func stop(engine: any BayaanEngineProtocol, player: BayaanAudioPlayer) {
        let previous = session
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let next = engine.adhkarReduceSession(state: previous, event: .stop, nowMs: nowMs)
        applyReduction(previous: previous, next: next, engine: engine, player: player)
    }

    public func toggleRepeat(
        listId: String,
        dhikrId: String,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer
    ) {
        if let previous = session,
           previous.listId == listId,
           currentItem?.dhikrId == dhikrId,
           previous.mode == .single
        {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let next = engine.adhkarReduceSession(state: previous, event: .toggleLoop, nowMs: nowMs)
            session = next
            sessionRevision += 1
            if let next {
                if next.loopSingle {
                    armedRepeatDhikrIds.insert(dhikrId)
                } else {
                    armedRepeatDhikrIds.remove(dhikrId)
                }
                if player.activeChannel == .adhkar {
                    player.dispatch(.setRepeatMode(mode: next.loopSingle ? .one : .off))
                }
            }
            persistSession(engine: engine)
        } else {
            if armedRepeatDhikrIds.contains(dhikrId) {
                armedRepeatDhikrIds.remove(dhikrId)
            } else {
                armedRepeatDhikrIds.insert(dhikrId)
            }
        }
    }

    public func onReaderSwiped(
        listId: String,
        dhikrId: String,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer
    ) {
        guard let previous = session, previous.listId == listId else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let next = engine.adhkarReduceSession(
            state: previous,
            event: .swipedTo(listId: listId, dhikrId: dhikrId),
            nowMs: nowMs
        )
        applyReduction(previous: previous, next: next, engine: engine, player: player)
    }

    public func seek(
        toSeconds seconds: Double,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer
    ) {
        guard let previous = session else { return }
        let clampedMs = UInt64(max(0, seconds) * 1000.0)
        if player.activeChannel == .adhkar {
            player.dispatch(.seekTo(positionMs: clampedMs))
        }
        let durationSec = player.timeClock.durationMs > 0
            ? Double(player.timeClock.durationMs) / 1000.0
            : previous.durationSec
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        session = engine.adhkarReduceSession(
            state: previous,
            event: .positionSaved(positionSec: max(0, seconds), durationSec: durationSec),
            nowMs: nowMs
        )
        persistSession(engine: engine)
    }

    /// Synchronizes external player transitions (other audio taking focus, lock-screen pause/play,
    /// track finished / auto-advance, playback errors, lock-screen track skips) back into Rust.
    public func syncFromPlayer(player: BayaanAudioPlayer, engine: any BayaanEngineProtocol) {
        let status = player.currentPlaybackStatus
        let channel = player.activeChannel
        let trackId = player.currentTrackSummary?.id

        let prevStatus = lastObservedStatus
        let prevTrackId = lastObservedTrackId
        lastObservedStatus = status
        lastObservedChannel = channel
        lastObservedTrackId = trackId

        guard var current = session else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        // Another audio source (Main Quran / Mushaf) claimed focus -> pause Adhkar session in Rust
        // (covers both `.playing` and `.loading` per Rust `adhkar.rs:2519-2525`).
        if channel != .adhkar && channel != .idle && current.status != .paused {
            session = engine.adhkarReduceSession(state: current, event: .otherAudioStarted, nowMs: nowMs)
            sessionRevision += 1
            persistSession(engine: engine)
            return
        }

        guard channel == .adhkar else { return }

        // 1. Check Play-All auto-advance / Lock-Screen Next/Prev track changes BEFORE status transitions
        //    so track skips are never swallowed by early status returns!
        if let trackId, trackId != prevTrackId, trackId.hasPrefix("adhkar:") {
            let skippedDhikrId = String(trackId.dropFirst("adhkar:".count))
            let expectedDhikrId = current.items.indices.contains(Int(current.index))
                ? current.items[Int(current.index)].dhikrId
                : nil
            if expectedDhikrId != skippedDhikrId {
                if let skippedState = engine.adhkarReduceSession(
                    state: current,
                    event: .trackSkipped(listId: current.listId, dhikrId: skippedDhikrId),
                    nowMs: nowMs
                ) {
                    current = skippedState
                    session = skippedState
                    activeTrackToken = skippedState.trackToken
                    sessionRevision += 1
                    persistSession(engine: engine)

                    // Per contract (`home_adhkar_contract_reference.json:1051`), Lock-Screen / CarPlay
                    // Next/Previous (`trackSkipped`) always starts playback of the target playable item.
                    // When M4 `AudioCoordinator` ran a paused skip (`LoadPaused`), `player.currentPlaybackStatus`
                    // stays `.paused`. Schedule `.play` on the next main runloop turn (AFTER
                    // `executeUnifiedPlayerEffects` completes `LoadPaused`), guarded by `trackToken`,
                    // so the session never traps in `.loading` and never re-enters in a loop.
                    if skippedState.status == .loading && status == .paused && lastSkipResumeToken != skippedState.trackToken {
                        let targetToken = skippedState.trackToken
                        lastSkipResumeToken = targetToken
                        Task { @MainActor [weak self, weak player] in
                            guard let self, let player,
                                  self.session?.trackToken == targetToken,
                                  self.session?.status == .loading,
                                  player.activeChannel == .adhkar,
                                  player.currentPlaybackStatus == .paused
                            else { return }
                            player.dispatch(.play)
                        }
                        return
                    }
                }
            }
        }

        // 2. Track finished naturally -> advance via Rust `trackEnded(token:)`
        if status == .ended && prevStatus != .ended {
            let next = engine.adhkarReduceSession(
                state: current,
                event: .trackEnded(token: current.trackToken),
                nowMs: nowMs
            )
            applyReduction(previous: current, next: next, engine: engine, player: player)
            return
        }

        if status == .playing && (current.status == .loading || current.status == .paused) {
            let event: AdhkarSessionEventModel = current.status == .loading
                ? .playStarted(token: current.trackToken)
                : .playerResumed
            session = engine.adhkarReduceSession(state: current, event: event, nowMs: nowMs)
            sessionRevision += 1
            persistSession(engine: engine)
            return
        }

        if status == .paused
            && (current.status == .playing
                || (current.status == .loading && prevStatus != .paused && lastSkipResumeToken != current.trackToken))
        {
            let posSec = Double(player.timeClock.positionMs) / 1000.0
            let durSec = player.timeClock.durationMs > 0 ? Double(player.timeClock.durationMs) / 1000.0 : current.durationSec
            let pauseEvent: AdhkarSessionEventModel = current.status == .playing ? .playerPaused : .otherAudioStarted
            let pausedState = engine.adhkarReduceSession(state: current, event: pauseEvent, nowMs: nowMs)
            session = engine.adhkarReduceSession(
                state: pausedState,
                event: .positionSaved(positionSec: posSec, durationSec: durSec),
                nowMs: nowMs
            )
            sessionRevision += 1
            persistSession(engine: engine)
            return
        }

        if status == .error && prevStatus != .error {
            session = engine.adhkarReduceSession(
                state: current,
                event: .playFailed(token: current.trackToken),
                nowMs: nowMs
            )
            sessionRevision += 1
            persistSession(engine: engine)
            return
        }
    }

    // MARK: - Execution Bridge to M4 `BayaanAudioPlayer`

    private func applyReduction(
        previous: AdhkarPlaybackSessionModel?,
        next: AdhkarPlaybackSessionModel?,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        resumeRestored: Bool = false
    ) {
        session = next
        sessionRevision += 1
        persistSession(engine: engine)

        guard let next else {
            lastSkipResumeToken = 0
            if player.activeChannel == .adhkar {
                player.dispatch(.stop)
            }
            return
        }

        let tokenChanged = previous?.trackToken != next.trackToken
        let isDifferentChannel = player.activeChannel != .adhkar
        let wantsPlayback = next.status == .playing || next.status == .loading

        // Swiping while paused must NEVER auto-play! Load paused (or leave paused until user hits Play).
        if tokenChanged {
            if wantsPlayback {
                startPlaybackInPlayer(for: next, autoPlay: true, engine: engine, player: player)
            } else if player.activeChannel == .adhkar {
                startPlaybackInPlayer(for: next, autoPlay: false, engine: engine, player: player)
            }
            return
        }

        if resumeRestored && isDifferentChannel && wantsPlayback {
            startPlaybackInPlayer(for: next, autoPlay: true, engine: engine, player: player)
            return
        }

        if next.status == .paused && previous?.status != .paused {
            if player.activeChannel == .adhkar {
                player.dispatch(.pause)
            }
        } else if wantsPlayback && previous?.status == .paused {
            if player.activeChannel == .adhkar {
                let currentTrackMatches = player.currentTrackSummary?.id == currentItem.map { "adhkar:\($0.dhikrId)" }
                if currentTrackMatches {
                    player.dispatch(.play)
                } else {
                    startPlaybackInPlayer(for: next, autoPlay: true, engine: engine, player: player)
                }
            } else {
                startPlaybackInPlayer(for: next, autoPlay: true, engine: engine, player: player)
            }
        }
    }

    private func startPlaybackInPlayer(
        for session: AdhkarPlaybackSessionModel,
        autoPlay: Bool,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer
    ) {
        guard !session.items.isEmpty else { return }
        let idx = min(Int(session.index), session.items.count - 1)
        let activeItem = session.items[idx]
        activeTrackToken = session.trackToken

        // Resolve single vs play-all specs using Rust's exact audioFile (including all 19 evening overrides)
        let specs: [AdhkarItemSpecModel]
        let startIdx: UInt32

        if session.mode == .all {
            let playablePairs: [(originalIndex: Int, spec: AdhkarItemSpecModel)] = session.items.enumerated().compactMap { offset, item in
                guard let spec = makeAudioSpec(for: item, session: session, engine: engine) else { return nil }
                return (offset, spec)
            }
            guard !playablePairs.isEmpty else { return }
            specs = playablePairs.map(\.spec)
            let mappedStart = playablePairs.firstIndex(where: { $0.originalIndex == idx }) ?? 0
            startIdx = UInt32(mappedStart)
        } else {
            guard let spec = makeAudioSpec(for: activeItem, session: session, engine: engine) else { return }
            specs = [spec]
            startIdx = 0
        }

        // Apply saved `positionSec` on restored resume (both `.loading` and `.playing` statuses!)
        let startPositionMs: UInt64 = (session.positionSec > 0.5 && (session.status == .loading || session.status == .playing))
            ? UInt64(session.positionSec * 1000.0)
            : 0

        _ = try? player.startAdhkarSession(
            categoryId: session.listId,
            categoryTitle: session.listTitle,
            items: specs,
            startIndex: startIdx,
            autoPlay: autoPlay,
            startPositionMs: startPositionMs
        )
        if session.mode == .single {
            player.dispatch(.setRepeatMode(mode: session.loopSingle ? .one : .off))
        } else {
            player.dispatch(.setRepeatMode(mode: .off))
        }
    }

    private func makeAudioSpec(
        for item: AdhkarPlayAllItemModel,
        session: AdhkarPlaybackSessionModel,
        engine: any BayaanEngineProtocol
    ) -> AdhkarItemSpecModel? {
        let superId: String? = session.listId == "saved" ? nil : session.listId
        let detailed = try? engine.resolveAdhkarAudioDetailed(superId: superId, dhikrId: item.dhikrId)
        let audioFile = detailed?.audioFile ?? item.audioFile
        let remoteUrl = detailed?.remoteUrl ?? item.remoteUrl

        let resolvedSource: String?
        if let audioFile, !audioFile.isEmpty {
            resolvedSource = audioFile
        } else if let remoteUrl, !remoteUrl.isEmpty {
            resolvedSource = remoteUrl
        } else {
            resolvedSource = nil
        }

        guard let source = resolvedSource else { return nil }
        let subtitle = item.preview.isEmpty ? "Hisnul Muslim" : item.preview
        let track = AudioTrack(
            id: "adhkar:\(item.dhikrId)",
            source: .adhkar,
            title: session.listTitle,
            subtitle: subtitle,
            artist: "Hisnul Muslim",
            url: source
        )
        return AdhkarItemSpecModel(track: track, repeatCount: 1)
    }
}
