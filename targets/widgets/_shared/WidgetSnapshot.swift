// targets/widgets/_shared/WidgetSnapshot.swift
import Foundation

struct WidgetTrack: Codable, Hashable {
  let surahId: Int
  let surahName: String
  let reciterId: String
  let reciterName: String
  let rewayatId: String?
  let artworkFile: String?
  let isUserUpload: Bool
}

struct WidgetNowPlaying: Codable, Hashable {
  let track: WidgetTrack
  let isPlaying: Bool
  let positionSec: Double
  let durationSec: Double
  let rate: Double
}

struct WidgetReciter: Codable, Hashable {
  let id: String
  let name: String
  let artworkFile: String?
}

struct WidgetLastRead: Codable, Hashable {
  let page: Int
  let surahId: Int
  let surahName: String
  let juz: Int
  let openingText: String
  // @ai-start
  // Set only on a page of another page edition than the Madani one ("indopak",
  // IndoPak's own pages): `page` is then still a Madani page, for older builds
  // (the page read when it was a Madani page, else the Madani page that holds
  // most of it). nil on Madani pages and in older snapshots. `var`, so that
  // the memberwise initializer defaults them to nil.
  var edition: String?
  var editionPage: Int?
  var pageCount: Int?
  // @ai-end
}

struct WidgetTasbeehEntry: Codable, Hashable {
  let count: Int
  let target: Int
  let day: String
}

enum WidgetTheme: String, Codable {
  case light, dark, system
}

// @ai-start
/// The adhkar session's player, which is separate from nowPlaying.
struct WidgetAdhkarPlayback: Codable, Hashable {
  let superId: String
  let dhikrId: String
  let isPlaying: Bool
}
// @ai-end

struct WidgetSnapshot: Codable {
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
  // nil when no adhkar session exists, or in snapshots from older app builds. // @ai
  let adhkar: WidgetAdhkarPlayback? // @ai

  static func decode(_ data: Data) -> WidgetSnapshot? {
    guard let s = try? JSONDecoder().decode(WidgetSnapshot.self, from: data),
          s.version == supportedVersion else { return nil }
    return s
  }
}
