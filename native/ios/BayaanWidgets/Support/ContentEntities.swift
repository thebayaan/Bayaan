// Support/ContentEntities.swift
import AppIntents
import Foundation

/// Library Shelf source: Downloads, or one playlist from `content.json`.
@available(iOS 17.0, *)
struct LibrarySourceEntity: AppEntity, Sendable {
  static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Library")
  static let defaultQuery = LibrarySourceQuery()

  let id: String
  let title: String

  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

  static let downloads = LibrarySourceEntity(id: ContentResolvers.downloadsSourceId, title: "Downloads")
}

@available(iOS 17.0, *)
struct LibrarySourceQuery: EntityQuery, Sendable {
  private func all() -> [LibrarySourceEntity] {
    [.downloads] + (ContentStore.load()?.playlists ?? []).map {
      LibrarySourceEntity(id: ContentResolvers.playlistPrefix + $0.id, title: $0.name)
    }
  }

  // Unknown ids stay resolvable so the widget can say the playlist is gone.
  func entities(for identifiers: [String]) async throws -> [LibrarySourceEntity] {
    let list = all()
    return identifiers.map { id in
      list.first { $0.id == id } ?? LibrarySourceEntity(id: id, title: "Unavailable playlist")
    }
  }

  func suggestedEntities() async throws -> [LibrarySourceEntity] { all() }

  func defaultResult() async -> LibrarySourceEntity? { .downloads }
}

@available(iOS 17.0, *)
enum SleepMinutesOption: String, AppEnum, Sendable {
  case m15 = "15", m30 = "30", m45 = "45", m60 = "60"

  static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Sleep timer")
  static let caseDisplayRepresentations: [SleepMinutesOption: DisplayRepresentation] = [
    .m15: "15 minutes", .m30: "30 minutes", .m45: "45 minutes", .m60: "60 minutes",
  ]

  var minutes: Int { Int(rawValue) ?? 30 }
}

/// Raw values match the ambient sound identifiers in the playback command contract; `off` sends null.
@available(iOS 17.0, *)
enum AmbientOption: String, AppEnum, Sendable {
  case off, rain, forest, ocean, stream, thunder, fireplace, wind

  static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Ambient sound")
  static let caseDisplayRepresentations: [AmbientOption: DisplayRepresentation] = [
    .off: "Off", .rain: "Rain", .forest: "Forest", .ocean: "Ocean", .stream: "Stream",
    .thunder: "Thunder", .fireplace: "Fireplace", .wind: "Wind",
  ]

  var commandValue: String? { self == .off ? nil : rawValue }
  var label: String? { self == .off ? nil : rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}
