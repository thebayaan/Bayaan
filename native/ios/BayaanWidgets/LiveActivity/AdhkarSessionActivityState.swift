// LiveActivity/AdhkarSessionActivityState.swift
// Shared between the Bayaan host app and the BayaanWidgets extension.
import Foundation

struct AdhkarSessionActivityState: Codable, Hashable, Sendable {
  let listTitle: String
  /// First 60 characters of the clean Arabic of the current dhikr.
  let preview: String
  /// 1-based position within the session.
  let position: Int
  let total: Int
  let isPlaying: Bool

  /// "4 of 23".
  var positionLabel: String { "\(position) of \(total)" }
  /// "4/23", for the compact Dynamic Island.
  var shortPositionLabel: String { "\(position)/\(total)" }
}
