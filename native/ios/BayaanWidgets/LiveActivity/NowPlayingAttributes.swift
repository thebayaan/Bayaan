// LiveActivity/NowPlayingAttributes.swift
// Shared between the Bayaan host app (starts/updates the Live Activity) and
// the BayaanWidgets extension (renders it) so ActivityKit pairs them by type name.
import ActivityKit
import Foundation

struct NowPlayingAttributes: ActivityAttributes, Sendable {
  typealias ContentState = NowPlayingActivityState
}
