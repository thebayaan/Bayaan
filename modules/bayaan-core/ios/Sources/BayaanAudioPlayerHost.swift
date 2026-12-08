import AVFoundation
import Foundation
import MediaPlayer
import SQLite3
import SwiftUI
import UIKit

// MARK: - Data Models (1:1 Match to MushafPlayerOptionsSheet, VersePicker, ReciterPicker & mushafPlayerStore)

struct BayaanReciterItem: Identifiable, Equatable {
    var id: String { rewayatId }
    let rewayatId: String
    let reciterId: String
    let reciterName: String
    let arabicName: String
    let imageUrl: String
    let rewayahName: String
    let style: String
    let serverUrl: String
    let isFavorite: Bool
}

struct BayaanVerseEndpoint: Equatable, Comparable {
    var surah: Int
    var ayah: Int

    var key: String { "\(surah):\(ayah)" }

    static func < (lhs: BayaanVerseEndpoint, rhs: BayaanVerseEndpoint) -> Bool {
        if lhs.surah != rhs.surah { return lhs.surah < rhs.surah }
        return lhs.ayah < rhs.ayah
    }
}

struct BayaanAyahTimestamp: Equatable {
    let surahNumber: Int
    let ayahNumber: Int
    let timestampFromMs: Double
    let timestampToMs: Double
}

// MARK: - Canonical Surah Ayah Counts (Hafs 1..114)

enum BayaanSurahMetadata {
    static let ayahCounts: [Int] = [
        7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
        112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88, 75, 85, 54, 53,
        89, 59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12,
        12, 30, 52, 52, 44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26,
        30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6,
    ]

    static let juzStartVerses: [(juz: Int, surah: Int, ayah: Int)] = [
        (1, 1, 1), (2, 2, 142), (3, 2, 253), (4, 3, 93), (5, 4, 24), (6, 4, 148),
        (7, 5, 82), (8, 6, 111), (9, 7, 88), (10, 8, 41), (11, 9, 93), (12, 11, 6),
        (13, 12, 53), (14, 15, 1), (15, 17, 1), (16, 18, 75), (17, 21, 1), (18, 23, 1),
        (19, 25, 21), (20, 27, 56), (21, 29, 46), (22, 33, 31), (23, 36, 28), (24, 39, 32),
        (25, 41, 47), (26, 46, 1), (27, 51, 31), (28, 58, 1), (29, 67, 1), (30, 78, 1),
    ]

    static func ayahCount(forSurah surah: Int) -> Int {
        guard surah >= 1 && surah <= ayahCounts.count else { return 7 }
        return ayahCounts[surah - 1]
    }

    static func countVerses(from start: BayaanVerseEndpoint, to end: BayaanVerseEndpoint) -> Int {
        let a = min(start, end)
        let b = max(start, end)
        if a.surah == b.surah {
            return max(1, b.ayah - a.ayah + 1)
        }
        var total = max(0, ayahCount(forSurah: a.surah) - a.ayah + 1)
        if a.surah + 1 < b.surah {
            for s in (a.surah + 1)..<b.surah {
                total += ayahCount(forSurah: s)
            }
        }
        total += b.ayah
        return max(1, total)
    }

    static func advance(_ ep: BayaanVerseEndpoint, by delta: Int) -> BayaanVerseEndpoint {
        var s = ep.surah
        var a = ep.ayah + delta
        while a > ayahCount(forSurah: s) && s < 114 {
            a -= ayahCount(forSurah: s)
            s += 1
        }
        a = min(a, ayahCount(forSurah: s))
        return BayaanVerseEndpoint(surah: s, ayah: max(1, a))
    }

    static func juzForVerse(_ ep: BayaanVerseEndpoint) -> Int {
        for idx in stride(from: juzStartVerses.count - 1, through: 0, by: -1) {
            let entry = juzStartVerses[idx]
            if ep >= BayaanVerseEndpoint(surah: entry.surah, ayah: entry.ayah) {
                return entry.juz
            }
        }
        return 1
    }

    static func juzRange(_ juz: Int) -> (start: BayaanVerseEndpoint, end: BayaanVerseEndpoint) {
        let idx = max(0, min(juzStartVerses.count - 1, juz - 1))
        let cur = juzStartVerses[idx]
        let start = BayaanVerseEndpoint(surah: cur.surah, ayah: cur.ayah)
        if idx + 1 < juzStartVerses.count {
            let next = juzStartVerses[idx + 1]
            if next.ayah > 1 {
                return (start, BayaanVerseEndpoint(surah: next.surah, ayah: next.ayah - 1))
            } else {
                let prevSurah = max(1, next.surah - 1)
                return (start, BayaanVerseEndpoint(surah: prevSurah, ayah: ayahCount(forSurah: prevSurah)))
            }
        }
        return (start, BayaanVerseEndpoint(surah: 114, ayah: 6))
    }
}

// MARK: - Pure Native AVPlayer Verse-by-Verse Playback Engine (`MushafAudioService.ts` 1:1)

final class BayaanMushafAudioEngine: NSObject {
    static let shared = BayaanMushafAudioEngine()

    var onStateEvent: (([String: Any]) -> Void)?

    private var player: AVPlayer?
    private var pollTimer: Timer?
    private var endObserver: NSObjectProtocol?
    private var sessionToken: UInt64 = 0

    private var currentSurah: Int = 0
    private var currentAyah: Int = 0
    private var currentRewayatId: String = ""
    private var currentServerUrl: String = ""
    private var currentReciterName: String = ""
    private var timestamps: [BayaanAyahTimestamp] = []
    private var rate: Float = 1.0
    private var verseRepeatCount: Int = 1
    private var rangeRepeatCount: Int = 1
    private var versePlayCount: Int = 1
    private var rangePlayCount: Int = 1
    private var rangeStart: BayaanVerseEndpoint? = nil
    private var rangeEnd: BayaanVerseEndpoint? = nil
    private var isPlaying: Bool = false
    private var isPaused: Bool = false
    private var inBasmalaIntro: Bool = false
    private var seekSettleTicks: Int = 0

    private override init() {
        super.init()
        configureRemoteCommands()
    }

    func startPlayback(
        rewayatId: String,
        reciterName: String,
        serverUrl: String,
        surah: Int,
        startAyah: Int,
        rangeStart: BayaanVerseEndpoint?,
        rangeEnd: BayaanVerseEndpoint?,
        verseRepeat: Int,
        rangeRepeat: Int,
        rate: Float
    ) {
        sessionToken &+= 1
        let token = sessionToken
        stopInternal(emitIdle: false)

        self.currentRewayatId = rewayatId
        self.currentReciterName = reciterName
        self.currentServerUrl = serverUrl
        self.currentSurah = surah
        self.currentAyah = startAyah
        self.rangeStart = rangeStart
        self.rangeEnd = rangeEnd
        self.verseRepeatCount = verseRepeat
        self.rangeRepeatCount = rangeRepeat
        self.versePlayCount = 1
        self.rangePlayCount = 1
        self.rate = max(0.5, min(2.0, rate))

        emit(["type": "state", "playbackState": "loading", "surah": surah, "ayah": startAyah])

        loadSurahAndPlay(surah: surah, targetAyah: startAyah, token: token)
    }

    func setRate(_ newRate: Float) {
        let clamped = max(0.5, min(2.0, newRate))
        self.rate = clamped
        if let player, isPlaying && !isPaused {
            player.rate = clamped
        }
    }

    func pause() {
        guard let player, isPlaying else { return }
        isPaused = true
        player.pause()
        emit(["type": "state", "playbackState": "paused", "surah": currentSurah, "ayah": currentAyah])
    }

    func resume() {
        guard let player, isPlaying else { return }
        isPaused = false
        player.playImmediately(atRate: rate)
        emit(["type": "state", "playbackState": "playing", "surah": currentSurah, "ayah": currentAyah])
    }

    func nextVerse() {
        guard isPlaying, !timestamps.isEmpty else { return }
        versePlayCount = 1
        if let idx = timestamps.firstIndex(where: { $0.ayahNumber == currentAyah }), idx + 1 < timestamps.count {
            seekToAyah(timestamps[idx + 1].ayahNumber)
        } else {
            handleSurahFinished(skipped: true)
        }
    }

    func previousVerse() {
        guard isPlaying, !timestamps.isEmpty else { return }
        versePlayCount = 1
        if let idx = timestamps.firstIndex(where: { $0.ayahNumber == currentAyah }), idx > 0 {
            seekToAyah(timestamps[idx - 1].ayahNumber)
        } else if currentSurah > 1 {
            let prev = currentSurah - 1
            loadSurahAndPlay(surah: prev, targetAyah: BayaanSurahMetadata.ayahCount(forSurah: prev), token: sessionToken)
        }
    }

    func stop() {
        sessionToken &+= 1
        stopInternal(emitIdle: true)
    }

