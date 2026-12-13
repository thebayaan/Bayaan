// Support/ContentModels.swift
import Foundation

// content.json, written by the host app.
struct WidgetShelfItem: Codable, Hashable, Sendable {
  let surahId: Int
  let surahName: String
  let reciterId: String
  let reciterName: String
  let rewayatId: String?
  let itemId: String?
}

struct WidgetPlaylist: Codable, Hashable, Sendable {
  let id: String
  let name: String
  let itemCount: Int
  let items: [WidgetShelfItem]
}

struct WidgetSpotlightReciter: Codable, Hashable, Sendable {
  let id: String
  let name: String
  let artworkFile: String
  let surahIds: [Int]
}

struct WidgetContent: Codable, Sendable {
  static let supportedVersion = 1
  let version: Int
  let generatedAt: Double
  let downloads: [WidgetShelfItem]
  let downloadCount: Int
  let playlists: [WidgetPlaylist]
  let spotlight: [WidgetSpotlightReciter]
  let sleepTimerEndsAt: Double?

  static func decode(_ data: Data) -> WidgetContent? {
    guard let c = try? JSONDecoder().decode(WidgetContent.self, from: data),
          c.version == supportedVersion else { return nil }
    return c
  }

  func playlist(_ id: String) -> WidgetPlaylist? {
    playlists.first { $0.id == id }
  }
}

// adhkar-periods.json bundled in the extension.
struct FeaturedDhikr: Codable, Hashable, Sendable {
  let id: String
  let arabic: String
  let translation: String?
  let repeatCount: Int
}

struct SessionDhikr: Codable, Hashable, Sendable {
  let id: String
  let translation: String?
  let repeatCount: Int
  let audioFile: String?
  let mediumText: String
  let mediumCut: Bool
  let largeText: String
  let largeCut: Bool
}

struct AdhkarPeriodData: Codable, Hashable, Sendable {
  let period: String
  let superId: String
  let title: String
  let arabicTitle: String
  let count: Int
  let featured: [FeaturedDhikr]
  let items: [SessionDhikr]
}

struct AdhkarPeriods: Codable, Sendable {
  let morning: AdhkarPeriodData
  let evening: AdhkarPeriodData

  func data(for period: AdhkarPeriod) -> AdhkarPeriodData {
    period == .morning ? morning : evening
  }
}
