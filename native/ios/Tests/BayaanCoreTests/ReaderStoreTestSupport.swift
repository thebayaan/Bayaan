// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
final class ReaderStoreRecordingBackend: AudioExecutionBackend {
    var effects: [BayaanCoreModels.AudioEffect] = []

    func execute(effect: BayaanCoreModels.AudioEffect) {
        effects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}

    func currentPositionMs() -> UInt64 { 0 }

    var rates: [Float] {
        effects.compactMap { effect -> Float? in
            guard case let .loadAndPlay(source, _, _, rate) = effect, source == .mushaf else { return nil }
            return rate
        }
    }

    /// "surah@startMs" of every reader load that starts the audio.
    var loads: [String] {
        effects.compactMap { effect -> String? in
            guard case let .loadAndPlay(source, track, startMs, _) = effect, source == .mushaf else { return nil }
            return "\(track.surah ?? 0)@\(startMs)"
        }
    }

    var seeks: [UInt64] {
        effects.compactMap { effect -> UInt64? in
            guard case let .seekToMs(source, positionMs) = effect, source == .mushaf else { return nil }
            return positionMs
        }
    }

    var resumes: Int {
        effects.filter { effect in
            if case .resume(source: .mushaf) = effect { return true }
            return false
        }.count
    }
}

/// What the tests of the reader's store share. Its helpers have everyday names, so they stay out of other tests.
class ReaderStoreTestCase: XCTestCase {
    typealias Key = BayaanCoreModels.VerseKey

    struct Reader {
        let store: MushafReaderStore
        let player: BayaanAudioPlayer
        let backend: ReaderStoreRecordingBackend
        let engine: UniFfiBayaanEngine
    }

    static func recitersJson() -> String {
        let surahs = (1...114).map(String.init).joined(separator: ",")
        func recording(_ id: String, _ name: String, timed: Bool = true) -> String {
            """
            {"id":"\(id)","name":"\(name)","style":"Murattal","server":"https://example.com/\(id)",\
            "surah_list":[\(surahs)],"surah_total":114,"has_timestamps":\(timed)}
            """
        }
        func reciter(_ id: String, _ recordings: [String]) -> String {
            #"{"id":"\#(id)","name":"\#(id)","slug":"\#(id)","rewayat":[\#(recordings.joined(separator: ","))]}"#
        }
        let reciters = [
            reciter("reader-hafs", [recording("rw-hafs", "Hafs A'n Assem")]),
            reciter("reader-warsh", [recording("rw-warsh", "Warsh A'n Nafi'")]),
            reciter("reader-duri", [recording("rw-duri", "Aldori A'n Abi Amr")]),
            reciter("reader-two", [
                recording("rw-two-old", "Khalaf A'n Hamzah", timed: false),
                recording("rw-two-hafs", "Hafs A'n Assem"),
                recording("rw-two-warsh", "Warsh A'n Nafi'"),
            ]),
            reciter("reader-silent", [recording("rw-silent", "Hafs A'n Assem", timed: false)]),
        ]
        return "[\(reciters.joined(separator: ","))]"
    }

    @MainActor
    func makeReader(reciterId: String = "reader-hafs") throws -> Reader {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reader_store_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }

        // The timings cache is only open next to a user database on disk.
        var config = BayaanFFI.defaultEngineConfig()
        config.userDbPath = dir.appendingPathComponent("user.db").path
        let engine = try UniFfiBayaanEngine(config: config)
        _ = try engine.loadRecitersJson(Self.recitersJson())

        let suiteName = "com.bayaan.tests.readerStore.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let backend = ReaderStoreRecordingBackend()
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: backend,
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: dir,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.readerStore"
        )
        let store = MushafReaderStore(engine: engine, player: player, initialPage: 1, deferInitialLoad: true)
        store.autoPageTurnEnabled = false
        store.selectReciter(reciterId)
        return Reader(store: store, player: player, backend: backend, engine: engine)
    }

    /// Verse n runs from (n - 1) * 4 s to n * 4 s.
    func timingsJson(surah: UInt16, ayahs: UInt16) -> String {
        let entries = (1...ayahs).map { ayah -> String in
            let from = UInt64(ayah - 1) * 4_000
            return #"{"surah_number":\#(surah),"ayah_number":\#(ayah),"timestamp_from":\#(from),"timestamp_to":\#(from + 4_000),"duration":4000}"#
        }
        return "[\(entries.joined(separator: ","))]"
    }

    @MainActor
    func cache(_ json: String, surah: UInt16, rewayatId: String = "rw-hafs", in reader: Reader) throws {
        let count = try reader.engine.timestampsCacheSurahJson(
            rewayatId: rewayatId,
            surah: surah,
            json: json,
            source: "r2"
        )
        XCTAssertGreaterThan(count, 0)
    }

    func warshFixture(_ surah: UInt16) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("crates/bayaan-audio/tests/fixtures/timings/warsh-14", isDirectory: true)
            .appendingPathComponent(String(format: "%03d.json", surah))
        return try String(contentsOf: url, encoding: .utf8)
    }

    @MainActor
    func waitUntil(_ condition: @escaping @MainActor () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// A reader over the app's bundled data, which holds the other rewayat.
    @MainActor
    func makeDataStore(
        rewayah: BayaanCoreModels.RewayahId,
        backend: ReaderStoreRecordingBackend? = nil
    ) throws -> (MushafReaderStore, UniFfiBayaanEngine) {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        guard FileManager.default.fileExists(atPath: dataDir.path) else {
            throw XCTSkip("Staged bayaan_data directory not available")
        }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reader_store_data_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        let player = BayaanAudioPlayer(engine: engine, backend: backend ?? ReaderStoreRecordingBackend())
        let store = MushafReaderStore(
            engine: engine,
            player: player,
            initialRewayah: rewayah,
            deferInitialLoad: true
        )
        return (store, engine)
    }

    @MainActor
    func reopen(_ reader: Reader) -> MushafReaderStore {
        MushafReaderStore(engine: reader.engine, player: reader.player, initialPage: 1, deferInitialLoad: true)
    }

    /// Al-Fatihah has 7 verses in both counts, so the numbering of the Warsh set is told by other surahs.
    @MainActor
    func serveWarshSet(to player: BayaanAudioPlayer) throws {
        var samples: [UInt16: String] = [:]
        for surah: UInt16 in [96, 99, 101, 106, 107] {
            samples[surah] = try warshFixture(surah)
        }
        let served = samples
        player.timingVoteSampleFetcher = { _, surah in
            guard let json = served[surah] else { throw URLError(.fileDoesNotExist) }
            return json
        }
    }

    /// Repeats the verse playing from 37.64 s to 45.3 s and checks that it returns to its own start.
    @MainActor
    func assertWarshSevenLoopsAlone(_ player: BayaanAudioPlayer, _ backend: ReaderStoreRecordingBackend) {
        // The first two ticks settle the start's seek.
        for ms: UInt64 in [37_700, 37_750, 45_250] {
            player.syncPositionMs(ms)
        }
        XCTAssertEqual(backend.seeks, [37_640])
    }
}
