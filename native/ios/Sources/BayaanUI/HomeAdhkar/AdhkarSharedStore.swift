import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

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

    /// Title of a playable list (a super-category or `"saved"`) in the app's language. For display
    /// only: look lists up by `listId`.
    public static func listDisplayTitle(
        listId: String,
        title: String,
        arabicTitle: String?,
        engine: any BayaanEngineProtocol
    ) -> String {
        if listId == "saved" {
            return t(engine, "home:adhkar.saved", fallback: title)
        }
        if engine.currentLanguage() == .ar, let arabicTitle, !arabicTitle.isEmpty {
            return arabicTitle
        }
        return title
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
    /// Mushaf font and weight for Quran passages. Read from the mushaf settings, never saved here.
    public private(set) var quranStyle = AdhkarQuranTextStyle()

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
        refreshQuranStyle(engine: engine)
    }

    /// Call when the mushaf settings may have changed.
    public func refreshQuranStyle(engine: any BayaanEngineProtocol) {
        guard let snapshot = try? engine.getAppSettings() else { return }
        let next = AdhkarQuranTextStyle(settings: snapshot)
        if quranStyle != next { quranStyle = next }
    }

    /// Resets in-memory hydration & reading-aid state and re-hydrates from Rust `UserDb`.
    /// Call after cache/data resets so one-shot `hasHydrated` never keeps stale in-memory prefs.
    public func resetAndRehydrate(engine: any BayaanEngineProtocol, language: LanguageCode? = nil) {
        let targetLanguage = language ?? activeLanguage
        hasHydrated = false
        readingAidsByLanguage = [:]
        arabicFontSize = Self.actualFontSize(forDisplayValue: 5)
        translationFontSize = Self.actualFontSize(forDisplayValue: 3)
        transliterationFontSize = Self.actualFontSize(forDisplayValue: 2)
        let defaults = Self.defaultReadingAids(for: targetLanguage)
        showTranslation = defaults.showTranslation
        showTransliteration = defaults.showTransliteration
        hydrate(engine: engine, language: targetLanguage)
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
    /// Lists recited by Alafasy (`ALAFASY_LISTS` in `LockScreenService.ts:125`).
    private static let alafasyListIds: Set<String> = ["morning-adhkar", "evening-adhkar", "quranic-duas"]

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
    @ObservationIgnored private var clockObserverToken: UUID?
    @ObservationIgnored private var lastKnownAdhkarTrackId: String?
    @ObservationIgnored private var lastKnownAdhkarPositionSec: Double = 0
    @ObservationIgnored private var lastKnownAdhkarDurationSec: Double?
    @ObservationIgnored private var leavingForegroundObservers: [NSObjectProtocol] = []

    public init() {}

    /// Attaches a global observer to the unified M4 `BayaanAudioPlayer` so background Play-All
    /// auto-advance, Lock-Screen Next/Prev skips, and other-audio interruptions always stay in sync
    /// regardless of which screen is currently mounted.
    public func bindGlobalPlayer(_ player: BayaanAudioPlayer, engine: any BayaanEngineProtocol) {
        guard boundPlayer !== player else { return }
        if let previousPlayer = boundPlayer, let token = clockObserverToken {
            previousPlayer.timeClock.removeObserver(token)
            clockObserverToken = nil
        }
        boundPlayer = player
        hydrateIfNeeded(engine: engine)
        observeLeavingForeground(player: player, engine: engine)
        clockObserverToken = player.timeClock.addObserver { [weak self, weak player] posMs, durMs in
            guard let self, let player, player.activeChannel == .adhkar else { return }
            if let trackId = player.currentTrackSummary?.id, trackId.hasPrefix("adhkar:") {
                self.lastKnownAdhkarTrackId = trackId
            }
            self.lastKnownAdhkarPositionSec = Double(posMs) / 1000.0
            if durMs > 0 {
                self.lastKnownAdhkarDurationSec = Double(durMs) / 1000.0
            }
        }
        let prevHandler = player.onUnifiedStateChanged
        player.onUnifiedStateChanged = { [weak self] updatedPlayer in
            prevHandler?(updatedPlayer)
            self?.syncFromPlayer(player: updatedPlayer, engine: engine)
        }
    }

    /// Saves the place of a playing dhikr when the app leaves the foreground, as the `AppState`
    /// listener of `adhkarPlaybackEngine.ts` does.
    private func observeLeavingForeground(player: BayaanAudioPlayer, engine: any BayaanEngineProtocol) {
        let center = NotificationCenter.default
        leavingForegroundObservers.forEach { center.removeObserver($0) }
        #if os(iOS)
        let names = [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification]
        #else
        let names = [NSApplication.willResignActiveNotification]
        #endif
        leavingForegroundObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self, weak player] _ in
                MainActor.assumeIsolated {
                    guard let self, let player else { return }
                    self.saveLivePosition(engine: engine, player: player)
                }
            }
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
        let result: AdhkarPlaybackSessionModel?
        do {
            result = try engine.adhkarRestoreSession(decoded, tzOffsetSeconds: tzOffset, nowMs: nowMs)
        } catch {
            // The adhkar catalog is not available yet: keep the saved session for
            // `refreshAfterHydration`.
            return
        }
        if let restored = result {
            session = relocalized(restored, engine: engine)
            sessionRevision += 1
        } else {
            _ = try? engine.deletePreference(key: Self.sessionPrefKey)
            session = nil
        }
    }

    /// Restores the saved session once the background catalog load has finished, for the case where
    /// it could not be restored before. A session that already exists wins, so audio never stops.
    public func refreshAfterHydration(engine: any BayaanEngineProtocol) {
        guard session == nil else { return }
        hasHydrated = false
        hydrateIfNeeded(engine: engine)
    }

    /// Ends a paused session whose period has passed (`dropStaleSession`, `sessionPersistence.ts:180`).
    /// Call when the app becomes active and when a screen showing the session appears.
    public func dropStaleSession(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        nowMs: Int64? = nil
    ) {
        guard let session, session.status == .paused,
              engine.adhkarIsSessionExpired(
                  listId: session.listId,
                  lastActiveAtMs: session.lastActiveAtMs,
                  tzOffsetSeconds: Int32(TimeZone.current.secondsFromGMT()),
                  nowMs: nowMs ?? Int64(Date().timeIntervalSince1970 * 1000)
              )
        else { return }
        stop(engine: engine, player: player)
    }

    /// Resets in-memory session & hydration state and re-hydrates cleanly from Rust `UserDb`.
    /// Call after cache/data resets so one-shot `hasHydrated` never traps stale session state.
    public func resetAndRehydrate(engine: any BayaanEngineProtocol) {
        hasHydrated = false
        session = nil
        armedRepeatDhikrIds = []
        activeTrackToken = 0
        lastSkipResumeToken = 0
        lastObservedStatus = .idle
        lastObservedTrackId = nil
        lastObservedChannel = .idle
        lastKnownAdhkarTrackId = nil
        lastKnownAdhkarPositionSec = 0
        lastKnownAdhkarDurationSec = nil
        if let player = boundPlayer, player.activeChannel == .adhkar {
            player.dispatch(.stop)
        }
        sessionRevision += 1
        hydrateIfNeeded(engine: engine)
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
        let built: AdhkarPlayAllQueueModel?
        if listId == "saved" {
            built = try? engine.adhkarBuildPlayAllQueueForSaved()
        } else {
            built = try? engine.adhkarBuildPlayAllQueueForSuperCategory(listId)
        }
        guard let queue = built else { return nil }
        return AdhkarPlayAllQueueModel(
            listId: queue.listId,
            listTitle: AdhkarMetadataLookup.listDisplayTitle(
                listId: listId,
                title: queue.listTitle,
                arabicTitle: queue.listArabicTitle,
                engine: engine
            ),
            listArabicTitle: queue.listArabicTitle,
            items: queue.items,
            playableCount: queue.playableCount,
            firstPlayableIndex: queue.firstPlayableIndex
        )
    }

    /// Rust restores a session with the list's English title.
    private func relocalized(
        _ restored: AdhkarPlaybackSessionModel,
        engine: any BayaanEngineProtocol
    ) -> AdhkarPlaybackSessionModel {
        guard let title = buildQueue(listId: restored.listId, engine: engine)?.listTitle,
              title != restored.listTitle
        else { return restored }
        return AdhkarPlaybackSessionModel(
            listId: restored.listId,
            listTitle: title,
            items: restored.items,
            index: restored.index,
            mode: restored.mode,
            loopSingle: restored.loopSingle,
            status: restored.status,
            error: restored.error,
            trackToken: restored.trackToken,
            positionSec: restored.positionSec,
            durationSec: restored.durationSec,
            lastActiveAtMs: restored.lastActiveAtMs
        )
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
        let reduced = engine.adhkarReduceSession(
            state: previous,
            event: .pressPlayAll(queue: queue),
            nowMs: nowMs
        )
        let next = saveLivePositionIfPausing(
            previous: previous,
            next: reduced,
            engine: engine,
            player: player,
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
        // The press uses the arm up: from here on the session carries the loop.
        let loopSingle = armedRepeatDhikrIds.remove(dhikrId) != nil
        let previous = session
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let reduced = engine.adhkarReduceSession(
            state: previous,
            event: .pressCard(queue: queue, index: UInt32(itemIndex), loopSingle: loopSingle),
            nowMs: nowMs
        )
        let next = saveLivePositionIfPausing(
            previous: previous,
            next: reduced,
            engine: engine,
            player: player,
            nowMs: nowMs
        )
        applyReduction(previous: previous, next: next, engine: engine, player: player)
    }

    /// The Adhkar widget's play button (`widgetPlayEvents`, `widgetPlay.ts:9`). It always plays, never
    /// pauses: it starts Play All from the widget's dhikr (or the next one with audio), or resumes and
    /// moves an existing Play All of that list there.
    public func playFromWidget(
        listId: String,
        dhikrId: String?,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer
    ) {
        // A tap can launch the app; a later first hydration would replace the session started here.
        hydrateIfNeeded(engine: engine)
        guard let queue = buildQueue(listId: listId, engine: engine) else { return }
        let requested = dhikrId.flatMap { id in queue.items.firstIndex(where: { $0.dhikrId == id }) } ?? 0
        guard let targetId = queue.items.dropFirst(requested).first(where: { $0.playable })?.dhikrId else { return }

        let previous = session
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        var next = previous
        if previous?.mode != .all || previous?.listId != listId {
            next = engine.adhkarReduceSession(state: previous, event: .pressPlayAll(queue: queue), nowMs: nowMs)
        } else if isDhikrCurrent(listId: listId, dhikrId: targetId) {
            guard previous?.status == .paused else { return }
            next = engine.adhkarReduceSession(state: previous, event: .toggle, nowMs: nowMs)
        }
        // Plays the target even when paused; does nothing when it is already the current dhikr.
        next = engine.adhkarReduceSession(
            state: next,
            event: .trackSkipped(listId: listId, dhikrId: targetId),
            nowMs: nowMs
        )
        applyReduction(previous: previous, next: next, engine: engine, player: player, resumeRestored: true)
    }

    public func toggle(engine: any BayaanEngineProtocol, player: BayaanAudioPlayer) {
        guard let previous = session else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let reduced = engine.adhkarReduceSession(state: previous, event: .toggle, nowMs: nowMs)
        let next = saveLivePositionIfPausing(
            previous: previous,
            next: reduced,
            engine: engine,
            player: player,
            nowMs: nowMs
        )
        applyReduction(previous: previous, next: next, engine: engine, player: player, resumeRestored: true)
    }

    public func stop(engine: any BayaanEngineProtocol, player: BayaanAudioPlayer) {
        let previous = session
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let next = engine.adhkarReduceSession(state: previous, event: .stop, nowMs: nowMs)
        applyReduction(previous: previous, next: next, engine: engine, player: player)
    }

    /// Repeat armed before playing lasts only as long as the reader it was armed in.
    public func clearArmedRepeat() {
        armedRepeatDhikrIds = []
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
            if let next, player.activeChannel == .adhkar {
                player.dispatch(.setRepeatMode(mode: next.loopSingle ? .one : .off))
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
        let expectedTrackId = currentItem.map { "adhkar:\($0.dhikrId)" }
        // Otherwise the player's clip and duration belong to other audio: only keep the position, as
        // the place where this clip will start.
        let isLoaded = player.activeChannel == .adhkar
            && (player.currentTrackSummary == nil || player.currentTrackSummary?.id == expectedTrackId)
        let durMs = isLoaded ? max(player.effectiveDurationMs, player.timeClock.durationMs) : 0
        let durationSec = durMs > 0
            ? Double(durMs) / 1000.0
            : previous.durationSec
        var clampedSec = max(0, seconds)
        if let durationSec, durationSec > 0 {
            clampedSec = min(clampedSec, durationSec)
        }
        if isLoaded {
            player.dispatch(.seekTo(positionMs: UInt64(clampedSec * 1000.0)))
        }
        if let expectedTrackId {
            lastKnownAdhkarTrackId = expectedTrackId
        }
        lastKnownAdhkarPositionSec = clampedSec
        if let durationSec {
            lastKnownAdhkarDurationSec = durationSec
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        session = engine.adhkarReduceSession(
            state: previous,
            event: .positionSaved(positionSec: clampedSec, durationSec: durationSec),
            nowMs: nowMs
        )
        sessionRevision += 1
        persistSession(engine: engine)
    }

    private func currentAdhkarPosition(
        for targetSession: AdhkarPlaybackSessionModel,
        previousStatus: AdhkarPlaybackStatusModel,
        player: BayaanAudioPlayer
    ) -> (positionSec: Double, durationSec: Double?)? {
        guard !targetSession.items.isEmpty else { return nil }
        let idx = min(Int(targetSession.index), targetSession.items.count - 1)
        let expectedTrackId = "adhkar:\(targetSession.items[idx].dhikrId)"

        if player.activeChannel == .adhkar,
           (player.currentTrackSummary == nil || player.currentTrackSummary?.id == expectedTrackId)
        {
            let liveMs = player.playbackState.positionMs
            let clockMs = player.timeClock.positionMs
            let posMs = liveMs > 0 ? liveMs : clockMs
            let durMs = max(player.effectiveDurationMs, player.timeClock.durationMs)
            // Guard against clobbering a restored position with 0 while AVPlayer is still loading.
            let posSec = (posMs == 0 && previousStatus == .loading && targetSession.positionSec > 0)
                ? targetSession.positionSec
                : (Double(posMs) / 1000.0)
            let durSec: Double? = durMs > 0 ? (Double(durMs) / 1000.0) : targetSession.durationSec
            return (posSec, durSec)
        }

        if lastKnownAdhkarTrackId == expectedTrackId, lastKnownAdhkarPositionSec > 0 {
            let durSec = lastKnownAdhkarDurationSec ?? targetSession.durationSec
            return (lastKnownAdhkarPositionSec, durSec)
        }

        return nil
    }

    private func saveLivePositionIfPausing(
        previous: AdhkarPlaybackSessionModel?,
        next: AdhkarPlaybackSessionModel?,
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer,
        nowMs: Int64
    ) -> AdhkarPlaybackSessionModel? {
        guard let previous,
              let next,
              previous.trackToken == next.trackToken,
              previous.status != .paused,
              next.status == .paused,
              let captured = currentAdhkarPosition(
                  for: next,
                  previousStatus: previous.status,
                  player: player
              )
        else {
            return next
        }
        return engine.adhkarReduceSession(
            state: next,
            event: .positionSaved(positionSec: captured.positionSec, durationSec: captured.durationSec),
            nowMs: nowMs
        ) ?? next
    }

    /// Saves the place of a session that is playing. Call when the app leaves the foreground.
    public func saveLivePosition(engine: any BayaanEngineProtocol, player: BayaanAudioPlayer) {
        guard let current = session, current.status != .paused,
              let captured = currentAdhkarPosition(for: current, previousStatus: current.status, player: player),
              let saved = engine.adhkarReduceSession(
                  state: current,
                  event: .positionSaved(positionSec: captured.positionSec, durationSec: captured.durationSec),
                  nowMs: Int64(Date().timeIntervalSince1970 * 1000)
              )
        else { return }
        session = saved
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
        // (covers both `.playing` and `.loading` per Rust `adhkar.rs:2519-2525`) and preserve last position.
        if channel != .adhkar && channel != .idle && current.status != .paused {
            let pausedState = engine.adhkarReduceSession(state: current, event: .otherAudioStarted, nowMs: nowMs)
            session = saveLivePositionIfPausing(
                previous: current,
                next: pausedState,
                engine: engine,
                player: player,
                nowMs: nowMs
            )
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
                    lastKnownAdhkarTrackId = trackId
                    lastKnownAdhkarPositionSec = 0
                    lastKnownAdhkarDurationSec = nil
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
            let pauseEvent: AdhkarSessionEventModel = current.status == .playing ? .playerPaused : .otherAudioStarted
            let pausedState = engine.adhkarReduceSession(state: current, event: pauseEvent, nowMs: nowMs)
            session = saveLivePositionIfPausing(
                previous: current,
                next: pausedState,
                engine: engine,
                player: player,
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
            lastKnownAdhkarTrackId = nil
            lastKnownAdhkarPositionSec = 0
            lastKnownAdhkarDurationSec = nil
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
        let artworkUrl = BayaanAssetResolver.shared.adhkarImageFileURL(superId: session.listId)?.absoluteString

        // Resolve single vs play-all specs using Rust's exact audioFile (including all 19 evening overrides)
        let specs: [AdhkarItemSpecModel]
        let startIdx: UInt32

        if session.mode == .all {
            let playablePairs: [(originalIndex: Int, spec: AdhkarItemSpecModel)] = session.items.enumerated().compactMap { offset, item in
                guard let spec = makeAudioSpec(for: item, at: offset, session: session, artworkUrl: artworkUrl, engine: engine) else { return nil }
                return (offset, spec)
            }
            guard !playablePairs.isEmpty else { return }
            specs = playablePairs.map(\.spec)
            let mappedStart = playablePairs.firstIndex(where: { $0.originalIndex == idx }) ?? 0
            startIdx = UInt32(mappedStart)
        } else {
            guard let spec = makeAudioSpec(for: activeItem, at: idx, session: session, artworkUrl: artworkUrl, engine: engine) else { return }
            specs = [spec]
            startIdx = 0
        }

        // Apply saved `positionSec` on restored resume (both `.loading` and `.playing` statuses!)
        let startPositionMs: UInt64 = (session.positionSec > 0.5 && (session.status == .loading || session.status == .playing))
            ? UInt64(session.positionSec * 1000.0)
            : 0

        lastKnownAdhkarTrackId = "adhkar:\(activeItem.dhikrId)"
        lastKnownAdhkarPositionSec = Double(startPositionMs) / 1000.0
        lastKnownAdhkarDurationSec = session.durationSec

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

    /// "Morning Adhkar · 4 of 23" (`adhkarLockScreenTitle`, `LockScreenService.ts:116`): the place in the
    /// session's list, since a single dhikr is the only item in the player's own queue.
    private func lockScreenTitle(
        itemIndex: Int,
        session: AdhkarPlaybackSessionModel,
        engine: any BayaanEngineProtocol
    ) -> String {
        let current = engine.formatNumber(Int64(itemIndex + 1))
        let total = engine.formatNumber(Int64(session.items.count))
        let position = AdhkarMetadataLookup.tWith(
            engine,
            "home:adhkar.position",
            params: [
                TranslationParam(key: "current", value: current),
                TranslationParam(key: "total", value: total),
            ],
            fallback: engine.currentLanguage() == .ar ? "\(current) من \(total)" : "\(current) of \(total)"
        )
        return "\(session.listTitle) · \(position)"
    }

    private func lockScreenArtist(listId: String, engine: any BayaanEngineProtocol) -> String {
        guard Self.alafasyListIds.contains(listId) else { return "Bayaan" }
        return AdhkarMetadataLookup.t(
            engine,
            "settings:credits.items.alafasyTitle",
            fallback: "Mishary Rashid Alafasy"
        )
    }

    private func makeAudioSpec(
        for item: AdhkarPlayAllItemModel,
        at itemIndex: Int,
        session: AdhkarPlaybackSessionModel,
        artworkUrl: String?,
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
            title: lockScreenTitle(itemIndex: itemIndex, session: session, engine: engine),
            subtitle: subtitle,
            artist: lockScreenArtist(listId: session.listId, engine: engine),
            artworkUrl: artworkUrl,
            url: source
        )
        return AdhkarItemSpecModel(track: track, repeatCount: 1)
    }
}
