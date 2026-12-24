import Foundation

/// One place of Recent reads (`RecentRead`, `store/mushafSettingsStore.ts`), saved as the RN app saves it.
public struct MushafRecentRead: Codable, Hashable, Sendable {
    /// `nil` only for a place imported without one.
    public var surahId: UInt16?
    public var page: UInt16
    /// Milliseconds since 1970.
    public var timestamp: Int64

    public init(surahId: UInt16?, page: UInt16, timestamp: Int64) {
        self.surahId = surahId
        self.page = page
        self.timestamp = timestamp
    }
}

/// The places to return to, the one being read first: turning pages moves it, and a jump starts a new one
/// that leaves the old place behind it.
struct MushafRecentReads: Equatable {
    /// Where the RN upgrade keeps the list too.
    static let prefKey = "mushaf.recentPages"
    static let limit = 10

    private(set) var places: [MushafRecentRead]

    /// - Parameter json: the stored list. An entry that cannot be read is skipped.
    init(json: String?) {
        let rows = json.flatMap { try? JSONDecoder().decode([Row].self, from: Data($0.utf8)) }
        places = rows?.compactMap(\.place) ?? []
    }

    var json: String? {
        (try? JSONEncoder().encode(places)).map { String(decoding: $0, as: UTF8.self) }
    }

    /// A page turned (`updateActiveChain`).
    mutating func turn(to place: MushafRecentRead) {
        if places.isEmpty {
            places = [place]
        } else {
            places[0] = place
        }
    }

    /// A jump (`startNewChain`). One to the active page changes nothing; an older place on that page comes
    /// to the front instead of getting a twin.
    mutating func start(at place: MushafRecentRead) {
        if places.first?.page == place.page { return }
        places.removeAll { $0.page == place.page }
        places.insert(place, at: 0)
        places = Array(places.prefix(Self.limit))
    }

    /// Going back to an older place (`resumeChain`).
    mutating func resume(at index: Int, timestamp: Int64) {
        guard index > 0, places.indices.contains(index) else { return }
        var place = places.remove(at: index)
        place.timestamp = timestamp
        places.insert(place, at: 0)
    }

    private struct Row: Decodable {
        let place: MushafRecentRead?

        init(from decoder: any Decoder) {
            place = try? MushafRecentRead(from: decoder)
        }
    }
}
