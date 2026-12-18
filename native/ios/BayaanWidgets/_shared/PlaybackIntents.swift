// _shared/PlaybackIntents.swift
import AppIntents
import Foundation
import WidgetKit

// AudioPlaybackIntent executes in the host app process, waking the app in the
// background when needed and posting the command notification immediately when alive.
// Sends an absolute target state (the opposite of what the widget rendered),
// so repeated taps converge instead of toggling past each other.
@available(iOS 17.0, *)
struct SetPlaybackIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Play or Pause"
  static let isDiscoverable = false

  @Parameter(title: "Playing") var playing: Bool

  init() {}

  init(playing: Bool) {
    self.playing = playing
  }

  func perform() async throws -> some IntentResult {
    await PlaybackCommand.waitUntilHandled(PlaybackCommand.setPlaying(playing))
    return .result()
  }
}

@available(iOS 17.0, *)
struct PlayTrackIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Play Surah"
  static let isDiscoverable = false

  @Parameter(title: "Surah") var surahId: Int
  @Parameter(title: "Reciter") var reciterId: String?
  @Parameter(title: "Rewayah") var rewayatId: String?
  /// Start from this ayah (Ayah of the Day); nil plays from the start.
  @Parameter(title: "Ayah") var ayah: Int?

  init() {}

  init(surahId: Int, reciterId: String?, rewayatId: String?, ayah: Int? = nil) {
    self.surahId = surahId
    self.reciterId = reciterId
    self.rewayatId = rewayatId
    self.ayah = ayah
  }

  func perform() async throws -> some IntentResult {
    await PlaybackCommand.waitUntilHandled(PlaybackCommand.playTrack(
      surahId: surahId, reciterId: reciterId, rewayatId: rewayatId, ayah: ayah))
    return .result()
  }
}

/// Resumes the reciter's last surah (Pinned Reciter & Reciter of the Day).
@available(iOS 17.0, *)
struct PlayReciterIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Play Reciter"
  static let isDiscoverable = false

  @Parameter(title: "Reciter") var reciterId: String

  init() {}

  init(reciterId: String) {
    self.reciterId = reciterId
  }

  func perform() async throws -> some IntentResult {
    await PlaybackCommand.waitUntilHandled(
      WidgetCommandQueue.enqueue(["type": "playReciter", "reciterId": reciterId]))
    return .result()
  }
}

/// Shared entry point for play/pause and play-track commands across widgets,
/// Live Activities, Control Center controls, and Siri.
enum PlaybackCommand {
  /// Widget kinds that reflect the main player's state, reloaded optimistically on tap.
  static let playButtonKinds = [
    "ContinueListening", "ListeningAccessory", "QuickSurah", "PinnedReciter", "AyahOfTheDay",
    "RecentlyPlayed", "LibraryShelf", "ReciterSpotlight", "Bedtime", "BayaanNow",
  ]

  @discardableResult
  static func setPlaying(_ playing: Bool) -> Double {
    // Optimistic render first, then hand the command to the host app.
    PlaybackOverrideStore.write(isPlaying: playing)
    for kind in PlaybackCommand.playButtonKinds {
      WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
    if #available(iOS 18.0, *) {
      ControlCenter.shared.reloadControls(ofKind: "PlaybackControl")
    }
    return WidgetCommandQueue.enqueue(["type": "setPlayback", "playing": playing])
  }

  @discardableResult
  static func playTrack(surahId: Int, reciterId: String?, rewayatId: String?, ayah: Int? = nil)
    -> Double
  {
    return WidgetCommandQueue.enqueue([
      "type": "playTrack",
      "surahId": surahId,
      "reciterId": reciterId ?? NSNull(),
      "rewayatId": rewayatId ?? NSNull(),
      "ayah": ayah ?? NSNull(),
    ])
  }

  /// Waits for the host app to acknowledge `enqueuedAt`; returns immediately when nil.
  static func waitUntilHandled(_ enqueuedAt: Double?) async {
    guard let enqueuedAt else { return }
    await WidgetCommandQueue.waitUntilHandled(enqueuedAt: enqueuedAt)
  }

  /// Reads the app's last snapshot from the shared App Group container.
  static func loadSnapshot() -> WidgetSnapshot? {
    guard let url = BayaanAppGroup.widgetsDir?.appendingPathComponent("snapshot.json"),
          let data = try? Data(contentsOf: url) else { return nil }
    return WidgetSnapshot.decode(data)
  }
}

/// Siri, Shortcuts, and the Play Surah control: plays a surah with the default reciter.
@available(iOS 17.0, *)
struct PlaySurahIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Play Surah"
  static let description = IntentDescription("Plays a surah in Bayaan with your default reciter.")

  @Parameter(title: "Surah") var surah: SurahEntity

  static var parameterSummary: some ParameterSummary {
    Summary("Play \(\.$surah)")
  }

  init() {}

  init(surah: SurahEntity) {
    self.surah = surah
  }

  func perform() async throws -> some IntentResult {
    await PlaybackCommand.waitUntilHandled(
      PlaybackCommand.playTrack(surahId: surah.id, reciterId: nil, rewayatId: nil))
    return .result()
  }
}

@available(iOS 17.0, *)
struct PausePlaybackIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Pause Recitation"
  static let description = IntentDescription("Pauses the recitation playing in Bayaan.")

  init() {}

  func perform() async throws -> some IntentResult {
    await PlaybackCommand.waitUntilHandled(PlaybackCommand.setPlaying(false))
    return .result()
  }
}

@available(iOS 17.0, *)
struct ResumePlaybackIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Resume Recitation"
  static let description = IntentDescription(
    "Resumes your recitation in Bayaan, or plays your most recent surah.")

  init() {}

  func perform() async throws -> some IntentResult {
    var enqueuedAt: Double?
    switch PlaybackResume.action(for: PlaybackCommand.loadSnapshot()) {
    case .setPlaying:
      enqueuedAt = PlaybackCommand.setPlaying(true)
    case let .playTrack(surahId, reciterId, rewayatId):
      enqueuedAt = PlaybackCommand.playTrack(
        surahId: surahId, reciterId: reciterId, rewayatId: rewayatId)
    case .nothing:
      break
    }
    await PlaybackCommand.waitUntilHandled(enqueuedAt)
    return .result()
  }
}

/// The play/pause Control Center toggle action. `ControlWidgetToggle` requires a
/// `SetValueIntent` whose `value` is the new state; `AudioPlaybackIntent` keeps it
/// running in the host app process.
@available(iOS 18.0, *)
struct SetPlayingControlIntent: SetValueIntent, AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Play or Pause Bayaan"
  static let isDiscoverable = false

  @Parameter(title: "Playing") var value: Bool

  init() {}

  func perform() async throws -> some IntentResult {
    await PlaybackCommand.waitUntilHandled(PlaybackCommand.setPlaying(value))
    return .result()
  }
}
