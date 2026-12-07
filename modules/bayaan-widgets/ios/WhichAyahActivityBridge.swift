// modules/bayaan-widgets/ios/WhichAyahActivityBridge.swift
// @ai-generated
import ActivityKit
import AVFoundation
import Foundation

/// The "Which Ayah?" Live Activity: a card in the Dynamic Island and on the
/// Lock Screen while Bayaan listens without opening, then the ayah it found.
///
/// The Which Ayah? control runs an AudioRecordingIntent in the app process.
/// iOS lets that intent record from the background only while a Live
/// Activity is up, so the intent starts it here (startListening) before
/// anything else, and JS (services/recitation/identify/quickIdentify.ts)
/// updates and ends it.
public enum WhichAyahActivityBridge {
  private static func decode(_ json: String) -> WhichAyahActivityState? {
    guard let data = json.data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(WhichAyahActivityState.self, from: data)
  }

  private static func content(_ state: WhichAyahActivityState, staleAtMs: Double?)
    -> ActivityContent<WhichAyahActivityState>
  {
    ActivityContent(
      state: state,
      staleDate: staleAtMs.map { Date(timeIntervalSince1970: $0 / 1000) })
  }

  private static var current: Activity<WhichAyahAttributes>? {
    Activity<WhichAyahAttributes>.activities.first {
      $0.activityState == .active || $0.activityState == .stale
    }
  }

  /// Puts up the listening card and readies the audio session for recording,
  /// from the intent. False when there is no card (Live Activities are off,
  /// or iOS refused): the intent then opens the app instead.
  @MainActor
  public static func startListening() async -> Bool {
    // The extension that renders activities targets iOS 17.
    guard NowPlayingActivityBridge.isSupported,
          ActivityAuthorizationInfo().areActivitiesEnabled
    else { return false }
    // Listening gives up after 20 s; never claim it is listening after that.
    let stale = Date().addingTimeInterval(45).timeIntervalSince1970 * 1000
    if let activity = current {
      await activity.update(content(.listening, staleAtMs: stale))
    } else {
      do {
        _ = try Activity.request(
          attributes: WhichAyahAttributes(),
          content: content(.listening, staleAtMs: stale),
          pushType: nil)
      } catch {
        NSLog("[WhichAyah] Live Activity request failed: %@", "\(error)")
        return false
      }
    }
    // Activate recording while the intent may, with the options the app's
    // mic uses (services/recitation/micStream.ts), so JS opens the mic on a
    // session that is already active.
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(
        .playAndRecord, mode: .default,
        options: [.defaultToSpeaker, .allowBluetooth])
      try session.setActive(true)
    } catch {
      NSLog("[WhichAyah] audio session activation failed: %@", "\(error)")
      await endAll(final: nil, dismissAtMs: nil)
      return false
    }
    return true
  }

  /// False when no card is on screen (dismissed, or never started).
  static func update(_ json: String, staleAtMs: Double?) async -> Bool {
    guard let state = decode(json), let activity = current else { return false }
    await activity.update(content(state, staleAtMs: staleAtMs))
    return true
  }

  /// Ends every Which Ayah? card. With `final` it shows that state until
  /// dismissAtMs (the found ayah stays on the Lock Screen a while), else it
  /// goes at once.
  static func endAll(final json: String?, dismissAtMs: Double?) async {
    let policy: ActivityUIDismissalPolicy =
      dismissAtMs.map { .after(Date(timeIntervalSince1970: $0 / 1000)) } ?? .immediate
    let finalContent = json.flatMap(decode).map { content($0, staleAtMs: nil) }
    for activity in Activity<WhichAyahAttributes>.activities {
      await activity.end(finalContent, dismissalPolicy: policy)
    }
  }
}