    private func stopInternal(emitIdle: Bool) {
        pollTimer?.invalidate()
        pollTimer = nil
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }
        player?.pause()
        player = nil
        isPlaying = false
        isPaused = false
        inBasmalaIntro = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        if emitIdle {
            emit(["type": "state", "playbackState": "idle", "surah": 0, "ayah": 0])
        }
    }

    private func loadSurahAndPlay(surah: Int, targetAyah: Int, token: UInt64) {
        let rewayatId = currentRewayatId
        let server = currentServerUrl

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let fetched = Self.fetchTimestamps(rewayatId: rewayatId, surah: surah)
            DispatchQueue.main.async {
                guard self.sessionToken == token else { return }
                self.timestamps = fetched
                self.currentSurah = surah
                self.currentAyah = targetAyah

                let padded = String(format: "%03d", surah)
                let cleanServer = server.hasSuffix("/") ? String(server.dropLast()) : server
                guard let url = URL(string: "\(cleanServer)/\(padded).mp3") else {
                    self.emit(["type": "error", "message": "Invalid audio URL"])
                    self.stopInternal(emitIdle: true)
                    return
                }

                let session = AVAudioSession.sharedInstance()
                try? session.setCategory(.playback, mode: .default, options: [])
                try? session.setActive(true)

                let item = AVPlayerItem(url: url)
                item.audioTimePitchAlgorithm = .timeDomain
                let p = AVPlayer(playerItem: item)
                self.player = p

                if let obs = self.endObserver {
                    NotificationCenter.default.removeObserver(obs)
                }
                self.endObserver = NotificationCenter.default.addObserver(
                    forName: .AVPlayerItemDidPlayToEndTime,
                    object: item,
                    queue: .main
                ) { [weak self] _ in
                    self?.handleSurahFinished(skipped: false)
                }

                self.isPlaying = true
                self.isPaused = false

                if targetAyah > 1, let entry = fetched.first(where: { $0.ayahNumber == targetAyah }) {
                    let t = CMTime(seconds: entry.timestampFromMs / 1000.0, preferredTimescale: 1000)
                    self.seekSettleTicks = 6
                    p.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                        p.playImmediately(atRate: self.rate)
                    }
                } else {
                    p.playImmediately(atRate: self.rate)
                }

                self.updateNowPlaying()
                self.startPollTimer()
                self.emit([
                    "type": "state",
                    "playbackState": "playing",
                    "surah": surah,
                    "ayah": targetAyah,
                    "verseKey": "\(surah):\(targetAyah)",
                ])
            }
        }
    }

    private func seekToAyah(_ ayah: Int) {
        guard let player, let entry = timestamps.first(where: { $0.ayahNumber == ayah }) else { return }
        currentAyah = ayah
        seekSettleTicks = 6
        let t = CMTime(seconds: entry.timestampFromMs / 1000.0, preferredTimescale: 1000)
        player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        emit([
            "type": "verse",
            "surah": currentSurah,
            "ayah": ayah,
            "verseKey": "\(currentSurah):\(ayah)",
        ])
        updateNowPlaying()
    }

    private func startPollTimer() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.20, repeats: true) { [weak self] _ in
            self?.pollTick()
        }
    }

    private func pollTick() {
        guard let player, isPlaying, !isPaused else { return }
        if seekSettleTicks > 0 {
            seekSettleTicks -= 1
            return
        }
        let posMs = CMTimeGetSeconds(player.currentTime()) * 1000.0
        guard posMs.isFinite, posMs >= 0 else { return }

        // Check Basmala intro (surahs 2..114 excluding 9)
        if currentSurah >= 2 && currentSurah != 9,
           let first = timestamps.first(where: { $0.ayahNumber > 0 }) {
            let introNow = posMs < first.timestampFromMs
            if introNow != inBasmalaIntro {
                inBasmalaIntro = introNow
                emit(["type": "basmalaIntro", "surah": introNow ? currentSurah : 0])
            }
            if introNow { return }
        }

        guard let active = Self.binarySearchAyah(timestamps, posMs: posMs), active.ayahNumber > 0 else { return }
        if active.ayahNumber != currentAyah {
            handleAyahTransition(from: currentAyah, to: active.ayahNumber)
        }
    }

    private func handleAyahTransition(from prev: Int, to next: Int) {
        // 1. Check verse repeat
        if verseRepeatCount != 1 && prev > 0 && next != prev {
            if verseRepeatCount == 0 || versePlayCount < verseRepeatCount {
                versePlayCount += 1
                seekToAyah(prev)
                return
            }
            versePlayCount = 1
        }

        // 2. Check range end
        if let end = rangeEnd, currentSurah == end.surah && next > end.ayah {
            if rangeRepeatCount == 0 || rangePlayCount < rangeRepeatCount {
                rangePlayCount += 1
                versePlayCount = 1
                if let start = rangeStart {
                    if start.surah == currentSurah {
                        seekToAyah(start.ayah)
                    } else {
                        loadSurahAndPlay(surah: start.surah, targetAyah: start.ayah, token: sessionToken)
                    }
                    return
                }
            }
            stop()
            return
        }

        currentAyah = next
        emit([
            "type": "verse",
            "surah": currentSurah,
            "ayah": next,
            "verseKey": "\(currentSurah):\(next)",
        ])
        updateNowPlaying()
    }

    private func handleSurahFinished(skipped: Bool) {
        if !skipped && verseRepeatCount != 1 && currentAyah > 0 {
            if verseRepeatCount == 0 || versePlayCount < verseRepeatCount {
                versePlayCount += 1
                seekToAyah(currentAyah)
                player?.playImmediately(atRate: rate)
                return
            }
            versePlayCount = 1
        }
        if let end = rangeEnd, end.surah <= currentSurah {
            if rangeRepeatCount == 0 || rangePlayCount < rangeRepeatCount {
                rangePlayCount += 1
                versePlayCount = 1
                if let start = rangeStart {
                    loadSurahAndPlay(surah: start.surah, targetAyah: start.ayah, token: sessionToken)
                    return
                }
            }
            stop()
            return
        }
        if currentSurah < 114 {
            loadSurahAndPlay(surah: currentSurah + 1, targetAyah: 1, token: sessionToken)
        } else {
            stop()
        }
    }

    private func updateNowPlaying() {
        let surahName = BayaanStudyDatabaseHost.shared.surahNameEnglish(currentSurah)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: "\(surahName) \(currentSurah):\(max(1, currentAyah))",
            MPMediaItemPropertyArtist: currentReciterName,
            MPNowPlayingInfoPropertyPlaybackRate: isPaused ? 0.0 : Double(rate),
        ]
        if let dur = player?.currentItem?.duration, dur.isNumeric {
            info[MPMediaItemPropertyPlaybackDuration] = CMTimeGetSeconds(dur)
        }
        if let cur = player?.currentTime(), cur.isNumeric {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = CMTimeGetSeconds(cur)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            guard let self, self.isPlaying else { return .commandFailed }
            self.resume()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            guard let self, self.isPlaying else { return .commandFailed }
            self.pause()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            guard let self, self.isPlaying else { return .commandFailed }
            self.nextVerse()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            guard let self, self.isPlaying else { return .commandFailed }
            self.previousVerse()
            return .success
        }
    }

    private func emit(_ payload: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateEvent?(payload)
        }
    }

    private static func binarySearchAyah(_ list: [BayaanAyahTimestamp], posMs: Double) -> BayaanAyahTimestamp? {
        guard !list.isEmpty, posMs >= list[0].timestampFromMs else { return nil }
        var lo = 0
        var hi = list.count - 1
        var best = 0
        while lo <= hi {
            let mid = (lo + hi) >> 1
            if list[mid].timestampFromMs <= posMs {
                best = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return list[best]
    }

    private static func fetchTimestamps(rewayatId: String, surah: Int) -> [BayaanAyahTimestamp] {
        // 1. Check local SQLite timestamps_v5.db first (instant offline)
        if let local = readLocalTimestamps(rewayatId: rewayatId, surah: surah), !local.isEmpty {
            return local
        }
        // 2. Fetch from Bayaan CDN (`https://cdn.thebayaan.com/timestamps/{rewayatId}/{surah:03d}.json?v=2`)
        let padded = String(format: "%03d", surah)
        guard let url = URL(string: "https://cdn.thebayaan.com/timestamps/\(rewayatId)/\(padded).json?v=2") else {
            return []
        }
        let sem = DispatchSemaphore(value: 0)
        var parsed: [BayaanAyahTimestamp] = []
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            defer { sem.signal() }
            guard let data,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
            else { return }
            parsed = arr.compactMap { row in
                let a = (row["ayahNumber"] as? Int) ?? (row["ayah_number"] as? Int) ?? 0
                let f = (row["timestampFrom"] as? Double) ?? (row["timestamp_from"] as? Double) ?? 0
                let t = (row["timestampTo"] as? Double) ?? (row["timestamp_to"] as? Double) ?? f
                return BayaanAyahTimestamp(surahNumber: surah, ayahNumber: a, timestampFromMs: f, timestampToMs: t)
            }.sorted { $0.timestampFromMs < $1.timestampFromMs }
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 8.0)
        return parsed
    }

    private static func readLocalTimestamps(rewayatId: String, surah: Int) -> [BayaanAyahTimestamp]? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let path = docs.appendingPathComponent("SQLite/timestamps_v5.db").path
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let opened = db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(opened) }
        let sql = "SELECT ayah_number, timestamp_from, timestamp_to FROM ayah_timestamps WHERE rewayat_id = ? AND surah_number = ? ORDER BY timestamp_from ASC"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(opened, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (rewayatId as NSString).utf8String, -1, nil)
        sqlite3_bind_int(stmt, 2, Int32(surah))
        var out: [BayaanAyahTimestamp] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let a = Int(sqlite3_column_int(stmt, 0))
            let f = sqlite3_column_double(stmt, 1)
            let t = sqlite3_column_double(stmt, 2)
            out.append(BayaanAyahTimestamp(surahNumber: surah, ayahNumber: a, timestampFromMs: f, timestampToMs: t))
        }
        return out
    }
}

