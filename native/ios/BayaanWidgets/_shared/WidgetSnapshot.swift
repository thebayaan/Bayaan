// _shared/WidgetSnapshot.swift
import Foundation

struct WidgetTrack: Codable, Hashable, Sendable {
  let surahId: Int
  let surahName: String
  let reciterId: String
  let reciterName: String
  let rewayatId: String?
  let artworkFile: String?
  let isUserUpload: Bool
}

struct WidgetNowPlaying: Codable, Hashable, Sendable {
  let track: WidgetTrack
  let isPlaying: Bool
  let positionSec: Double
  let durationSec: Double
  let rate: Double
}

struct WidgetReciter: Codable, Hashable, Sendable {
  let id: String
  let name: String
  let artworkFile: String?
}

struct WidgetLastRead: Codable, Hashable, Sendable {
  let page: Int
  let surahId: Int
  let surahName: String
  let juz: Int
  let openingText: String
}

struct WidgetTasbeehEntry: Codable, Hashable, Sendable {
  let count: Int
  let target: Int
  let day: String
}

enum WidgetTheme: String, Codable, Sendable {
  case light, dark, system
}

/// The adhkar session's audio player state, separate from Quran `nowPlaying`.
struct WidgetAdhkarPlayback: Codable, Hashable, Sendable {
  let superId: String
  let dhikrId: String
  let isPlaying: Bool
}

struct WidgetSnapshot: Codable, Sendable {
  static let supportedVersion = 1
  let version: Int
  let generatedAt: Double
  let theme: WidgetTheme
  let nowPlaying: WidgetNowPlaying?
  let upNext: [WidgetTrack]
  let recent: [WidgetTrack]
  let defaultReciter: WidgetReciter?
  let reciterRecents: [String: [WidgetTrack]]
  let lastRead: WidgetLastRead?
  let tasbeeh: [String: WidgetTasbeehEntry]
  /// Nil when no adhkar session exists or in older snapshots.
  let adhkar: WidgetAdhkarPlayback?

  static func decode(_ data: Data) -> WidgetSnapshot? {
    guard let s = try? JSONDecoder().decode(WidgetSnapshot.self, from: data),
          s.version == supportedVersion else { return nil }
    return s
  }
}
