// @ai-generated
// targets/widgets/Controls/RecitationControls.swift
import AppIntents
import SwiftUI
import WidgetKit

/// Control Center, Lock Screen and Action button: "Which ayah?". It opens
/// Bayaan, whose card at the top names the ayah and then shows it in the Mushaf.
/// ListenForAyahIntent (listening without opening the app) did nothing on a
/// phone: iOS will not start a Live Activity or recording for an app that is
/// not in the foreground, and the extension cannot continue in the app.
@available(iOS 18.0, *)
struct WhichAyahControl: ControlWidget {
  static let kind = "WhichAyahControl"

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: Self.kind) {
      ControlWidgetButton(action: WhichAyahIntent()) {
        Label("Which Ayah?", systemImage: "waveform.badge.magnifyingglass")
      }
    }
    .displayName("Which Ayah?")
    .description("Listen to a recitation and find the ayah.")
  }
}
