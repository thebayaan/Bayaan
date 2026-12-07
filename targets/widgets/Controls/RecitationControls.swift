// @ai-generated
// targets/widgets/Controls/RecitationControls.swift
import AppIntents
import SwiftUI
import WidgetKit

/// Control Center, Lock Screen and Action button: open Bayaan straight into
/// "Which ayah?". A control cannot run the model, so it opens the app.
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