// MARK: - Live Observable Listen Sheet State

@available(iOS 16.0, *)
final class BayaanPlayerOptionsState: ObservableObject {
    let currentPage: Int
    let pageFirstVerse: BayaanVerseEndpoint
    let pageLastVerse: BayaanVerseEndpoint
    let theme: BayaanNativeSheetTheme
    let isPlaybackActive: Bool
    let currentVerseLabel: String?
    let reciters: [BayaanReciterItem]
    let recentRewayatIds: [String]

    @Published var selectedRewayatId: String?
    @Published var selectedPreset: String // "page" | "surah" | "juz" | "custom"
    @Published var rangeStart: BayaanVerseEndpoint
    @Published var rangeEnd: BayaanVerseEndpoint
    @Published var verseRepeat: Int // 1, 2, 3, 5, 10, 0 (loop)
    @Published var rangeRepeat: Int // 1, 2, 3, 5, 10, 0 (loop)
    @Published var rate: Double     // 0.5 ... 2.0

    var selectedReciter: BayaanReciterItem? {
        guard let id = selectedRewayatId else { return reciters.first }
        return reciters.first(where: { $0.rewayatId == id }) ?? reciters.first
    }

    init(
        currentPage: Int,
        pageFirstVerse: BayaanVerseEndpoint,
        pageLastVerse: BayaanVerseEndpoint,
        theme: BayaanNativeSheetTheme,
        isPlaybackActive: Bool,
        currentVerseLabel: String?,
        reciters: [BayaanReciterItem],
        recentRewayatIds: [String],
        selectedRewayatId: String?,
        rangeStart: BayaanVerseEndpoint,
        rangeEnd: BayaanVerseEndpoint,
        verseRepeat: Int,
        rangeRepeat: Int,
        rate: Double
    ) {
        self.currentPage = currentPage
        self.pageFirstVerse = pageFirstVerse
        self.pageLastVerse = pageLastVerse
        self.theme = theme
        self.isPlaybackActive = isPlaybackActive
        self.currentVerseLabel = currentVerseLabel
        self.reciters = reciters
        self.recentRewayatIds = recentRewayatIds
        self.selectedRewayatId = selectedRewayatId
        self.selectedPreset = (rangeStart == pageFirstVerse && rangeEnd == pageLastVerse) ? "page" : "custom"
        self.rangeStart = rangeStart
        self.rangeEnd = rangeEnd
        self.verseRepeat = verseRepeat
        self.rangeRepeat = rangeRepeat
        self.rate = rate
    }
}

// MARK: - Pure Native UIKit Sheet Host (`MushafPlayerOptionsSheet` + `VersePicker` + `ReciterPicker`)

@MainActor
final class BayaanMushafPlayerOptionsHost: NSObject, UIAdaptivePresentationControllerDelegate {
    static let shared = BayaanMushafPlayerOptionsHost()

    var onPlayerOptionEvent: (([String: Any]) -> Void)?
    private weak var presentedVC: UIViewController?
    private var stateBox: AnyObject?

    private override init() { super.init() }

    func present(raw: [String: Any]) {
        guard #available(iOS 16.0, *) else { return }
        BayaanFontRegistry.ensureRegistered()

        if let existing = presentedVC, existing.presentingViewController != nil {
            existing.dismiss(animated: false) { [weak self] in
                self?.presentFresh(raw: raw)
            }
        } else {
            presentFresh(raw: raw)
        }
    }

    func dismiss() {
        guard let vc = presentedVC else { return }
        presentedVC = nil
        stateBox = nil
        vc.dismiss(animated: true)
    }

