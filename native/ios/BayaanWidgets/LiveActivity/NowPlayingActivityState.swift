// LiveActivity/NowPlayingActivityState.swift
// Shared between the Bayaan host app and the BayaanWidgets extension.
import Foundation

struct NowPlayingAyah: Codable, Hashable, Sendable {
  let number: Int
  let count: Int
  let text: String
}

struct NowPlayingActivityState: Codable, Hashable, Sendable {
  let surahId: Int
  let surahName: String
  let reciterName: String
  let artworkFile: String?
  let isPlaying: Bool
  let positionSec: Double
  let durationSec: Double
  let rate: Double
  /// Epoch milliseconds at which `positionSec` was sampled.
  let anchorAt: Double
  let ayah: NowPlayingAyah?

  var safeRate: Double { rate > 0 && rate.isFinite ? rate : 1 }
  private var duration: Double { max(0, durationSec) }
  private var position: Double { min(max(positionSec, 0), duration) }

  /// When the track would have been at 0, playing at its rate.
  var wallStart: Date { Date(timeIntervalSince1970: anchorAt / 1000 - position / safeRate) }
  /// When the track ends if playback continues.
  var wallEnd: Date { Date(timeIntervalSince1970: anchorAt / 1000 + (duration - position) / safeRate) }
  var fraction: Double { duration > 0 ? position / duration : 0 }
  var remainingWallSec: Double { (duration - position) / safeRate }
}
