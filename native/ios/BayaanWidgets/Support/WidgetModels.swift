// Support/WidgetModels.swift
import Foundation

// catalog.json, written by the host app.
struct WidgetCatalogReciter: Codable, Hashable, Sendable {
  let id: String
  let name: String
  let artworkFile: String
}

struct WidgetCatalogDhikr: Codable, Hashable, Sendable {
  let id: String
  let arabic: String
  let translation: String?
  let repeatCount: Int
}

struct WidgetCatalog: Codable, Sendable {
  static let supportedVersion = 1
  let version: Int
  let reciters: [WidgetCatalogReciter]
  let adhkar: [WidgetCatalogDhikr]

  static func decode(_ data: Data) -> WidgetCatalog? {
    guard let c = try? JSONDecoder().decode(WidgetCatalog.self, from: data),
          c.version == supportedVersion else { return nil }
    return c
  }

  func reciter(_ id: String?) -> WidgetCatalogReciter? {
    guard let id else { return nil }
    return reciters.first { $0.id == id }
  }

  func dhikr(_ id: String) -> WidgetCatalogDhikr? {
    adhkar.first { $0.id == id }
  }
}

// surahs.json and ayat.json bundled in the extension.
struct StaticSurah: Codable, Hashable, Sendable {
  let id: Int
  let name: String
  let translatedName: String
  let glyph: String
  let artworkFile: String
}

struct StaticAyah: Codable, Hashable, Sendable {
  let key: String
  let surahId: Int
  let ayah: Int
  let surahName: String
  let arabic: String
  let translation: String
}

/// One tasbeeh widget tap waiting for the host app to drain.
struct PendingTasbeeh: Codable, Hashable, Sendable {
  let dhikrId: String
  let count: Int
  let day: String
  let reset: Bool?
}

/// Artwork a widget requested that was not yet cached in the App Group.
struct ArtworkRequests: Codable, Hashable, Sendable {
  var surahIds: [Int]
  var reciterIds: [String]
  static let empty = ArtworkRequests(surahIds: [], reciterIds: [])
}