    @available(iOS 16.0, *)
    private func presentFresh(raw: [String: Any]) {
        guard let presenter = Self.topViewController() else { return }

        let isDarkMode = (raw["isDarkMode"] as? Bool) ?? false
        let textUIColor = BayaanColorParser.parse(raw["textColor"] as? String)
            ?? (isDarkMode ? .white : UIColor(red: 6/255, green: 21/255, blue: 28/255, alpha: 1))
        let secondaryUIColor = BayaanColorParser.parse(raw["textSecondary"] as? String)
            ?? (isDarkMode ? UIColor(white: 0.69, alpha: 1) : UIColor(red: 5/255, green: 44/255, blue: 57/255, alpha: 1))
        let tertiaryUIColor = BayaanColorParser.parse(raw["textTertiary"] as? String)
            ?? (isDarkMode ? UIColor(white: 0.53, alpha: 1) : UIColor(red: 72/255, green: 100/255, blue: 107/255, alpha: 1))
        let borderUIColor = BayaanColorParser.parse(raw["borderColor"] as? String)
            ?? (isDarkMode ? UIColor(red: 51/255, green: 47/255, blue: 56/255, alpha: 1) : UIColor(white: 0.64, alpha: 1))
        let bgUIColor = BayaanColorParser.parse(raw["backgroundColor"] as? String)
            ?? (isDarkMode ? UIColor(red: 5/255, green: 11/255, blue: 16/255, alpha: 1) : UIColor(red: 244/255, green: 243/255, blue: 236/255, alpha: 1))
        let cardUIColor = BayaanColorParser.parse(raw["cardColor"] as? String)
            ?? (isDarkMode ? UIColor(red: 5/255, green: 11/255, blue: 16/255, alpha: 1) : UIColor(red: 220/255, green: 222/255, blue: 218/255, alpha: 1))
        let accentUIColor = BayaanColorParser.parse(raw["accentColor"] as? String) ?? .systemBlue

        let theme = BayaanNativeSheetTheme(
            isDarkMode: isDarkMode,
            textColor: Color(textUIColor),
            textSecondary: Color(secondaryUIColor),
            textTertiary: Color(tertiaryUIColor),
            borderColor: Color(borderUIColor),
            backgroundColor: Color(bgUIColor),
            cardColor: Color(cardUIColor),
            accentColor: Color(accentUIColor),
            textUIColor: textUIColor,
            backgroundUIColor: bgUIColor,
            accentUIColor: accentUIColor,
            dkFontName: "DigitalKhatt",
            arabicFontSize: 26,
            rewayah: "hafs",
            wbwShowTranslation: true,
            wbwShowTransliteration: false,
            selectedTranslationId: "saheeh"
        )

        let page = (raw["currentPage"] as? Int) ?? 1
        let firstSurah = (raw["pageStartSurah"] as? Int) ?? 1
        let firstAyah = (raw["pageStartAyah"] as? Int) ?? 1
        let lastSurah = (raw["pageEndSurah"] as? Int) ?? firstSurah
        let lastAyah = (raw["pageEndAyah"] as? Int) ?? BayaanSurahMetadata.ayahCount(forSurah: firstSurah)
        let pageFirst = BayaanVerseEndpoint(surah: firstSurah, ayah: firstAyah)
        let pageLast = BayaanVerseEndpoint(surah: lastSurah, ayah: lastAyah)

        let startEp = BayaanVerseEndpoint(
            surah: (raw["rangeStartSurah"] as? Int) ?? firstSurah,
            ayah: (raw["rangeStartAyah"] as? Int) ?? firstAyah
        )
        let endEp = BayaanVerseEndpoint(
            surah: (raw["rangeEndSurah"] as? Int) ?? lastSurah,
            ayah: (raw["rangeEndAyah"] as? Int) ?? lastAyah
        )

        let rawReciters = (raw["reciters"] as? [[String: Any]]) ?? []
        let reciters: [BayaanReciterItem] = rawReciters.compactMap { d in
            guard let rid = d["rewayatId"] as? String, !rid.isEmpty else { return nil }
            return BayaanReciterItem(
                rewayatId: rid,
                reciterId: (d["reciterId"] as? String) ?? rid,
                reciterName: (d["reciterName"] as? String) ?? "Reciter",
                arabicName: (d["arabicName"] as? String) ?? "",
                imageUrl: (d["imageUrl"] as? String) ?? "",
                rewayahName: (d["rewayahName"] as? String) ?? "Hafs",
                style: (d["style"] as? String) ?? "Murattal",
                serverUrl: (d["serverUrl"] as? String) ?? "",
                isFavorite: (d["isFavorite"] as? Bool) ?? false
            )
        }

        let state = BayaanPlayerOptionsState(
            currentPage: page,
            pageFirstVerse: pageFirst,
            pageLastVerse: pageLast,
            theme: theme,
            isPlaybackActive: (raw["isActive"] as? Bool) ?? false,
            currentVerseLabel: raw["currentVerseLabel"] as? String,
            reciters: reciters,
            recentRewayatIds: (raw["recentRewayatIds"] as? [String]) ?? [],
            selectedRewayatId: raw["selectedRewayatId"] as? String,
            rangeStart: startEp,
            rangeEnd: endEp,
            verseRepeat: (raw["verseRepeat"] as? Int) ?? 1,
            rangeRepeat: (raw["rangeRepeat"] as? Int) ?? 1,
            rate: (raw["rate"] as? Double) ?? 1.0
        )
        self.stateBox = state

        let rootView = BayaanListenOptionsRootView(
            state: state,
            onEmit: { [weak self] evt in
                self?.onPlayerOptionEvent?(evt)
            },
            onClose: { [weak self] didStart in
                guard let self else { return }
                let vc = self.presentedVC
                self.presentedVC = nil
                self.stateBox = nil
                vc?.dismiss(animated: true) {
                    if !didStart {
                        self.onPlayerOptionEvent?(["type": "dismissed"])
                    }
                }
            }
        )

        let hosting = UIHostingController(rootView: rootView)
        hosting.overrideUserInterfaceStyle = isDarkMode ? .dark : .light
        hosting.view.backgroundColor = .clear

        if UIDevice.current.userInterfaceIdiom == .pad {
            hosting.modalPresentationStyle = .formSheet
            hosting.preferredContentSize = CGSize(width: 560, height: 740)
        } else {
            hosting.modalPresentationStyle = .pageSheet
            if let sheet = hosting.sheetPresentationController {
                sheet.detents = [.large()]
                sheet.selectedDetentIdentifier = .large
                sheet.prefersGrabberVisible = true
                sheet.preferredCornerRadius = 28
            }
        }
        hosting.presentationController?.delegate = self
        self.presentedVC = hosting
        presenter.present(hosting, animated: true)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        presentedVC = nil
        stateBox = nil
        onPlayerOptionEvent?(["type": "dismissed"])
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

// MARK: - 1:1 SwiftUI Listen Options Root (`MushafPlayerOptionsSheet.tsx` + `ListenParts.tsx` + `VersePicker.tsx` + `ReciterPickerSheet.tsx`)

@available(iOS 16.0, *)
private struct BayaanListenOptionsRootView: View {
    @ObservedObject var state: BayaanPlayerOptionsState
    let onEmit: ([String: Any]) -> Void
    let onClose: (Bool) -> Void

    private enum SubView { case main, verses, reciters }
    @State private var subView: SubView = .main
    @State private var pickerTarget: String = "end" // "start" | "end"

    private let repeatSteps: [Int] = [1, 2, 3, 5, 10, 0]
    private let speedSteps: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    private var theme: BayaanNativeSheetTheme { state.theme }
    private var cardBg: Color { theme.textColor.opacity(0.05) }
    private var chipBg: Color { theme.textColor.opacity(0.07) }
    private var bandBg: Color { theme.textColor.opacity(0.10) }
    private var faint: Color { theme.textColor.opacity(0.45) }
    private var secondary: Color { theme.textSecondary.opacity(0.85) }

    var body: some View {
        ZStack {
            switch subView {
            case .main:
                mainListenView
            case .verses:
                BayaanVersePickerView(
                    state: state,
                    target: $pickerTarget,
                    onBack: { withAnimation(.easeInOut(duration: 0.2)) { subView = .main } }
                )
            case .reciters:
                BayaanReciterPickerView(
                    state: state,
                    onPick: { reciter in
                        state.selectedRewayatId = reciter.rewayatId
                        onEmit([
                            "type": "selectReciter",
                            "rewayatId": reciter.rewayatId,
                            "reciterName": reciter.reciterName,
                        ])
                        withAnimation(.easeInOut(duration: 0.2)) { subView = .main }
                    },
                    onBack: { withAnimation(.easeInOut(duration: 0.2)) { subView = .main } }
                )
            }
        }
        .padding(.top, 18)
    }

    // MARK: - Main View

    private var mainListenView: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                // Pinned SheetHeader
                HStack {
                    Color.clear.frame(width: bayaanMS(36), height: bayaanMS(36))
                    Spacer()
                    Text("Listen")
                        .font(theme.manropeBold(15))
                        .foregroundStyle(theme.textColor)
                    Spacer()
                    Button { onClose(false) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: bayaanMS(15), weight: .semibold))
                            .foregroundStyle(theme.textColor)
                            .frame(width: bayaanMS(36), height: bayaanMS(36))
                            .background(Circle().fill(chipBg))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, bayaanMS(16))
                .padding(.top, bayaanMS(6))
                .padding(.bottom, bayaanMS(4))

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: bayaanMS(24)) {
                        reciterHeroSection
                        whatToPlaySection
                        repeatSection
                        speedSection
                    }
                    .padding(.horizontal, bayaanMS(16))
                    .padding(.top, bayaanMS(4))
                    .padding(.bottom, bayaanMS(120))
                }
            }

            // FloatingAction gradient capsule button
            VStack(spacing: bayaanMS(8)) {
                if state.isPlaybackActive {
                    Text("Speed changes right away")
                        .font(theme.manropeSemiBold(12))
                        .foregroundStyle(secondary)
                }
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    guard let rec = state.selectedReciter else {
                        withAnimation { subView = .reciters }
                        return
                    }
                    onEmit([
                        "type": "startPlayback",
                        "rewayatId": rec.rewayatId,
                        "reciterName": rec.reciterName,
                        "serverUrl": rec.serverUrl,
                        "page": state.currentPage,
                        "startSurah": state.rangeStart.surah,
                        "startAyah": state.rangeStart.ayah,
                        "endSurah": state.rangeEnd.surah,
                        "endAyah": state.rangeEnd.ayah,
                        "verseRepeat": state.verseRepeat,
                        "rangeRepeat": state.rangeRepeat,
                        "rate": state.rate,
                    ])
                    onClose(true)
                } label: {
                    HStack(spacing: bayaanMS(12)) {
                        Image(systemName: state.isPlaybackActive ? "arrow.clockwise" : "play.fill")
                            .font(.system(size: bayaanMS(16), weight: .bold))
                        Text(state.isPlaybackActive ? "Restart with changes" : "Play \(playTargetLabel)")
                            .font(theme.manropeBold(16))
                            .lineLimit(1)
                    }
                    .foregroundStyle(theme.backgroundColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: bayaanMS(56))
                    .padding(.horizontal, bayaanMS(20))
                    .background(Capsule().fill(theme.textColor))
                    .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 10)
                }
                .buttonStyle(.plain)
                .disabled(state.selectedReciter == nil && state.reciters.isEmpty)
            }
            .padding(.horizontal, bayaanMS(16))
            .padding(.top, bayaanMS(28))
            .padding(.bottom, bayaanMS(18))
            .background(
                LinearGradient(
                    colors: [theme.backgroundColor.opacity(0), theme.backgroundColor.opacity(0.95), theme.backgroundColor],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            )
        }
    }

    // MARK: - Section 1: ReciterHero

    private var reciterHeroSection: some View {
        let rec = state.selectedReciter
        let avatarSize = bayaanMS(84)
        let ringSize = avatarSize + bayaanMS(12)

        return VStack(spacing: 0) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.easeInOut(duration: 0.2)) { subView = .reciters }
            } label: {
                ZStack {
                    Circle()
                        .stroke(theme.textColor.opacity(0.09), lineWidth: bayaanMS(2.5))
                        .frame(width: ringSize, height: ringSize)
                    BayaanAvatarCircle(urlString: rec?.imageUrl ?? "", size: avatarSize, fallbackColor: theme.textColor)
                }
            }
            .buttonStyle(.plain)

            Text(rec?.reciterName ?? "Choose a reciter")
                .font(theme.manropeBold(22))
                .foregroundStyle(theme.textColor)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.top, bayaanMS(10))

            if let rec {
                Text("\(rec.rewayahName) · \(rec.style)")
                    .font(theme.manropeSemiBold(13))
                    .foregroundStyle(secondary)
                    .padding(.top, bayaanMS(3))
            }

            if state.isPlaybackActive, let label = state.currentVerseLabel {
                HStack(spacing: bayaanMS(7)) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: bayaanMS(11)))
                    Text("Now playing \(label)")
                        .font(theme.manropeBold(13))
                }
                .foregroundStyle(theme.textColor)
                .padding(.horizontal, bayaanMS(14))
                .frame(height: bayaanMS(34))
                .background(Capsule().fill(chipBg))
                .padding(.top, bayaanMS(10))
            } else {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.easeInOut(duration: 0.2)) { subView = .reciters }
                } label: {
                    HStack(spacing: bayaanMS(7)) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: bayaanMS(12), weight: .semibold))
                        Text("Change reciter")
                            .font(theme.manropeBold(13))
                    }
                    .foregroundStyle(theme.textColor)
                    .padding(.horizontal, bayaanMS(14))
                    .frame(height: bayaanMS(34))
                    .background(Capsule().fill(chipBg))
                }
                .buttonStyle(.plain)
                .padding(.top, bayaanMS(10))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, bayaanMS(6))
    }

    // MARK: - Section 2: What to Play (PresetTiles + RangeCard)

    private var whatToPlaySection: some View {
        VStack(alignment: .leading, spacing: bayaanMS(10)) {
            Text("What to play")
                .font(theme.manropeBold(13))
                .foregroundStyle(secondary)
                .padding(.horizontal, bayaanMS(4))

            HStack(spacing: bayaanMS(8)) {
                presetTile(id: "page", title: "Page", icon: "doc.text")
                presetTile(id: "surah", title: "Surah", icon: "book")
                presetTile(id: "juz", title: "Juz", icon: "square.3.layers.3d")
                presetTile(id: "custom", title: "Custom", icon: "slider.horizontal.3")
            }

            // RangeCard
            let count = BayaanSurahMetadata.countVerses(from: state.rangeStart, to: state.rangeEnd)
            let sameSurah = state.rangeStart.surah == state.rangeEnd.surah
            let fromText = sameSurah ? "\(state.rangeStart.ayah)" : state.rangeStart.key
            let toText = sameSurah ? "\(state.rangeEnd.ayah)" : state.rangeEnd.key

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                pickerTarget = "end"
                withAnimation(.easeInOut(duration: 0.2)) { subView = .verses }
            } label: {
                HStack(spacing: bayaanMS(12)) {
                    VStack(alignment: .leading, spacing: bayaanMS(2)) {
                        Text(rangeCaption)
                            .font(theme.manropeBold(12))
                            .foregroundStyle(secondary)
                            .lineLimit(1)
                        HStack(spacing: bayaanMS(10)) {
                            Text(fromText)
                                .font(theme.manropeBold(28))
                                .monospacedDigit()
                                .foregroundStyle(theme.textColor)
                            Image(systemName: "arrow.right")
                                .font(.system(size: bayaanMS(16), weight: .semibold))
                                .foregroundStyle(faint)
                            Text(toText)
                                .font(theme.manropeBold(28))
                                .monospacedDigit()
                                .foregroundStyle(theme.textColor)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(count)")
                            .font(theme.manropeBold(15))
                            .monospacedDigit()
                            .foregroundStyle(theme.textColor)
                        Text(count == 1 ? "verse" : "verses")
                            .font(theme.manropeBold(12))
                            .foregroundStyle(secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: bayaanMS(14), weight: .semibold))
                        .foregroundStyle(faint)
                }
                .padding(.vertical, bayaanMS(14))
                .padding(.horizontal, bayaanMS(16))
                .background(
                    RoundedRectangle(cornerRadius: bayaanMS(22), style: .continuous)
                        .fill(cardBg)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func presetTile(id: String, title: String, icon: String) -> some View {
        let sel = state.selectedPreset == id
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            state.selectedPreset = id
            switch id {
            case "page":
                state.rangeStart = state.pageFirstVerse
                state.rangeEnd = state.pageLastVerse
            case "surah":
                let s = state.pageFirstVerse.surah
                state.rangeStart = BayaanVerseEndpoint(surah: s, ayah: 1)
                state.rangeEnd = BayaanVerseEndpoint(surah: s, ayah: BayaanSurahMetadata.ayahCount(forSurah: s))
            case "juz":
                let j = BayaanSurahMetadata.juzForVerse(state.pageFirstVerse)
                let r = BayaanSurahMetadata.juzRange(j)
                state.rangeStart = r.start
                state.rangeEnd = r.end
            case "custom":
                pickerTarget = "end"
                withAnimation(.easeInOut(duration: 0.2)) { subView = .verses }
            default:
                break
            }
        } label: {
            VStack(spacing: bayaanMS(7)) {
                Image(systemName: icon)
                    .font(.system(size: bayaanMS(19), weight: .medium))
                    .foregroundStyle(theme.textColor)
                Text(title)
                    .font(theme.manropeBold(13))
                    .foregroundStyle(theme.textColor)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: bayaanMS(76))
            .background(
                RoundedRectangle(cornerRadius: bayaanMS(20), style: .continuous)
                    .fill(cardBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: bayaanMS(20), style: .continuous)
                    .stroke(sel ? theme.textColor : Color.clear, lineWidth: bayaanMS(3))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Section 3: Repeat Counters

    private var repeatSection: some View {
        VStack(alignment: .leading, spacing: bayaanMS(10)) {
            Text("Repeat")
                .font(theme.manropeBold(13))
                .foregroundStyle(secondary)
                .padding(.horizontal, bayaanMS(4))

            HStack(spacing: bayaanMS(8)) {
                repeatCounterCard(title: "Each verse", value: $state.verseRepeat)
                repeatCounterCard(title: "Whole range", value: $state.rangeRepeat)
            }

            Text(repeatSummaryText)
                .font(theme.manropeBold(13))
                .foregroundStyle(secondary)
                .padding(.horizontal, bayaanMS(4))
        }
    }

    private func repeatCounterCard(title: String, value: Binding<Int>) -> some View {
        let idx = repeatSteps.firstIndex(of: value.wrappedValue) ?? 0
        let display = value.wrappedValue == 0 ? "∞" : "\(value.wrappedValue)×"

        return VStack(alignment: .leading, spacing: bayaanMS(8)) {
            Text(title)
                .font(theme.manropeBold(13))
                .foregroundStyle(theme.textColor)
                .lineLimit(1)
            HStack {
                Button {
                    guard idx > 0 else { return }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    value.wrappedValue = repeatSteps[idx - 1]
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: bayaanMS(15), weight: .bold))
                        .foregroundStyle(theme.textColor)
                        .frame(width: bayaanMS(36), height: bayaanMS(36))
                        .background(Circle().fill(theme.backgroundColor).shadow(color: .black.opacity(0.12), radius: 3, x: 0, y: 1))
                }
                .buttonStyle(.plain)
                .opacity(idx > 0 ? 1 : 0.35)
                .disabled(idx == 0)

                Spacer()
                Text(display)
                    .font(theme.manropeBold(24))
                    .monospacedDigit()
                    .foregroundStyle(theme.textColor)
                Spacer()

                Button {
                    guard idx + 1 < repeatSteps.count else { return }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    value.wrappedValue = repeatSteps[idx + 1]
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: bayaanMS(15), weight: .bold))
                        .foregroundStyle(theme.textColor)
                        .frame(width: bayaanMS(36), height: bayaanMS(36))
                        .background(Circle().fill(theme.backgroundColor).shadow(color: .black.opacity(0.12), radius: 3, x: 0, y: 1))
                }
                .buttonStyle(.plain)
                .opacity(idx + 1 < repeatSteps.count ? 1 : 0.35)
                .disabled(idx + 1 >= repeatSteps.count)
            }
        }
        .padding(bayaanMS(14))
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: bayaanMS(22), style: .continuous)
                .fill(cardBg)
        )
    }

    // MARK: - Section 4: Speed Control

    private var speedSection: some View {
        let speedIdx = Binding<Double>(
            get: { Double(speedSteps.firstIndex(where: { abs($0 - state.rate) < 0.05 }) ?? 2) },
            set: { newIdx in
                let i = max(0, min(speedSteps.count - 1, Int(round(newIdx))))
                let nextRate = speedSteps[i]
                if abs(nextRate - state.rate) > 0.01 {
                    state.rate = nextRate
                    BayaanMushafAudioEngine.shared.setRate(Float(nextRate))
                    onEmit(["type": "setRate", "rate": nextRate])
                }
            }
        )

        return VStack(alignment: .leading, spacing: bayaanMS(8)) {
            HStack {
                Text("Speed")
                    .font(theme.manropeBold(13))
                    .foregroundStyle(secondary)
                    .padding(.leading, bayaanMS(4))
                Spacer()
                Text("\(formatRate(state.rate))x")
                    .font(theme.manropeBold(15))
                    .foregroundStyle(theme.textColor)
                    .padding(.trailing, bayaanMS(4))
            }

            VStack(spacing: bayaanMS(4)) {
                Slider(value: speedIdx, in: 0...Double(speedSteps.count - 1), step: 1)
                    .tint(theme.textColor)

                HStack {
                    ForEach(speedSteps, id: \.self) { sp in
                        let sel = abs(sp - state.rate) < 0.05
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            state.rate = sp
                            BayaanMushafAudioEngine.shared.setRate(Float(sp))
                            onEmit(["type": "setRate", "rate": sp])
                        } label: {
                            Text(formatRate(sp))
                                .font(theme.manropeBold(11))
                                .foregroundStyle(sel ? theme.textColor : faint)
                                .frame(minWidth: bayaanMS(22))
                        }
                        .buttonStyle(.plain)
                        if sp != speedSteps.last { Spacer() }
                    }
                }
            }
            .padding(.horizontal, bayaanMS(16))
            .padding(.vertical, bayaanMS(12))
            .background(
                RoundedRectangle(cornerRadius: bayaanMS(22), style: .continuous)
                    .fill(cardBg)
            )
        }
    }

    // MARK: - Formatting Helpers

    private var rangeCaption: String {
        let s1 = BayaanStudyDatabaseHost.shared.surahNameEnglish(state.rangeStart.surah)
        let s2 = BayaanStudyDatabaseHost.shared.surahNameEnglish(state.rangeEnd.surah)
        switch state.selectedPreset {
        case "page": return "\(s1) · page \(state.currentPage)"
        case "surah": return "\(s1) · whole surah"
        case "juz": return "Juz \(BayaanSurahMetadata.juzForVerse(state.rangeStart))"
        default:
            return state.rangeStart.surah == state.rangeEnd.surah
                ? "\(s1) · your range"
                : "\(s1) to \(s2)"
        }
    }

    private var playTargetLabel: String {
        let s1 = BayaanStudyDatabaseHost.shared.surahNameEnglish(state.rangeStart.surah)
        switch state.selectedPreset {
        case "surah": return s1
        case "juz": return "Juz \(BayaanSurahMetadata.juzForVerse(state.rangeStart))"
        default:
            if state.rangeStart.surah == state.rangeEnd.surah {
                return state.rangeStart.ayah == state.rangeEnd.ayah
                    ? "\(s1) \(state.rangeStart.ayah)"
                    : "\(s1) \(state.rangeStart.ayah)–\(state.rangeEnd.ayah)"
            }
            return "\(state.rangeStart.key)–\(state.rangeEnd.key)"
        }
    }

    private var repeatSummaryText: String {
        if state.verseRepeat == 1 && state.rangeRepeat == 1 {
            return "Plays straight through, once."
        }
        if state.verseRepeat == 0 {
            return "Each verse plays on a loop."
        }
        func phrase(_ n: Int) -> String {
            switch n {
            case 0: return "on a loop"
            case 1: return "once"
            case 2: return "twice"
            default: return "\(n) times"
            }
        }
        return "Each verse plays \(phrase(state.verseRepeat)), then the range plays \(phrase(state.rangeRepeat))."
    }

    private func formatRate(_ r: Double) -> String {
        r == floor(r) ? "\(Int(r))" : String(format: "%g", r)
    }
}

