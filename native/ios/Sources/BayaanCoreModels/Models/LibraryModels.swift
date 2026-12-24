import Foundation

public struct UserPlaylistRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public var name: String
    public var description: String?
    public var color: String
    public let createdAtMs: Int64
    public var updatedAtMs: Int64
    public var itemCount: UInt32

    public init(
        id: String,
        name: String,
        description: String? = nil,
        color: String = "#4CAF50",
        createdAtMs: Int64,
        updatedAtMs: Int64,
        itemCount: UInt32 = 0
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.color = color
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
        self.itemCount = itemCount
    }
}

public struct PlaylistTrackRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let playlistId: String
    public let surahNumber: UInt16
    public let reciterId: String
    public let rewayatId: String?
    public let userRecitationId: String?
    public let orderIndex: UInt32
    public let addedAtMs: Int64

    public init(
        id: String,
        playlistId: String,
        surahNumber: UInt16,
        reciterId: String,
        rewayatId: String? = nil,
        userRecitationId: String? = nil,
        orderIndex: UInt32,
        addedAtMs: Int64
    ) {
        self.id = id
        self.playlistId = playlistId
        self.surahNumber = surahNumber
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.userRecitationId = userRecitationId
        self.orderIndex = orderIndex
        self.addedAtMs = addedAtMs
    }
}

public struct FavoriteReciterRecord: Hashable, Codable, Sendable, Identifiable {
    public var id: String { reciterId }
    public let reciterId: String
    public let rewayatId: String?
    public let createdAtMs: Int64

    public init(reciterId: String, rewayatId: String? = nil, createdAtMs: Int64) {
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.createdAtMs = createdAtMs
    }
}

public struct FavoriteSurahRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let surahNumber: UInt16
    public let reciterId: String?
    public let rewayatId: String?
    public let userRecitationId: String?
    public let createdAtMs: Int64

    public init(
        id: String,
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String? = nil,
        createdAtMs: Int64
    ) {
        self.id = id
        self.surahNumber = surahNumber
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.userRecitationId = userRecitationId
        self.createdAtMs = createdAtMs
    }
}

public struct ListeningHistoryRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let reciterId: String
    public let rewayatId: String?
    public let surahNumber: UInt16?
    public let positionMs: UInt64
    public let durationMs: UInt64
    public let isUserUpload: Bool
    public let userRecitationId: String?
    public let titleOverride: String?
    public let artistOverride: String?
    public let playCount: UInt32
    public let updatedAtMs: Int64

    public init(
        id: String,
        reciterId: String,
        rewayatId: String?,
        surahNumber: UInt16?,
        positionMs: UInt64 = 0,
        durationMs: UInt64 = 0,
        isUserUpload: Bool = false,
        userRecitationId: String? = nil,
        titleOverride: String? = nil,
        artistOverride: String? = nil,
        playCount: UInt32 = 1,
        updatedAtMs: Int64
    ) {
        self.id = id
        self.reciterId = reciterId
        self.rewayatId = rewayatId
        self.surahNumber = surahNumber
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.isUserUpload = isUserUpload
        self.userRecitationId = userRecitationId
        self.titleOverride = titleOverride
        self.artistOverride = artistOverride
        self.playCount = playCount
        self.updatedAtMs = updatedAtMs
    }
}

/// Exact 7-category Collection counts (strictly zero Highlights screen/category).
public struct CollectionCountsModel: Hashable, Codable, Sendable {
    public let playlists: UInt32
    public let favoriteReciters: UInt32
    public let downloads: UInt32
    public let lovedSurahs: UInt32
    public let bookmarks: UInt32
    public let notes: UInt32
    public let uploads: UInt32

    public init(
        playlists: UInt32 = 0,
        favoriteReciters: UInt32 = 0,
        downloads: UInt32 = 0,
        lovedSurahs: UInt32 = 0,
        bookmarks: UInt32 = 0,
        notes: UInt32 = 0,
        uploads: UInt32 = 0
    ) {
        self.playlists = playlists
        self.favoriteReciters = favoriteReciters
        self.downloads = downloads
        self.lovedSurahs = lovedSurahs
        self.bookmarks = bookmarks
        self.notes = notes
        self.uploads = uploads
    }
}
