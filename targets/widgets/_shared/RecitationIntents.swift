// @ai-generated
// targets/widgets/_shared/RecitationIntents.swift
import AppIntents
import Foundation
#if canImport(BayaanWidgets)
// Only the app links the widgets module; the extension renders the card.
internal import BayaanWidgets
#endif

/// "Which ayah?": opens Bayaan into its listening card, which names the ayah
/// being recited near the phone. Used by the Siri phrase, and by the control
/// before iOS 18. It queues a command and opens the app;
/// services/widgets/handleWidgetCommand.ts starts listening.
@available(iOS 17.0, *)
struct WhichAyahIntent: AppIntent {
  static var title: LocalizedStringResource = "Which Ayah?"
  static var description = IntentDescription(
    "Listen to a recitation and find the ayah, on your phone.")
  static var openAppWhenRun = true

  init() {}

  func perform() async throws -> some IntentResult {
    WidgetCommandQueue.enqueue(["type": "whichAyah"])
    return .result()
  }
}

/// "Which ayah?" without opening Bayaan, the way a song-recognition control
/// works: a Live Activity says it is listening, and then names the ayah.
/// Tapping it opens the ayah in the Mushaf.
///
/// An AudioRecordingIntent runs in the app process (launched in the
/// background if needed) and may record from there while a Live Activity is
/// up. So perform() puts the card up and activates recording first, then
/// queues the command and waits until JS has started listening; the audio
/// background mode keeps the app alive after that. If iOS refuses the card
/// or the recording, Bayaan opens instead and listens in the foreground.
///
/// It is also a LiveActivityIntent. A control's intent runs in the widget
/// extension unless it is one of the kinds iOS runs in the app (open-app,
/// audio playback, foreground-continuable, Live Activity, push-to-talk);
/// AudioRecordingIntent is not on that list, so without this the control ran
/// here in the extension, did nothing, and returned. LiveActivityIntent also
/// lets the app start the card while it is in the background.
@available(iOS 18.0, *)
struct ListenForAyahIntent: AudioRecordingIntent, LiveActivityIntent {
  static var title: LocalizedStringResource = "Which Ayah?"
  static var description = IntentDescription(
    "Listen to a recitation and find the ayah, without opening Bayaan.")
  static var isDiscoverable = false
  static var openAppWhenRun = false

  init() {}

  /// Time for a cold background launch to boot React, load the model and
  /// open the mic.
  static let startTimeout: TimeInterval = 15

  func perform() async throws -> some IntentResult {
    #if canImport(BayaanWidgets)
    if await WhichAyahActivityBridge.startListening() {
      let queued = WidgetCommandQueue.enqueue(["type": "whichAyah", "background": true])
      await WidgetCommandQueue.waitUntilHandled(enqueuedAt: queued, timeout: Self.startTimeout)
      return .result()
    }
    #endif
    WidgetCommandQueue.enqueue(["type": "whichAyah"])
    #if canImport(BayaanWidgets)
    try await requestToContinueInForeground()
    #endif
    return .result()
  }
}

#if canImport(BayaanWidgets)
// Foreground continuation is unavailable in app extensions, so only the app
// target (which links BayaanWidgets) adds it.
@available(iOS 18.0, *)
extension ListenForAyahIntent: ForegroundContinuableIntent {}
#endif