// MARK: - View 2: 1:1 SwiftUI Verse / Range Picker (`VersePicker.tsx`)

@available(iOS 16.0, *)
private struct BayaanVersePickerView: View {
    @ObservedObject var state: BayaanPlayerOptionsState
    @Binding var target: String // "start" | "end"
    let onBack: () -> Void

    @State private var activeSurah: Int = 1
    @State private var displayMode: String = "numbers" // "numbers" | "text"
    @State private var query: String = ""

    private var theme: BayaanNativeSheetTheme { state.theme }
    private var cardBg: Color { theme.textColor.opacity(0.05) }
    private var chipBg: Color { theme.textColor.opacity(0.07) }
    private var bandBg: Color { theme.textColor.opacity(0.10) }
    private var faint: Color { theme.textColor.opacity(0.45) }
    private var secondary: Color { theme.textSecondary.opacity(0.85) }

    var body: some View {
        let count = BayaanSurahMetadata.countVerses(from: state.rangeStart, to: state.rangeEnd)

        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                // Header
                HStack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: bayaanMS(15), weight: .semibold))
                            .foregroundStyle(theme.textColor)
                            .frame(width: bayaanMS(36), height: bayaanMS(36))
                            .background(Circle().fill(chipBg))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text("Choose verses")
                        .font(theme.manropeBold(15))
                        .foregroundStyle(theme.textColor)
                    Spacer()
                    Color.clear.frame(width: bayaanMS(36), height: bayaanMS(36))
                }
                .padding(.horizontal, bayaanMS(16))
                .padding(.top, bayaanMS(6))

                // From / To Endpoint Cards
                HStack(spacing: bayaanMS(8)) {
                    endpointCard(label: "From", ep: state.rangeStart, active: target == "start") {
                        target = "start"
                        activeSurah = state.rangeStart.surah
                    }
                    endpointCard(label: "To", ep: state.rangeEnd, active: target == "end") {
                        target = "end"
                        activeSurah = state.rangeEnd.surah
                    }
                }
                .padding(.horizontal, bayaanMS(16))
                .padding(.top, bayaanMS(10))

                // Search + Mode Segmented Toggle
                HStack(spacing: bayaanMS(8)) {
                    HStack(spacing: bayaanMS(8)) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: bayaanMS(14)))
                            .foregroundStyle(secondary)
                        TextField("Surah, or type 2:255", text: $query)
                            .font(theme.manropeSemiBold(15))
                            .foregroundStyle(theme.textColor)
                            .autocorrectionDisabled()
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: bayaanMS(16)))
                                    .foregroundStyle(faint)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, bayaanMS(14))
                    .frame(height: bayaanMS(42))
                    .background(Capsule().fill(chipBg))

                    if query.isEmpty {
                        HStack(spacing: 2) {
                            modeSegment("123", mode: "numbers")
                            modeSegment("Text", mode: "text")
                        }
                        .padding(3)
                        .background(Capsule().fill(chipBg))
                    }
                }
                .padding(.horizontal, bayaanMS(16))
                .padding(.top, bayaanMS(12))

                if query.isEmpty {
                    // Quick-Extend Chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: bayaanMS(6)) {
                            quickChip("+5 verses") {
                                state.rangeEnd = BayaanSurahMetadata.advance(state.rangeEnd, by: 5)
                                state.selectedPreset = "custom"
                            }
                            quickChip("To end of page") {
                                if state.pageLastVerse >= state.rangeStart {
                                    state.rangeEnd = max(state.rangeEnd, state.pageLastVerse)
                                    state.selectedPreset = "custom"
                                }
                            }
                            quickChip("To end of surah") {
                                let end = BayaanVerseEndpoint(surah: state.rangeEnd.surah, ayah: BayaanSurahMetadata.ayahCount(forSurah: state.rangeEnd.surah))
                                state.rangeEnd = max(state.rangeEnd, end)
                                state.selectedPreset = "custom"
                            }
                            quickChip("To end of juz") {
                                let j = BayaanSurahMetadata.juzForVerse(state.rangeEnd)
                                let end = BayaanSurahMetadata.juzRange(j).end
                                state.rangeEnd = max(state.rangeEnd, end)
                                state.selectedPreset = "custom"
                            }
                        }
                        .padding(.horizontal, bayaanMS(16))
                    }
                    .padding(.top, bayaanMS(10))

                    // Surah Pills
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: bayaanMS(6)) {
                                ForEach(1...114, id: \.self) { s in
                                    let sel = s == activeSurah
                                    Button {
                                        activeSurah = s
                                    } label: {
                                        HStack(spacing: bayaanMS(6)) {
                                            Text("\(s)")
                                                .font(theme.manropeBold(12))
                                                .foregroundStyle(sel ? theme.backgroundColor : faint)
                                            Text(BayaanStudyDatabaseHost.shared.surahNameEnglish(s))
                                                .font(theme.manropeBold(13))
                                                .foregroundStyle(sel ? theme.backgroundColor : theme.textColor)
                                        }
                                        .padding(.horizontal, bayaanMS(14))
                                        .frame(height: bayaanMS(36))
                                        .background(Capsule().fill(sel ? theme.textColor : chipBg))
                                    }
                                    .buttonStyle(.plain)
                                    .id(s)
                                }
                            }
                            .padding(.horizontal, bayaanMS(16))
                        }
                        .frame(height: bayaanMS(44))
                        .padding(.top, bayaanMS(8))
                        .onAppear {
                            activeSurah = (target == "start") ? state.rangeStart.surah : state.rangeEnd.surah
                            proxy.scrollTo(activeSurah, anchor: .center)
                        }
                    }

                    // Verses Grid or Text List
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: bayaanMS(8)) {
                            HStack {
                                Text("\(BayaanStudyDatabaseHost.shared.surahNameEnglish(activeSurah)) · \(BayaanSurahMetadata.ayahCount(forSurah: activeSurah)) verses")
                                    .font(theme.manropeBold(12))
                                    .foregroundStyle(secondary)
                                Spacer()
                                Text(target == "start" ? "Tap the first verse" : "Tap the last verse")
                                    .font(theme.manropeBold(12))
                                    .foregroundStyle(secondary)
                            }
                            .padding(.horizontal, bayaanMS(20))
                            .padding(.top, bayaanMS(10))

                            if displayMode == "numbers" {
                                verseNumbersGrid
                            } else {
                                verseTextList
                            }
                        }
                        .padding(.bottom, bayaanMS(110))
                    }
                } else {
                    quickSearchResults
                }
            }

            if query.isEmpty {
                Button(action: onBack) {
                    Text(count == 1 ? "Use this verse" : "Use these \(count) verses")
                        .font(theme.manropeBold(16))
                        .foregroundStyle(theme.backgroundColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: bayaanMS(56))
                        .background(Capsule().fill(theme.textColor))
                        .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 10)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, bayaanMS(16))
                .padding(.bottom, bayaanMS(18))
            }
        }
    }

    private var verseNumbersGrid: some View {
        let total = BayaanSurahMetadata.ayahCount(forSurah: activeSurah)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

        return LazyVGrid(columns: cols, spacing: bayaanMS(6)) {
            ForEach(1...total, id: \.self) { a in
                let ep = BayaanVerseEndpoint(surah: activeSurah, ayah: a)
                let inRange = ep >= state.rangeStart && ep <= state.rangeEnd
                let isEnd = ep == state.rangeStart || ep == state.rangeEnd

                Button {
                    applyTap(ep)
                } label: {
                    ZStack {
                        if inRange {
                            Rectangle()
                                .fill(bandBg)
                                .frame(height: bayaanMS(40))
                        }
                        if isEnd {
                            Circle()
                                .fill(theme.textColor)
                                .frame(width: bayaanMS(40), height: bayaanMS(40))
                        }
                        Text("\(a)")
                            .font(theme.manropeBold(14))
                            .monospacedDigit()
                            .foregroundStyle(isEnd ? theme.backgroundColor : theme.textColor.opacity(inRange ? 1.0 : 0.75))
                    }
                    .frame(height: bayaanMS(44))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, bayaanMS(16))
    }

    private var verseTextList: some View {
        let total = BayaanSurahMetadata.ayahCount(forSurah: activeSurah)
        return LazyVStack(spacing: 4) {
            ForEach(1...total, id: \.self) { a in
                let ep = BayaanVerseEndpoint(surah: activeSurah, ayah: a)
                let inRange = ep >= state.rangeStart && ep <= state.rangeEnd
                let isEnd = ep == state.rangeStart || ep == state.rangeEnd
                let text = BayaanStudyDatabaseHost.shared.getVerseArabicText(verseKey: ep.key, rewayah: "hafs")

                Button { applyTap(ep) } label: {
                    HStack(spacing: bayaanMS(12)) {
                        Text("\(a)")
                            .font(theme.manropeBold(13))
                            .monospacedDigit()
                            .foregroundStyle(isEnd ? theme.backgroundColor : theme.textColor)
                            .frame(width: bayaanMS(32), height: bayaanMS(32))
                            .background(Circle().fill(isEnd ? theme.textColor : theme.backgroundColor))
                        Text(text)
                            .font(Font.custom("DigitalKhatt", size: bayaanMS(19)))
                            .foregroundStyle(theme.textColor)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.horizontal, bayaanMS(12))
                    .frame(height: bayaanMS(56))
                    .background(
                        RoundedRectangle(cornerRadius: bayaanMS(14), style: .continuous)
                            .fill(inRange ? bandBg : Color.clear)
                    )
                    .padding(.horizontal, bayaanMS(16))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var quickSearchResults: some View {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = parseQuickSuggestions(q)

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: bayaanMS(10)) {
                if matches.isEmpty {
                    Text("No verses match. Try 2:255, mulk 1-10, juz 30 or page 42.")
                        .font(theme.manropeMedium(14))
                        .foregroundStyle(secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, bayaanMS(24))
                        .padding(.horizontal, bayaanMS(24))
                } else {
                    ForEach(Array(matches.enumerated()), id: \.offset) { idx, item in
                        Button {
                            state.rangeStart = item.start
                            state.rangeEnd = item.end
                            state.selectedPreset = "custom"
                            onBack()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(theme.manropeBold(idx == 0 ? 18 : 15))
                                        .foregroundStyle(idx == 0 ? theme.backgroundColor : theme.textColor)
                                    Text(item.subtitle)
                                        .font(theme.manropeMedium(13))
                                        .foregroundStyle(idx == 0 ? theme.backgroundColor.opacity(0.75) : secondary)
                                }
                                Spacer()
                                if idx == 0 {
                                    Text("Use")
                                        .font(theme.manropeBold(13))
                                        .foregroundStyle(theme.textColor)
                                        .padding(.horizontal, bayaanMS(16))
                                        .frame(height: bayaanMS(36))
                                        .background(Capsule().fill(theme.backgroundColor))
                                }
                            }
                            .padding(idx == 0 ? bayaanMS(16) : bayaanMS(14))
                            .background(
                                RoundedRectangle(cornerRadius: bayaanMS(idx == 0 ? 22 : 18), style: .continuous)
                                    .fill(idx == 0 ? theme.textColor : cardBg)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, bayaanMS(16))
            .padding(.top, bayaanMS(14))
        }
    }

    private func applyTap(_ ep: BayaanVerseEndpoint) {
        UISelectionFeedbackGenerator().selectionChanged()
        state.selectedPreset = "custom"
        if target == "start" {
            state.rangeStart = ep
            if ep > state.rangeEnd { state.rangeEnd = ep }
            target = "end"
        } else {
            if ep < state.rangeStart {
                let oldStart = state.rangeStart
                state.rangeStart = ep
                state.rangeEnd = oldStart
            } else {
                state.rangeEnd = ep
            }
            target = "start"
        }
    }

    private func endpointCard(label: String, ep: BayaanVerseEndpoint, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(theme.manropeBold(12))
                    .foregroundStyle(secondary)
                HStack(alignment: .firstTextBaseline, spacing: bayaanMS(6)) {
                    Text("\(ep.ayah)")
                        .font(theme.manropeBold(26))
                        .monospacedDigit()
                        .foregroundStyle(theme.textColor)
                    Text(BayaanStudyDatabaseHost.shared.surahNameEnglish(ep.surah))
                        .font(theme.manropeSemiBold(13))
                        .foregroundStyle(secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, bayaanMS(10))
            .padding(.horizontal, bayaanMS(14))
            .background(RoundedRectangle(cornerRadius: bayaanMS(20), style: .continuous).fill(cardBg))
            .overlay(
                RoundedRectangle(cornerRadius: bayaanMS(20), style: .continuous)
                    .stroke(active ? theme.textColor : Color.clear, lineWidth: bayaanMS(3))
            )
        }
        .buttonStyle(.plain)
    }

    private func modeSegment(_ label: String, mode: String) -> some View {
        let sel = displayMode == mode
        return Button { displayMode = mode } label: {
            Text(label)
                .font(theme.manropeBold(13))
                .foregroundStyle(sel ? theme.textColor : faint)
                .padding(.horizontal, bayaanMS(12))
                .frame(height: bayaanMS(34))
                .background(Capsule().fill(sel ? theme.backgroundColor : Color.clear))
        }
        .buttonStyle(.plain)
    }

    private func quickChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Text(label)
                .font(theme.manropeBold(13))
                .foregroundStyle(theme.textColor)
                .padding(.horizontal, bayaanMS(13))
                .frame(height: bayaanMS(34))
                .overlay(Capsule().stroke(theme.textColor.opacity(0.10), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func parseQuickSuggestions(_ raw: String) -> [(title: String, subtitle: String, start: BayaanVerseEndpoint, end: BayaanVerseEndpoint)] {
        let lower = raw.lowercased()
        var out: [(String, String, BayaanVerseEndpoint, BayaanVerseEndpoint)] = []

        // Parse S:A or S:A-B
        let parts = lower.split(separator: ":")
        if parts.count == 2, let s = Int(parts[0]), s >= 1 && s <= 114 {
            let maxA = BayaanSurahMetadata.ayahCount(forSurah: s)
            let right = parts[1].split(separator: "-")
            if let a1 = Int(right[0]), a1 >= 1 && a1 <= maxA {
                let a2 = right.count > 1 ? min(maxA, max(a1, Int(right[1]) ?? a1)) : a1
                let name = BayaanStudyDatabaseHost.shared.surahNameEnglish(s)
                out.append(("\(name) \(a1 == a2 ? "\(a1)" : "\(a1)–\(a2)")", "\(BayaanSurahMetadata.countVerses(from: .init(surah: s, ayah: a1), to: .init(surah: s, ayah: a2))) verses", .init(surah: s, ayah: a1), .init(surah: s, ayah: a2)))
            }
        }
        if lower.contains("kursi") {
            out.append(("Ayat al-Kursi", "Al-Baqarah 2:255", .init(surah: 2, ayah: 255), .init(surah: 2, ayah: 255)))
        }
        if lower.hasPrefix("juz") {
            let numStr = lower.replacingOccurrences(of: "juz", with: "").trimmingCharacters(in: .whitespaces)
            if let j = Int(numStr), j >= 1 && j <= 30 {
                let r = BayaanSurahMetadata.juzRange(j)
                out.append(("Juz \(j)", "\(r.start.key) – \(r.end.key)", r.start, r.end))
            }
        }
        // Match surah names
        for s in 1...114 {
            let name = BayaanStudyDatabaseHost.shared.surahNameEnglish(s)
            if name.lowercased().contains(lower) || "\(s)" == lower {
                let maxA = BayaanSurahMetadata.ayahCount(forSurah: s)
                out.append((name, "Whole surah · \(maxA) verses", .init(surah: s, ayah: 1), .init(surah: s, ayah: maxA)))
                if out.count >= 8 { break }
            }
        }
        return out
    }
}

// MARK: - View 3: 1:1 SwiftUI Reciter Picker (`ReciterPickerSheet.tsx`)

@available(iOS 16.0, *)
private struct BayaanReciterPickerView: View {
    @ObservedObject var state: BayaanPlayerOptionsState
    let onPick: (BayaanReciterItem) -> Void
    let onBack: () -> Void

    @State private var query: String = ""
    @State private var selectedRewayahFilter: String = "All"

    private var theme: BayaanNativeSheetTheme { state.theme }
    private var secondary: Color { theme.textSecondary.opacity(0.85) }

    private var rewayahFilters: [String] {
        var seen: [String] = ["All"]
        for r in state.reciters {
            if !r.rewayahName.isEmpty && !seen.contains(r.rewayahName) {
                seen.append(r.rewayahName)
            }
        }
        return seen
    }

    private var filteredReciters: [BayaanReciterItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return state.reciters.filter { rec in
            if selectedRewayahFilter != "All" && rec.rewayahName != selectedRewayahFilter { return false }
            if q.isEmpty { return true }
            return rec.reciterName.lowercased().contains(q)
                || rec.arabicName.contains(q)
                || rec.rewayahName.lowercased().contains(q)
        }
    }

    private var recentReciters: [BayaanReciterItem] {
        state.recentRewayatIds.compactMap { rid in
            state.reciters.first(where: { $0.rewayatId == rid })
        }
    }

    var body: some View {
        let browsing = query.isEmpty && selectedRewayahFilter == "All"
        let favs = browsing ? state.reciters.filter(\.isFavorite) : []

        return VStack(spacing: 0) {
            // Header
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: bayaanMS(15), weight: .semibold))
                        .foregroundStyle(theme.textColor)
                        .frame(width: bayaanMS(36), height: bayaanMS(36))
                        .background(Circle().fill(theme.textColor.opacity(0.07)))
                }
                .buttonStyle(.plain)
                Spacer()
                VStack(spacing: 2) {
                    Text("Select Reciter")
                        .font(theme.manropeBold(18))
                        .foregroundStyle(theme.textColor)
                    Text("Reciters with verse-by-verse audio")
                        .font(theme.manropeMedium(12))
                        .foregroundStyle(theme.textSecondary)
                }
                Spacer()
                Color.clear.frame(width: bayaanMS(36), height: bayaanMS(36))
            }
            .padding(.horizontal, bayaanMS(16))
            .padding(.bottom, bayaanMS(10))

            // Search bar
            HStack(spacing: bayaanMS(8)) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: bayaanMS(14)))
                    .foregroundStyle(theme.textSecondary)
                TextField("Search reciters...", text: $query)
                    .font(theme.manropeMedium(14))
                    .foregroundStyle(theme.textColor)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(theme.textColor.opacity(0.4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, bayaanMS(12))
            .frame(height: bayaanMS(40))
            .background(
                RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                    .fill(theme.textColor.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: bayaanMS(12), style: .continuous)
                            .stroke(theme.textColor.opacity(0.06), lineWidth: 1)
                    )
            )
            .padding(.horizontal, bayaanMS(16))
            .padding(.bottom, bayaanMS(8))

            // Filter chips
            if rewayahFilters.count > 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: bayaanMS(6)) {
                        ForEach(rewayahFilters, id: \.self) { label in
                            let sel = selectedRewayahFilter == label
                            Button { selectedRewayahFilter = label } label: {
                                Text(label)
                                    .font(theme.manropeBold(13))
                                    .foregroundStyle(sel ? theme.backgroundColor : theme.textColor)
                                    .padding(.horizontal, bayaanMS(13))
                                    .frame(height: bayaanMS(32))
                                    .background(Capsule().fill(sel ? theme.textColor : theme.textColor.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, bayaanMS(16))
                }
                .padding(.bottom, bayaanMS(8))
            }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: bayaanMS(6)) {
                    if browsing && !recentReciters.isEmpty {
                        Text("Recent")
                            .font(theme.manropeBold(13))
                            .foregroundStyle(secondary)
                            .padding(.horizontal, bayaanMS(16))
                            .padding(.top, bayaanMS(8))

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: bayaanMS(4)) {
                                ForEach(recentReciters) { rec in
                                    let sel = rec.rewayatId == state.selectedRewayatId
                                    Button {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        onPick(rec)
                                    } label: {
                                        VStack(spacing: bayaanMS(6)) {
                                            BayaanAvatarCircle(urlString: rec.imageUrl, size: bayaanMS(58), fallbackColor: theme.textColor)
                                                .overlay(Circle().stroke(sel ? theme.textColor : Color.clear, lineWidth: bayaanMS(2.5)))
                                            Text(rec.reciterName)
                                                .font(theme.manropeSemiBold(11))
                                                .foregroundStyle(theme.textColor)
                                                .multilineTextAlignment(.center)
                                                .lineLimit(2)
                                        }
                                        .frame(width: bayaanMS(74))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, bayaanMS(16))
                        }
                        .padding(.bottom, bayaanMS(8))
                    }

                    if !favs.isEmpty {
                        Text("Favorites")
                            .font(theme.manropeBold(13))
                            .foregroundStyle(secondary)
                            .padding(.horizontal, bayaanMS(16))
                            .padding(.top, bayaanMS(8))
                        ForEach(favs) { rec in reciterRow(rec) }
                    }

                    if browsing && (!recentReciters.isEmpty || !favs.isEmpty) {
                        Text("All reciters")
                            .font(theme.manropeBold(13))
                            .foregroundStyle(secondary)
                            .padding(.horizontal, bayaanMS(16))
                            .padding(.top, bayaanMS(8))
                    }

                    ForEach(filteredReciters) { rec in
                        reciterRow(rec)
                    }

                    Text("Some reciters aren't listed because their audio has no verse timing, so the page can't follow along.")
                        .font(theme.manropeMedium(12))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, bayaanMS(24))
                        .padding(.top, bayaanMS(16))
                        .padding(.bottom, bayaanMS(28))
                }
            }
        }
    }

    private func reciterRow(_ rec: BayaanReciterItem) -> some View {
        let sel = rec.rewayatId == state.selectedRewayatId
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onPick(rec)
        } label: {
            HStack(spacing: bayaanMS(12)) {
                BayaanAvatarCircle(urlString: rec.imageUrl, size: bayaanMS(46), fallbackColor: theme.textColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(rec.reciterName)
                        .font(theme.manropeSemiBold(14))
                        .foregroundStyle(theme.textColor)
                        .lineLimit(1)
                    Text("\(rec.rewayahName) · \(rec.style)")
                        .font(theme.manropeRegular(12))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                ZStack {
                    Circle()
                        .fill(sel ? theme.textColor.opacity(0.06) : Color.clear)
                        .overlay(Circle().stroke(theme.textColor.opacity(0.12), lineWidth: 1.5))
                        .frame(width: bayaanMS(26), height: bayaanMS(26))
                    if sel {
                        Image(systemName: "checkmark")
                            .font(.system(size: bayaanMS(12), weight: .bold))
                            .foregroundStyle(theme.textColor)
                    }
                }
            }
            .padding(.vertical, bayaanMS(5))
            .padding(.horizontal, bayaanMS(14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 16.0, *)
private struct BayaanAvatarCircle: View {
    let urlString: String
    let size: CGFloat
    let fallbackColor: Color

    var body: some View {
        if let url = URL(string: urlString), !urlString.isEmpty {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    placeholder
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            placeholder
                .frame(width: size, height: size)
                .clipShape(Circle())
        }
    }

    private var placeholder: some View {
        ZStack {
            Circle().fill(fallbackColor.opacity(0.08))
            Image(systemName: "person.fill")
                .font(.system(size: size / 2.4))
                .foregroundStyle(fallbackColor.opacity(0.45))
        }
    }
}
