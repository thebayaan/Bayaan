import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
final class RecordingPlayerBackend: LockScreenContextAwareAudioBackend {
    var recordedEffects: [AudioEffect] = []
    var remoteHandler: (@MainActor (BayaanCoreModels.PlayerCommand) -> Void)?
    var simulatedPositionMs: UInt64 = 0
    var lastCarMode: Bool = false
    var lastAdhkarTrackControls: TrackControlsModel?
    var lastRepeatMode: BayaanCoreModels.RepeatMode = .off

    func execute(effect: AudioEffect) {
        recordedEffects.append(effect)
    }

    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {
        remoteHandler = handler
    }

    func currentPositionMs() -> UInt64 {
        simulatedPositionMs
    }

    func updateLockScreenContext(
        carMode: Bool,
        adhkarTrackControls: TrackControlsModel?,
        repeatMode: BayaanCoreModels.RepeatMode
    ) {
        self.lastCarMode = carMode
        self.lastAdhkarTrackControls = adhkarTrackControls
        self.lastRepeatMode = repeatMode
    }
}

func makeTempDir(prefix: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("bayaan_m4_\(prefix)_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

func makeSurahTimingsJson(surah: UInt16, ayahs: UInt16) -> String {
    let entries = (1...ayahs).map { ayah -> String in
        let from = UInt64(ayah - 1) * 4_000 + 1_000
        let to = UInt64(ayah) * 4_000 + 1_000
        return #"{"surah_number":\#(surah),"ayah_number":\#(ayah),"timestamp_from":\#(from),"timestamp_to":\#(to),"duration":4000}"#
    }
    return "[\(entries.joined(separator: ","))]"
}

func timingFixturesRoot() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // BayaanCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // ios
        .deletingLastPathComponent() // bayaan-native
        .appendingPathComponent("crates/bayaan-audio/tests/fixtures/timings", isDirectory: true)
}

func makeMainTrack(
    id: String,
    title: String,
    surah: UInt16,
    rewayahId: String? = "hafs",
    reciterId: String? = "alafasy"
) -> BayaanCoreModels.AudioTrack {
    BayaanCoreModels.AudioTrack(
        id: id,
        source: .main,
        title: title,
        subtitle: "Alafasy",
        artist: "Mishary Alafasy",
        artworkUrl: "https://cdn.thebayaan.com/art/alafasy.jpg",
        url: "https://cdn.thebayaan.com/audio/\(String(format: "%03d", surah)).mp3",
        durationMs: 90_000,
        surah: surah,
        ayah: 1,
        localPath: nil,
        reciterId: reciterId,
        rewayahId: rewayahId
    )
}
