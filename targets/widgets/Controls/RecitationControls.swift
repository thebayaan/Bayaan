// @ai-generated
// targets/widgets/Controls/RecitationControls.swift
import AppIntents
import SwiftUI
import WidgetKit

/// Control Center, Lock Screen and Action button: "Which ayah?" without
/// opening Bayaan. ListenForAyahIntent listens in the app process, in the
/// background, with a Live Activity; it opens the app only if iOS refuses.
@available(iOS 18.0, *)
struct WhichAyahControl: ControlWidget {
  static let kind = "WhichAyahControl"

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: Self.kind) {
      ControlWidgetButton(action: ListenForAyahIntent()) {
        Label("Which Ayah?", systemImage: "waveform.badge.magnifyingglass")
      }
    }
    .displayName("Which Ayah?")
    .description("Listen to a recitation and find the ayah.")
  }
}
