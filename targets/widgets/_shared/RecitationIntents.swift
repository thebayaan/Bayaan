// @ai-generated
// targets/widgets/_shared/RecitationIntents.swift
import AppIntents
import Foundation

/// "Which ayah?": opens Bayaan into its listening sheet, which names the ayah
/// being recited near the phone. The model only runs in the app, so this
/// intent never listens itself: it queues a command and opens the app, and
/// services/widgets/handleWidgetCommand.ts opens the sheet. Used by the
/// Control Center / Lock Screen / Action button control and the Siri phrase.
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
