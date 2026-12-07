// RecitationActivityState.swift
// @ai-generated
// Two identical copies: modules/bayaan-widgets/ios (starts and updates the
// Live Activity) and targets/widgets/LiveActivity (renders it). Field names
// match modules/bayaan-widgets/src/recitationActivity.ts.
// scripts/check-widget-system-surfaces.sh fails if the copies differ.
import Foundation

struct RecitationActivityState: Codable, Hashable {
  /// Already localized, as the app shows it.
  let surahName: String
  let surah: Int
  let ayah: Int
  /// Ayat in the surah.
  let ayahCount: Int
  /// The opening of the ayah being recited, from the app's Hafs text.
  let preview: String
  /// Ayat followed so far this take.
  let recited: Int
  /// A call or another app has the audio; listening resumes after.
  let isPaused: Bool

  /// "18:10".
  var verseLabel: String { "\(surah):\(ayah)" }
  /// How far into the surah, 0 to 1.
  var fraction: Double {
    ayahCount > 0 ? min(max(Double(ayah) / Double(ayahCount), 0), 1) : 0
  }
}
