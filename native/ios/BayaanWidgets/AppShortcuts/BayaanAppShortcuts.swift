// AppShortcuts/BayaanAppShortcuts.swift
// Main app target ONLY — MUST be excluded from the BayaanWidgets extension target
// so App Shortcuts are declared exclusively by the host app.
import AppIntents
import Foundation

@available(iOS 17.0, *)
struct BayaanAppShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: PlaySurahIntent(),
      phrases: [
        "Play \(\.$surah) in \(.applicationName)",
        "Play Surah \(\.$surah) in \(.applicationName)",
        "Play \(\.$surah) on \(.applicationName)",
      ],
      shortTitle: "Play Surah",
      systemImageName: "play.circle")
    AppShortcut(
      intent: PausePlaybackIntent(),
      phrases: [
        "Pause \(.applicationName)",
        "Stop \(.applicationName)",
      ],
      shortTitle: "Pause",
      systemImageName: "pause.circle")
    AppShortcut(
      intent: ResumePlaybackIntent(),
      phrases: [
        "Resume \(.applicationName)",
        "Continue \(.applicationName)",
      ],
      shortTitle: "Resume",
      systemImageName: "play.circle.fill")
  }
}

/// Refreshes App Shortcut parameters (e.g., all 114 surah names) at app launch.
@objc(BayaanAppShortcutsRefresher)
final class BayaanAppShortcutsRefresher: NSObject, Sendable {
  @objc static func refresh() {
    if #available(iOS 17.0, *) {
      BayaanAppShortcuts.updateAppShortcutParameters()
    }
  }
}
