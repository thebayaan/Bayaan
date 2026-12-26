// WhichAyahActivityState.swift
// @ai-generated
// Two identical copies: modules/bayaan-widgets/ios (starts, updates and ends
// the Live Activity) and targets/widgets/LiveActivity (renders it). Field
// names match modules/bayaan-widgets/src/whichAyahActivity.ts.
// scripts/check-widget-system-surfaces.sh fails if the copies differ.
import Foundation

struct WhichAyahActivityState: Codable, Hashable {
  /// "listening", "found", "notFound" or "openApp" (Bayaan needs to be
  /// opened once first: the model is not on the phone, or the mic is not
  /// allowed yet).
  let phase: String
  /// Already localized, as the app shows it. Empty until found.
  let surahName: String
  let surah: Int
  let ayah: Int
  /// The opening of the ayah, from the app's Hafs text.
  let preview: String
  /// Other places with exactly the same words.
  let twins: Int

  static let listening = WhichAyahActivityState(
    phase: "listening", surahName: "", surah: 0, ayah: 0, preview: "", twins: 0)

  var isFound: Bool { phase == "found" && surah > 0 && ayah > 0 }
  /// "67:1".
  var verseLabel: String { isFound ? "\(surah):\(ayah)" : "" }
}
